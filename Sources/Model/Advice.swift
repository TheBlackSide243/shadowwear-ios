import Foundation

/// An answer of the stylist, read: the words to show, and the outfit it proposes when it proposes one.
struct StylistAnswer: Equatable {
    var text: String
    var outfit: [Item]
}

/// "Stasera ho una cena elegante": the stylist answers with words and, when it proposes something
/// to wear, with a last line that lists the pieces ("OUTFIT: [3] [7] [12]"). Here that line is read
/// and taken out of the words. Pure functions, so they can be tested.
enum Advice {
    /// More pieces than this in one outfit are a mistake of the model.
    static let limit = 8

    /// `list` is the numbered closet the AI was shown.
    static func read(_ answer: String, list: [Item]) -> StylistAnswer {
        var kept: [String] = []
        var named: [Item]?
        for line in answer.components(separatedBy: .newlines) {
            if let numbers = outfitLine(line) {
                // The last such line counts, when the model wrote more than one.
                named = pieces(numbers, in: list)
            } else {
                kept.append(line)
            }
        }
        let text = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if let named {
            return StylistAnswer(text: text, outfit: named.count >= 2 ? named : [])
        }
        // No line: the pieces it named are the outfit only when they make exactly one.
        let said = pieces(numbers(in: text, bracketed: true), in: list)
        return StylistAnswer(text: text, outfit: complete(said) ? said : [])
    }

    /// The numbers of a line that lists an outfit ("OUTFIT: [3] [7]", "**Outfit:** 3, 7"), or nil
    /// for any other line.
    static func outfitLine(_ line: String) -> [Int]? {
        let plain = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t*_#>-•"))
        guard plain.lowercased().hasPrefix("outfit") else { return nil }
        let rest = plain.dropFirst(6).drop { " *_".contains($0) }
        guard let colon = rest.first, colon == ":" || colon == "：" else { return nil }
        return numbers(in: String(rest.dropFirst()), bracketed: false)
    }

    /// The numbers written in a text, in order: only the ones in square brackets, or all of them.
    static func numbers(in text: String, bracketed: Bool) -> [Int] {
        let pattern = bracketed ? #"\[(\d{1,3})\]"# : #"(?<!\d)(\d{1,3})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).flatMap { Int(text[$0]) }
        }
    }

    /// The pieces of the list with those numbers, each once, in order.
    static func pieces(_ numbers: [Int], in list: [Item]) -> [Item] {
        var out: [Item] = []
        for n in numbers where n >= 1 && n <= list.count && out.count < limit {
            let item = list[n - 1]
            if !out.contains(where: { $0.id == item.id }) { out.append(item) }
        }
        return out
    }

    /// The pieces are one outfit and nothing else: a dress, or one bottom with one or two tops, and
    /// no more than one pair of shoes, one coat and one bag. Two pairs of trousers are a choice
    /// between outfits, not an outfit.
    static func complete(_ pieces: [Item]) -> Bool {
        guard pieces.count >= 2, pieces.count <= 7 else { return false }
        func count(_ kind: Category) -> Int { pieces.filter { $0.category == kind }.count }
        let body = (count(.dress) == 1 && count(.bottom) == 0 && count(.top) <= 1)
            || (count(.dress) == 0 && count(.bottom) == 1 && (1...2).contains(count(.top)))
        return body && count(.shoes) <= 1 && count(.outerwear) <= 1 && count(.bag) <= 1 && count(.accessory) <= 2
    }
}
