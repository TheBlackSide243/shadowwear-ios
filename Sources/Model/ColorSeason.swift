import Foundation

/// The four color seasons: a way of saying which colors suit a person near the face, from the
/// tone of the skin, the eyes and the hair. The raw values are stored in the profile: never rename.
enum ColorSeason: String, CaseIterable, Identifiable {
    case spring, summer, autumn, winter

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spring: String(localized: "Primavera")
        case .summer: String(localized: "Estate")
        case .autumn: String(localized: "Autunno")
        case .winter: String(localized: "Inverno")
        }
    }

    /// The season in three words.
    var text: String {
        switch self {
        case .spring: String(localized: "Calda, chiara e luminosa")
        case .summer: String(localized: "Fredda, chiara e morbida")
        case .autumn: String(localized: "Calda, profonda e terrosa")
        case .winter: String(localized: "Fredda, profonda e netta")
        }
    }

    /// The colors of the palette of the app that suit it, the best first.
    var good: [String] {
        switch self {
        case .spring: ["beige", "orange", "yellow", "green", "lightblue", "pink", "white", "red", "brown"]
        case .summer: ["lightblue", "grey", "pink", "purple", "navy", "blue", "white", "burgundy"]
        case .autumn: ["brown", "olive", "orange", "burgundy", "beige", "yellow", "green", "navy"]
        case .winter: ["black", "white", "navy", "red", "blue", "purple", "burgundy", "grey", "pink"]
        }
    }

    /// And the ones that take the light off the face.
    var avoid: [String] {
        switch self {
        case .spring: ["black", "grey", "burgundy", "purple"]
        case .summer: ["orange", "yellow", "black", "brown", "olive"]
        case .autumn: ["black", "pink", "lightblue", "grey", "purple"]
        case .winter: ["beige", "brown", "orange", "olive", "yellow"]
        }
    }

    var profile: ColorProfile { ColorProfile(season: rawValue, good: good, avoid: avoid) }
}

/// "I tuoi colori": which pieces of the closet are in the colors that suit the person. Only what
/// is worn near the face counts. Pure functions, so they can be tested.
enum ColorMatch {
    enum Verdict: Equatable { case good, avoid, neutral }

    /// Trousers, shoes and bags are far from the face: any color will do.
    static let nearFace: Set<Category> = [.top, .dress, .outerwear]

    /// What the main color of a piece does for the person; nil for a piece that is not near the
    /// face or has no color written.
    static func verdict(_ item: Item, _ profile: ColorProfile) -> Verdict? {
        guard nearFace.contains(item.category), let color = item.colors.first else { return nil }
        if profile.good.contains(color) { return .good }
        if profile.avoid.contains(color) { return .avoid }
        return .neutral
    }

    struct Split: Equatable {
        var good: [Item] = []
        var avoid: [Item] = []
        var neutral: [Item] = []

        var counted: Int { good.count + avoid.count + neutral.count }
        /// How much of what is worn near the face is in the right colors, 0...100.
        var share: Int { counted == 0 ? 0 : Int((Double(good.count) / Double(counted) * 100).rounded()) }
    }

    /// The closet in three: what suits, what does not, what is in between. The ski gear is left out.
    static func split(_ items: [Item], _ profile: ColorProfile) -> Split {
        var out = Split()
        for item in items.sorted(by: { $0.created > $1.created }) where !item.category.apart {
            switch verdict(item, profile) {
            case .good?: out.good.append(item)
            case .avoid?: out.avoid.append(item)
            case .neutral?: out.neutral.append(item)
            case nil: break
            }
        }
        return out
    }

    /// The AI's answer about a selfie as a profile: a season it knows, and its colors kept to the
    /// palette of the app. When it names no colors (or the same color on both sides), the ones of
    /// the season fill in.
    static func read(_ object: [String: Any]) -> ColorProfile? {
        let word = AIJSON.string(object["season"]).lowercased()
        let names: [String: ColorSeason] = ["spring": .spring, "summer": .summer, "autumn": .autumn, "fall": .autumn, "winter": .winter,
                                             "primavera": .spring, "estate": .summer, "autunno": .autumn, "inverno": .winter]
        guard let season = names.first(where: { word.contains($0.key) })?.value else { return nil }
        func keys(_ value: Any?) -> [String] {
            var out: [String] = []
            for word in AIJSON.strings(value) {
                if let key = PaletteColor.key(forWord: word), !out.contains(key) { out.append(key) }
            }
            return out
        }
        var good = keys(object["best"])
        var avoid = keys(object["avoid"])
        // Too few colors named: the ones of the season, without what it said to avoid.
        if good.count < 3 {
            good = season.good.filter { !avoid.contains($0) }
        } else {
            avoid = avoid.filter { !good.contains($0) }
        }
        if avoid.isEmpty { avoid = season.avoid.filter { !good.contains($0) } }
        return ColorProfile(season: season.rawValue, good: good, avoid: avoid,
                            note: String(AIJSON.string(object["why"]).prefix(300)), byAI: true)
    }
}
