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
        precondition(GrammarEdits.apply([match(0, 6, "Sydney")], to: "sydney") == "Sydney")
        precondition(GrammarEdits.apply([match(0, 6, "Sydney")], to: "sydney", protectedWords: ["sydney"]) == "sydney")
        precondition(GrammarEdits.apply([match(0, 6, "Sydney")], to: "SYDNEY") == "SYDNEY")
        precondition(GrammarEdits.apply([match(1, 1, "")], to: "1,000") == "1,000")
        let combined = "e\u{301} привет"
        precondition(GrammarEdits.apply([match(1, 0, ",")], to: combined) == combined)
        let family = "👨‍👩‍👧‍👦 привет"
        precondition(GrammarEdits.apply([match(2, 0, ",")], to: family) == family)
        precondition(GrammarEdits.apply([match(0, 0, ",")], to: "hello") == ",hello")
        precondition(GrammarEdits.apply([match(5, 0, ",")], to: "hello") == "hello,")
        precondition(GrammarEdits.apply([match(0, 0, ",")], to: "") == ",")
        let multi = "one two three"
        precondition(GrammarEdits.apply([match(3, 0, ","), match(7, 0, ",")], to: multi) == "one, two, three")
        print("21 portable grammar scenarios passed")
    }
}
