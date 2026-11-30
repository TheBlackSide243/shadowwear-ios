import Foundation

/// A piece of an outfit seen in a photo, and the piece of the closet that stands in for it.
struct LookPiece: Identifiable, Equatable {
    let id = UUID()
    /// What it is, in a few words: "Giacca di pelle nera".
    var what: String
    var category: Category
    /// PaletteColor keys, the main one first.
    var colors: [String] = []
    /// The piece of the closet that takes its place, or nil when nothing is close enough.
    var match: Item.ID?
}

/// "Rifallo con i miei": an outfit seen in a photo, made again with the pieces of the closet.
/// The AI says what is in the photo and proposes the pieces; the app checks the answer and fills
/// what the AI left out. Pure functions, so they can be tested.
enum Remake {
    /// More pieces than this in one outfit are a mistake of the model.
    static let limit = 8
    /// From here up a piece of the closet is close enough to stand in.
    static let enough = 2.0

    /// Colors that look alike from a distance: one stands in for the other, less well than the same.
    private static let families: [Set<String>] = [
        ["blue", "navy", "lightblue"], ["red", "burgundy"], ["beige", "brown"], ["white", "beige"],
        ["black", "grey"], ["green", "olive"], ["pink", "purple"], ["orange", "yellow"],
    ]

    /// The AI's answer as pieces: `list` is the numbered closet the AI was shown, `items` what the
    /// app may pick from when the AI proposed nothing (or something of another kind).
    static func read(_ object: [String: Any], list: [Item], items: [Item]) -> [LookPiece] {
        let entries = (object["pieces"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        var taken = Set<Item.ID>()
        var pieces: [LookPiece] = []
        var proposed: [Int?] = []
        for entry in entries.prefix(limit) {
            let what = String(AIJSON.string(entry["what"]).prefix(60))
            let category = Category(rawValue: AIJSON.string(entry["category"]).lowercased()) ?? .other
            guard !what.isEmpty || category != .other else { continue }
            var colors: [String] = []
            for word in AIJSON.strings(entry["colors"]) {
                if let key = PaletteColor.key(forWord: word), !colors.contains(key) { colors.append(key) }
            }
            pieces.append(LookPiece(what: what.isEmpty ? category.defaultName : what, category: category, colors: Array(colors.prefix(3))))
            proposed.append(AIJSON.ints([entry["match"] as Any]).first)
        }
        // What the AI proposed first, when it is a piece of the list, of the right kind, not used twice.
        for index in pieces.indices {
            guard let n = proposed[index], n >= 1, n <= list.count else { continue }
            let item = list[n - 1]
            guard fits(item.category, pieces[index].category), taken.insert(item.id).inserted else { continue }
            pieces[index].match = item.id
        }
        // Then the closest piece of the closet for what is still without one.
        for index in pieces.indices where pieces[index].match == nil {
            guard let item = closest(to: pieces[index], in: items, taken: taken) else { continue }
            pieces[index].match = item.id
            taken.insert(item.id)
        }
        return pieces
    }

    /// Whether a piece of the closet of one kind can stand in for one seen as another kind: the same
    /// kind, or one of the pairs models mix up (a shirt worn open as a jacket, a cardigan).
    static func fits(_ own: Category, _ seen: Category) -> Bool {
        if own == seen || seen == .other { return true }
        return Set([own, seen]) == [.top, .outerwear]
    }

    /// The piece of the closet closest to one of the look, when one is close enough: the same kind,
    /// then the color and the words of its name.
    static func closest(to piece: LookPiece, in items: [Item], taken: Set<Item.ID> = []) -> Item? {
        let scored = items.filter { !taken.contains($0.id) && !$0.stored && $0.category == piece.category }
            .map { ($0, similarity($0, piece)) }
            .filter { $0.1 >= enough }
        return scored.max { $0.1 < $1.1 }?.0
    }

    /// How much a piece of the closet looks like one of the look: 0 for nothing in common.
    static func similarity(_ item: Item, _ piece: LookPiece) -> Double {
        var score = 0.0
        if let seen = piece.colors.first {
            if item.colors.first == seen {
                score += 3
            } else if item.colors.contains(seen) || item.colors.first.map({ piece.colors.contains($0) }) == true {
                score += 2
            } else if let own = item.colors.first, families.contains(where: { $0.contains(own) && $0.contains(seen) }) {
                score += 1.2
            }
        }
        let own = words(item.displayName + " " + item.style + " " + item.material + " " + item.pattern)
        score += Double(min(2, words(piece.what).intersection(own).count)) * 1.5
        return score
    }

    /// The words of a name that say something: four letters or more, without accents or capitals.
    static func words(_ text: String) -> Set<String> {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return Set(plain.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 4 })
    }
}
