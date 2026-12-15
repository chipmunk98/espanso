// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct GrammarMatch: Decodable {
    struct Replacement: Decodable { let value: String }
    let offset: Int
    let length: Int
    let replacements: [Replacement]
}

struct GrammarResponse: Decodable {
    struct Warnings: Decodable { let incompleteResults: Bool? }
    let warnings: Warnings?
    let matches: [GrammarMatch]
}

enum GrammarEdits {
    static func language(for text: String, preference: String) -> String? {
        if preference == "en-AU" || preference == "ru" { return preference }
        var en = 0, ru = 0, other = 0
        for c in text.unicodeScalars {
            switch c.value {
            case 65...90, 97...122: en += 1
            case 0x0410...0x044F, 0x0401, 0x0451: ru += 1
            default:
                if CharacterSet.letters.contains(c) { other += 1 }
            }
        }
        let total = en + ru + other
        guard total >= 5 else { return nil }
        if en * 100 >= total * 85 { return "en-AU" }
        if ru * 100 >= total * 85 { return "ru" }
        return nil // mixed/unknown language: no grammar guess
    }

    private static func commaOnly(_ old: String, _ new: String) -> Bool {
        guard old != new, old.contains(",") || new.contains(","),
              !old.contains(where: { $0.isWhitespace && $0 != " " }),
              !new.contains(where: { $0.isWhitespace && $0 != " " }) else { return false }
        func normal(_ s: String) -> String {
            s.replacingOccurrences(of: ",", with: "").split(separator: " ").joined(separator: " ")
        }
        return normal(old) == normal(new)
    }

    private static func initialCaseOnly(_ old: String, _ new: String) -> Bool {
        !old.isEmpty && old.allSatisfy(\.isLetter) && old == old.lowercased()
            && new.first?.isUppercase == true && new.lowercased() == old
            && String(new.dropFirst()) == String(old.dropFirst())
    }

    // LanguageTool offsets are interpreted as UTF-16; reject invalid ranges,
    // ambiguous alternatives, overlapping edits and word changes other than initial case.
    static func apply(_ matches: [GrammarMatch], to text: String, protectedWords: Set<String> = []) -> String {
        guard matches.count <= 200 else { return text }
        // Build UTF-16 offsets from actual Swift Character boundaries.
        // Do not turn an arbitrary server offset into a String.Index:
        // Darwin Foundation can expose indices inside a composed character.
        let characters = Array(text)
        var boundaries: [Int: Int] = [0: 0]
        var offset = 0
        for (index, character) in characters.enumerated() {
            offset += String(character).utf16.count
            boundaries[offset] = index + 1
        }
        var edits: [(Range<Int>, String)] = []
        for m in matches {
            guard m.offset >= 0, m.length >= 0,
                  m.offset <= offset, m.length <= offset - m.offset,
                  m.replacements.count == 1,
                  let start = boundaries[m.offset],
                  let end = boundaries[m.offset + m.length] else { continue }
            let range = start..<end
            let new = m.replacements[0].value
            let old = String(characters[range])
            guard new.utf16.count <= 200 else { continue }
            if commaOnly(old, new) {
                // Commas in numbers can change meaning rather than grammar.
                let before: Character? = start > 0 ? characters[start - 1] : nil
                let after: Character? = end < characters.count ? characters[end] : nil
                guard !old.contains(where: \.isNumber), !new.contains(where: \.isNumber),
                      before?.isNumber != true, after?.isNumber != true else { continue }
            } else {
                guard initialCaseOnly(old, new), !protectedWords.contains(old.lowercased()) else { continue }
            }
            edits.append((range, new))
        }
        guard edits.count <= 20 else { return text }
        edits.sort { $0.0.lowerBound > $1.0.lowerBound }
        var boundary = characters.count + 1
        var output = characters
        for (range, value) in edits {
            guard range.lowerBound < boundary, range.upperBound <= boundary else { return text }
            output.replaceSubrange(range, with: value)
            boundary = range.lowerBound
        }
        return String(output)
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class LocalGrammar {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 4
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.connectionProxyDictionary = [
            "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
            "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0
        ]
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    func check(_ text: String, preference: String, protectedWords: Set<String>, done: @escaping (String) -> Void) {
        guard let language = GrammarEdits.language(for: text, preference: preference),
              !text.contains("://"), !text.contains("@"), !text.contains("`"),
              text.utf8.count <= 16_384 else { done(text); return }
        // Hardcoded loopback, no external URL setting or redirects.
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8081/v2/check")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) else { done(text); return }
        request.httpBody = Data("language=\(language)&text=\(encoded)".utf8)
        session.dataTask(with: request) { data, response, error in
            guard error == nil, let data = data, data.count <= 1_048_576,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(GrammarResponse.self, from: data),
                  decoded.warnings?.incompleteResults != true else { done(text); return }
            done(GrammarEdits.apply(decoded.matches, to: text, protectedWords: protectedWords))
        }.resume()
    }
}
