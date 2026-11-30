import SwiftUI

/// The mixer: the closet as strips to swipe (what goes above, below, the shoes), and the outfit is
/// what sits in the middle of each. A strip can be locked while the others are shuffled.
struct MixerView: View {
    @Environment(Closet.self) private var closet
    /// A dress instead of what goes above and below, and the strips added by hand (their raw
    /// values, with commas between): remembered for the next time.
    @AppStorage("mixerDress") private var dress = false
    @AppStorage("mixerExtras") private var extraKeys = ""
    @State private var picked: [Category: Item.ID] = [:]
    @State private var locked: Set<Category> = []
    @State private var shuffles = 0
    @State private var note: String?

    private var extras: Set<Category> {
        Set(extraKeys.split(separator: ",").compactMap { Category(rawValue: String($0)) })
    }

    private func has(_ kind: Category) -> Bool { closet.items.contains { $0.category == kind && !$0.stored } }

    private var strips: [(kind: Category, pieces: [Item])] {
        Mixer.kinds(dress: dress && has(.dress), extras: extras.filter(has))
            .map { ($0, Mixer.pieces($0, in: closet.items)) }
    }

    /// What is in the middle of a strip: the piece swiped to, or the first one.
    private func piece(_ strip: (kind: Category, pieces: [Item])) -> Item? {
        strip.pieces.first { $0.id == picked[strip.kind] } ?? strip.pieces.first
    }

    private var chosen: [Item] { strips.compactMap(piece) }

    private var alreadySaved: Bool {
        let ids = Set(chosen.map(\.id))
        return closet.outfits.contains { Set($0.items) == ids }
    }

