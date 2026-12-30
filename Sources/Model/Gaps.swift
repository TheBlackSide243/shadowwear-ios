import Foundation

/// A piece the closet does not have and that would be worn a lot: what kind, which color, why,
/// and how many new outfits it makes with what is already there.
struct Gap: Identifiable, Equatable {
    enum Reason: String, Equatable {
        /// No piece of this kind at all.
        case missing
        /// A color the closet lacks, that goes with many pieces.
        case pairs
        /// Many pieces on one side and few on the other (tops and bottoms).
        case balance
        /// One pair of shoes for everything.
        case shoes
        /// Nothing for the season that is coming or is here.
        case season
        /// Nothing dressed up.
        case formal
    }

    var category: Category
    /// PaletteColor key, nil when any color will do.
    var color: String?
    var reason: Reason
    /// New combinations of a top and a bottom (or a dress) the piece makes.
    var unlocks: Int
    /// Some of the pieces it goes with, for the pictures.
    var with: [Item.ID] = []
    /// How much it is worth, for the order.
    var score: Double = 0

    var id: String { "\(category.rawValue)-\(color ?? "any")-\(reason.rawValue)" }
}

/// "Cosa ti manca": what to buy next, worked out from the closet without the AI. A piece is worth
/// buying when it goes with many of the pieces already there. Pure functions, so they can be tested.
enum Gaps {
    /// With fewer pieces than this there is nothing to work out yet.
    static let minimum = 4

    /// The colors proposed for what is worn above, the most useful first.
    static let topColors = ["white", "black", "grey", "navy", "beige", "lightblue", "blue", "olive", "burgundy", "green", "brown"]
    /// And below: jeans first.
    static let bottomColors = ["blue", "black", "beige", "grey", "navy", "olive", "brown", "white"]

    /// A stand-in for a piece that does not exist yet, to ask the Stylist whether colors fight.
    private static func ghost(_ category: Category, _ color: String) -> Item {
        Item(name: "", category: category, colors: [color])
    }

    /// The pieces of `others` a new piece of this kind and color goes with: the colors do not fight.
    static func partners(_ category: Category, _ color: String, among others: [Item]) -> [Item] {
        let piece = ghost(category, color)
        return others.filter { Stylist.clash([piece, $0]) == 0 }
    }

    /// What is missing, the most useful first, at most two for each kind of piece.
    static func find(items: [Item], season: Season, limit: Int = 6) -> [Gap] {
        // The ski gear is a closet of its own.
        let items = items.filter { !$0.category.apart }
        guard items.count >= minimum else { return [] }
        let tops = items.filter { $0.category == .top }
        let bottoms = items.filter { $0.category == .bottom }
        let dresses = items.filter { $0.category == .dress }
        let shoes = items.filter { $0.category == .shoes }
        let coats = items.filter { $0.category == .outerwear }
        // What can be worn today: a top with a bottom whose colors do not fight, or a dress.
        let pairs = tops.reduce(0) { total, top in total + bottoms.filter { Stylist.clash([top, $0]) == 0 }.count }
        let bases = pairs + dresses.count
        var gaps: [Gap] = []

        func sample(_ pieces: [Item]) -> [Item.ID] { Array(pieces.sorted { $0.created > $1.created }.prefix(4).map(\.id)) }

        // Whole kinds that are not there.
        if tops.isEmpty && !bottoms.isEmpty {
            gaps.append(Gap(category: .top, color: firstMissing(topColors, in: tops), reason: .missing, unlocks: bottoms.count,
                            with: sample(bottoms), score: 100))
        }
        if bottoms.isEmpty && !tops.isEmpty {
            gaps.append(Gap(category: .bottom, color: firstMissing(bottomColors, in: bottoms), reason: .missing, unlocks: tops.count,
                            with: sample(tops), score: 100))
        }
        if shoes.isEmpty && bases > 0 {
            gaps.append(Gap(category: .shoes, color: nil, reason: .missing, unlocks: bases, with: sample(tops + dresses), score: 90))
        }
        // No jacket at all: the first thing to buy in the cold months, something to think about in the warm ones.
        if coats.isEmpty && bases > 0 {
            gaps.append(Gap(category: .outerwear, color: nil, reason: .missing, unlocks: bases, with: sample(tops + dresses),
                            score: season == .autumn || season == .winter ? 85 : 2.5))
        }

        // Colors that are not there and go with a lot of what is.
        func colors(_ category: Category, _ candidates: [String], own: [Item], others: [Item], lopsided: Bool) {
            guard !own.isEmpty, !others.isEmpty else { return }
            let had = Set(own.compactMap(\.colors.first))
            for (rank, color) in candidates.enumerated() where !had.contains(color) {
                let mates = partners(category, color, among: others)
                guard mates.count >= 2 else { continue }
                // The same count for every neutral: the order of the list breaks the tie.
                var score = Double(mates.count) - Double(rank) * 0.15
                if lopsided { score += Double(others.count) * 0.5 }
                gaps.append(Gap(category: category, color: color, reason: lopsided ? .balance : .pairs, unlocks: mates.count,
                                with: sample(mates), score: score))
            }
        }
        // Three times more of one than of the other: a piece on the short side does the most.
        let fewBottoms = !bottoms.isEmpty && tops.count >= bottoms.count * 3
        let fewTops = !tops.isEmpty && bottoms.count >= tops.count * 3
        colors(.bottom, bottomColors, own: bottoms, others: tops, lopsided: fewBottoms)
        colors(.top, topColors, own: tops, others: bottoms, lopsided: fewTops)

        // One pair of shoes for everything.
        if shoes.count == 1 && bases >= 4 {
            let had = shoes.first?.colors.first
            let neutrals: [String] = ["white", "black", "brown"]
            let color: String? = neutrals.first { $0 != had }
            gaps.append(Gap(category: .shoes, color: color, reason: .shoes, unlocks: bases, with: sample(tops + dresses),
                            score: Double(bases) * 0.6))
        }

        // Nothing for the season: a warm piece above in the cold months, a light one in the warm ones.
        if !tops.isEmpty {
            let cold = season == .autumn || season == .winter
            let fitting = tops.filter { $0.effectiveWarmth == (cold ? .warm : .light) || ($0.seasons.contains(season)) }
            if fitting.isEmpty {
                gaps.append(Gap(category: .top, color: nil, reason: .season, unlocks: bottoms.count, with: sample(bottoms),
                                score: Double(bottoms.count) + 3))
            }
        }

        // Nothing dressed up, in a closet that is not small any more.
        let dressy = items.filter { $0.formality == .formal || $0.formality == .smart }
        let said = items.filter { $0.formality != nil }
        if items.count >= 8, dressy.isEmpty, said.count >= items.count / 2 {
            gaps.append(Gap(category: .top, color: firstMissing(["white", "lightblue"], in: []), reason: .formal, unlocks: bottoms.count,
                            with: sample(bottoms), score: Double(bottoms.count) + 1))
        }

        // The best first, two for each kind of piece at most, and each kind and color once.
        var seen = Set<String>()
        var perKind: [Category: Int] = [:]
        var out: [Gap] = []
        for gap in gaps.sorted(by: { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }) {
            guard seen.insert("\(gap.category.rawValue)-\(gap.color ?? "any")").inserted, perKind[gap.category, default: 0] < 2 else { continue }
            perKind[gap.category, default: 0] += 1
            out.append(gap)
            if out.count == limit { break }
        }
        return out
    }

    private static func firstMissing(_ colors: [String], in own: [Item]) -> String? {
        let had = Set(own.compactMap(\.colors.first))
        return colors.first { !had.contains($0) }
    }
}
