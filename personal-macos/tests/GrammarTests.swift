// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct GrammarTests {
    static func main() {
        func match(_ offset: Int, _ length: Int, _ replacement: String) -> GrammarMatch {
            GrammarMatch(offset: offset, length: length,
                         replacements: [.init(value: replacement)])
        }
        let text = "😀 я думаю что"
        let space = (text as NSString).range(of: " что").location
        precondition(GrammarEdits.apply([match(space, 1, ", ")], to: text) == "😀 я думаю, что")
        precondition(GrammarEdits.apply([match(1, 0, ",")], to: text) == text)
        precondition(GrammarEdits.apply([match(-1, 1, ",")], to: text) == text)
        precondition(GrammarEdits.apply([match(Int.max, 1, ",")], to: text) == text)
        precondition(GrammarEdits.apply([match(space, 1, ", new ")], to: text) == text)
        precondition(GrammarEdits.apply([match(space, 1, ", "), match(space, 1, ", ")], to: text) == text)
        precondition(GrammarEdits.apply([GrammarMatch(offset: space, length: 1,
            replacements: [.init(value: ", "), .init(value: ",")])], to: text) == text)
        precondition(GrammarEdits.language(for: "i think this works", preference: "auto") == "en-AU")
        precondition(GrammarEdits.language(for: "я думаю что это работает", preference: "auto") == "ru")
        precondition(GrammarEdits.language(for: "hello привет", preference: "auto") == nil)
        precondition(GrammarEdits.language(for: "ok", preference: "auto") == nil)
        print("11 portable grammar scenarios passed")
    }
}