    var body: some View {
        Group {
            if has(.top) || has(.bottom) || has(.dress) {
                mixer
            } else {
                ScrollView {
                    Empty(symbol: "shuffle", title: "Il mixer è vuoto",
                          text: "Aggiungi all'armadio almeno una maglia e dei pantaloni, oppure un vestito: poi li mescoli qui.")
                        .padding(.top, 60)
                }
            }
        }
        .screen()
        .navigationTitle("Mixer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    closet.wear(chosen.map(\.id))
                    note = String(localized: "Annotato nel diario di oggi.")
                } label: { Label("L'ho messo oggi", systemImage: "checkmark.circle") }
                    .disabled(chosen.isEmpty)
            }
        }
        .sensoryFeedback(.impact, trigger: shuffles)
        .onChange(of: chosen.map(\.id)) { note = nil }
        .task {
            // For the picture: a mix already made, so the strips are not all on their first piece.
            guard Demo.screen == "mixer", picked.isEmpty else { return }
            var random = SeededRandom(seed: 7)
            picked = Mixer.shuffle(strips, current: [:], locked: [], using: &random)
            if Demo.part == "locked", let first = strips.first?.kind { locked = [first] }
        }
    }

    private var mixer: some View {
        GeometryReader { g in
            let count = CGFloat(max(1, strips.count))
            let height = max(104, min(250, (g.size.height - 8 * (count - 1) - 8) / count))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(strips, id: \.kind) { strip in
                        MixerStrip(kind: strip.kind, pieces: strip.pieces, height: height,
                                   selection: selection(strip), locked: locked.contains(strip.kind)) {
                            if locked.contains(strip.kind) { locked.remove(strip.kind) } else { locked.insert(strip.kind) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .top, spacing: 0) { chips }
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
    }

    /// The piece in the middle of a strip, for the strip to read and to write as it is swiped.
    private func selection(_ strip: (kind: Category, pieces: [Item])) -> Binding<Item.ID?> {
        Binding(get: { piece(strip)?.id }, set: { if let id = $0 { picked[strip.kind] = id } })
    }

    /// A dress instead of top and bottom, and the strips that are not always there.
    @ViewBuilder private var chips: some View {
        let more = Mixer.extras.filter(has)
        if has(.dress) || !more.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if has(.dress) {
                        Chip(text: Category.dress.defaultName, systemImage: Category.dress.symbol, selected: dress) {
                            withAnimation(.snappy(duration: 0.25)) { dress.toggle() }
                        }
                    }
                    ForEach(more) { kind in
                        Chip(text: kind.defaultName, systemImage: kind.symbol, selected: extras.contains(kind)) {
                            var next = extras
                            if next.contains(kind) { next.remove(kind) } else { next.insert(kind) }
                            withAnimation(.snappy(duration: 0.25)) {
                                extraKeys = Mixer.extras.filter(next.contains).map(\.rawValue).joined(separator: ",")
                            }
                        }
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.vertical, 10)
            .background(Theme.bg)
        }
    }

    private var bar: some View {
        VStack(spacing: 8) {
            if let note {
                Label(note, systemImage: "checkmark").font(.caption).foregroundStyle(Theme.good)
            }
            HStack(spacing: 10) {
                Button { save() } label: {
                    Label(LocalizedStringKey(alreadySaved ? "Salvato" : "Salva"), systemImage: alreadySaved ? "checkmark" : "square.and.arrow.down")
                        .padding(.vertical, 4)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(alreadySaved || !Stylist.wearable(chosen))
                Button { shuffle() } label: { Label("Mescola", systemImage: "shuffle") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(Theme.bg)
    }

    private func shuffle() {
        let current = Dictionary(uniqueKeysWithValues: strips.compactMap { strip in piece(strip).map { (strip.kind, $0.id) } })
        var random = SystemRandomNumberGenerator()
        let mix = Mixer.shuffle(strips, current: current, locked: locked, using: &random)
        withAnimation(.snappy(duration: 0.45)) { picked.merge(mix) { _, new in new } }
        shuffles += 1
    }

    private func save() {
        let pieces = chosen
        guard Stylist.wearable(pieces) else { return }
        closet.add(Outfit(name: Outfit.name(for: pieces), items: pieces.map(\.id)))
        note = String(localized: "Salvato negli outfit.")
    }
}

/// One strip of the mixer: the pieces of a kind side by side, the one in the middle lit and the
/// others dimmed beside it. Swiping stops on a piece; the lock keeps it there.
///
/// Where the strip is and where it goes is worked out here, from the width of a piece: the strip
/// has an empty space at each end, so that piece number n is in the middle when the strip has
/// moved n pieces. (The system's own scroll positions stop short of the last pieces of a strip.)
private struct MixerStrip: View {
    let kind: Category
    let pieces: [Item]
    let height: CGFloat
    @Binding var selection: Item.ID?
    let locked: Bool
    let toggleLock: () -> Void
    /// The piece in the middle right now, while the strip moves.
    @State private var middle: Item.ID?
    /// The piece the strip is travelling to (a shuffle, a tap on a piece): the ones it passes on
    /// its way are not chosen.
    @State private var aim: Item.ID?

    private var lit: Item.ID? { middle ?? selection }

    var body: some View {
        GeometryReader { g in
            let card = max(1, min(height * 0.86, g.size.width * 0.46))
            let side = max(0, (g.size.width - card) / 2)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: side, height: 1)
                        ForEach(pieces) { item in
                            slot(item, card: card).id(item.id)
                        }
                        Color.clear.frame(width: side, height: 1)
                    }
                    .background {
                        GeometryReader { content in
                            let moved = -content.frame(in: .named(kind.rawValue)).minX
                            Color.clear.onChange(of: Int((moved / card).rounded())) { _, index in arrived(at: index) }
                        }
                    }
                }
                .coordinateSpace(name: kind.rawValue)
                .scrollTargetBehavior(PieceSnap(step: card))
                .scrollDisabled(locked)
                .onChange(of: selection) { _, new in travel(to: new, with: proxy, animated: true) }
                .onAppear {
                    // After the first layout: before it there is nowhere to scroll to.
                    DispatchQueue.main.async { travel(to: selection, with: proxy, animated: false) }
                }
            }
        }
        .frame(height: height)
        .background(Theme.stage, in: Theme.round)
        .clipShape(Theme.round)
        .overlay(Theme.round.strokeBorder(locked ? Theme.accent : Theme.line, lineWidth: locked ? 2 : 1))
        .overlay(alignment: .bottom) {
            Text(pieces.first { $0.id == selection }?.displayName ?? "")
                .font(.caption).foregroundStyle(Theme.sub).lineLimit(1)
                .padding(.horizontal, 50)
                .padding(.bottom, 7)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .topLeading) {
            Button(action: toggleLock) {
                Image(systemName: locked ? "lock.fill" : "lock.open")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(locked ? Theme.onAccent : Theme.sub)
                    .frame(width: 32, height: 32)
                    .background(locked ? Theme.accent : Theme.input, in: Circle())
                    .overlay(Circle().strokeBorder(locked ? Color.clear : Theme.line, lineWidth: 1))
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(locked ? String(localized: "Sblocca: \(kind.label)") : String(localized: "Blocca: \(kind.label)")))
        }
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.impact(weight: .light), trigger: locked)
    }

    private func slot(_ item: Item, card: CGFloat) -> some View {
        let on = item.id == lit
        return PieceImage(item: item)
            .padding(.top, 10)
            .padding(.bottom, 26)
            .padding(.horizontal, 6)
            .frame(width: card, height: height)
            .scaleEffect(on ? 1 : 0.68)
            .opacity(on ? 1 : 0.32)
            .animation(.snappy(duration: 0.22), value: on)
            .contentShape(Rectangle())
            .onTapGesture {
                if !locked { selection = item.id }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(item.displayName))
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// The strip has moved to another piece: it is the chosen one, unless the strip is only passing
    /// it on its way to another.
    private func arrived(at index: Int) {
        guard pieces.indices.contains(index) else { return }
        let id = pieces[index].id
        middle = id
        if let aim {
            if aim == id { self.aim = nil }
            return
        }
        if selection != id { selection = id }
    }

    /// Brings the strip to a piece chosen elsewhere (a shuffle, a tap).
    private func travel(to id: Item.ID?, with proxy: ScrollViewProxy, animated: Bool) {
        guard let id, pieces.contains(where: { $0.id == id }), id != (middle ?? pieces.first?.id) else { return }
        aim = id
        if animated {
            withAnimation(.snappy(duration: 0.45)) { proxy.scrollTo(id, anchor: .center) }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
        // Should the strip be stopped on its way (a finger on it), the piece it stopped on is the
        // chosen one: what is lit and what is chosen never stay apart.
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard aim == id else { return }
            aim = nil
            let now = middle ?? pieces.first?.id
            if now != selection { selection = now }
        }
    }
}

/// Stops the strip on a piece when a finger lets it go: its position is always a whole number of
/// pieces. When the strip is sent to a piece instead, the target is that piece with an anchor, and
/// it is left as it is (rounding it would carry the strip past the piece).
private struct PieceSnap: ScrollTargetBehavior {
    let step: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard step > 0, target.anchor == nil else { return }
        target.rect.origin.x = (target.rect.origin.x / step).rounded() * step
    }
}
