import Foundation

/// "Le mie taglie": the sizes the person wears, read from the pieces of the closet (brand and size
/// of each) and from the ones written by hand. Pure functions, so they can be tested.
enum Sizes {
    /// The kinds of piece a size makes sense for, in the order they are shown.
    static let kinds: [Category] = [.top, .bottom, .dress, .outerwear, .shoes, .ski, .accessory, .bag, .other]

    /// The size of a kind of piece: for a brand, or the usual one.
    struct Entry: Identifiable, Equatable {
        var category: Category
        var size: String
        /// How many pieces of the closet say so (0 for a size written by hand).
        var count: Int
        /// The note it comes from, when it was written by hand.
        var note: SizeNote.ID?
        /// Not the size the person usually wears of this kind: worth remembering.
        var differs = false

        var id: String { category.rawValue + "|" + size + "|" + (note?.uuidString ?? "") }
    }

    struct Brand: Identifiable, Equatable {
        var name: String
        var entries: [Entry]
        var id: String { name.lowercased() }
    }

    /// A size as written on a label: no spaces around, letters in capitals ("m" is M).
    static func clean(_ size: String) -> String {
        size.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func name(_ brand: String) -> String {
        brand.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The size worn most often for each kind of piece: the one written by hand without a brand
    /// when there is one, otherwise the one most pieces have (the newest piece wins a tie).
    static func usual(items: [Item], notes: [SizeNote]) -> [Entry] {
        kinds.compactMap { kind in
            if let note = notes.last(where: { name($0.brand).isEmpty && $0.category == kind && !clean($0.size).isEmpty }) {
                return Entry(category: kind, size: clean(note.size), count: 0, note: note.id)
            }
            let sized = items.filter { $0.category == kind && !clean($0.size).isEmpty }
            guard let best = commonest(sized) else { return nil }
            return Entry(category: kind, size: best.size, count: best.count)
        }
    }

    /// The size most pieces have, and how many; the newest piece wins a tie.
    private static func commonest(_ items: [Item]) -> (size: String, count: Int)? {
        var counts: [String: Int] = [:]
        var newest: [String: Date] = [:]
        for item in items {
            let size = clean(item.size)
            counts[size, default: 0] += 1
            newest[size] = max(newest[size] ?? .distantPast, item.created)
        }
        let best = counts.max { a, b in
            a.value != b.value ? a.value < b.value : (newest[a.key] ?? .distantPast) < (newest[b.key] ?? .distantPast)
        }
        return best.map { ($0.key, $0.value) }
    }

    /// Brand by brand, in alphabetical order: the size of each kind of piece, from the closet and
    /// from the notes. A size that is not the usual one of its kind is marked.
    static func brands(items: [Item], notes: [SizeNote]) -> [Brand] {
        let usual = Dictionary(usual(items: items, notes: notes).map { ($0.category, $0.size) }, uniquingKeysWith: { a, _ in a })
        var names: [String: String] = [:]
        var pieces: [String: [Item]] = [:]
        for item in items where !name(item.brand).isEmpty && !clean(item.size).isEmpty {
            let key = name(item.brand).lowercased()
            if names[key] == nil { names[key] = name(item.brand) }
            pieces[key, default: []].append(item)
        }
        var written: [String: [SizeNote]] = [:]
        for note in notes where !name(note.brand).isEmpty && !clean(note.size).isEmpty {
            let key = name(note.brand).lowercased()
            if names[key] == nil { names[key] = name(note.brand) }
            written[key, default: []].append(note)
        }
        return names.keys.sorted { (names[$0] ?? "").localizedStandardCompare(names[$1] ?? "") == .orderedAscending }.map { key in
            var entries: [Entry] = []
            for kind in kinds {
                // What was written by hand comes first: it is what the person decided.
                for note in written[key] ?? [] where note.category == kind {
                    entries.append(Entry(category: kind, size: clean(note.size), count: 0, note: note.id))
                }
                let own = (pieces[key] ?? []).filter { $0.category == kind }
                var counts: [String: Int] = [:]
                for item in own { counts[clean(item.size), default: 0] += 1 }
                for (size, count) in counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key })
                where !entries.contains(where: { $0.category == kind && $0.size == size }) {
                    entries.append(Entry(category: kind, size: size, count: count))
                }
            }
            // Notes of a brand without a kind of piece ("Vetta: L") come last.
            for note in written[key] ?? [] where note.category == nil {
                entries.append(Entry(category: .other, size: clean(note.size), count: 0, note: note.id))
            }
            for index in entries.indices {
                if let own = usual[entries[index].category], own != entries[index].size { entries[index].differs = true }
            }
            return Brand(name: names[key] ?? key, entries: entries)
        }
    }

    /// The brands whose name has what was typed, ignoring capitals and accents.
    static func search(_ brands: [Brand], _ query: String) -> [Brand] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return brands }
        return brands.filter { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
