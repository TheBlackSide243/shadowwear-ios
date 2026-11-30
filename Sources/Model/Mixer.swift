import Foundation

/// The mixer: the closet as strips to swipe, one for each kind of piece, and the outfit is what
/// sits in the middle of each. Pure functions, so they can be tested.
enum Mixer {
    /// The strips there can be, from the head to the feet.
    static let order: [Category] = [.outerwear, .top, .dress, .bottom, .shoes, .bag, .accessory]
    /// The strips added by hand: the others are always there.
    static let extras: [Category] = [.outerwear, .bag, .accessory]

    /// The strips on screen: a dress takes the place of what is worn above and below, and the
    /// extra ones are there when chosen.
    static func kinds(dress: Bool, extras chosen: Set<Category>) -> [Category] {
        order.filter { kind in
            switch kind {
            case .top, .bottom: !dress
            case .dress: dress
            case .shoes: true
            default: chosen.contains(kind)
            }
        }
    }

    /// The pieces of a strip, the newest first: not the ones put away for the season.
    static func pieces(_ kind: Category, in items: [Item]) -> [Item] {
        items.filter { $0.category == kind && !$0.stored }.sorted { $0.created > $1.created }
    }

    /// A new mix. The locked strips keep their piece, the others take one by chance: out of a few
    /// tries the one whose colors fight least, and not the outfit that is already there when
    /// another one can be made.
    static func shuffle<R: RandomNumberGenerator>(_ strips: [(kind: Category, pieces: [Item])], current: [Category: Item.ID],
                                                  locked: Set<Category>, using random: inout R) -> [Category: Item.ID] {
        var best: [Category: Item.ID]?
        var bestClash = Double.infinity
        for _ in 0..<8 {
            var mix: [Category: Item.ID] = [:]
            var chosen: [Item] = []
            for strip in strips {
                let kept = locked.contains(strip.kind) ? strip.pieces.first { $0.id == current[strip.kind] } : nil
                guard let piece = kept ?? strip.pieces.randomElement(using: &random) else { continue }
                mix[strip.kind] = piece.id
                chosen.append(piece)
            }
            guard mix != current else { continue }
            let clash = Stylist.clash(chosen)
            if clash < bestClash {
                best = mix
                bestClash = clash
            }
            if clash == 0 { break }
        }
        return best ?? current
    }
}

extension Outfit {
    /// The name an outfit takes when none was written: what is worn above and below.
    static func name(for pieces: [Item]) -> String {
        pieces.filter { [.top, .dress, .bottom].contains($0.category) }
            .prefix(2).map(\.displayName).joined(separator: " + ")
    }
}
