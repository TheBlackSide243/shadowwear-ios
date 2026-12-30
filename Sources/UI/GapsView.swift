import SwiftUI

/// "Cosa ti manca": the pieces the closet does not have and that would be worn the most, worked
/// out from what is there (no AI). Each can go among the things to buy.
struct GapsView: View {
    @Environment(Closet.self) private var closet
    @Environment(WeatherService.self) private var weather
    @State private var wished: Set<String> = []

    var body: some View {
        let season = Season.of(Date(), south: (weather.place?.latitude ?? 1) < 0)
        let everyday = closet.items.filter { !$0.category.apart }
        let gaps = Gaps.find(items: closet.items, season: season)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Quale capo, se lo comprassi, useresti di più? ShadowWear guarda cosa hai e con cosa sta bene: più abbinamenti nuovi fa un capo, più in alto sta. Senza IA: conta solo il tuo armadio.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                if everyday.count < Gaps.minimum {
                    Empty(symbol: "puzzlepiece", title: "Ancora pochi capi",
                          text: "Aggiungi almeno quattro capi all'armadio: poi qui trovi cosa ti manca per vestirti con quello che hai.")
                } else if gaps.isEmpty {
                    Empty(symbol: "checkmark.seal", title: "Non ti manca niente",
                          text: "Il tuo armadio è già ben assortito: sopra, sotto e scarpe stanno insieme in tanti modi.")
                } else {
                    ForEach(gaps) { gap in card(gap) }
                    Text("Contano i colori che stanno bene insieme, quante maglie hai rispetto ai pantaloni, le scarpe, la stagione. L'abbigliamento da sci resta fuori.").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Cosa ti manca")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// One missing piece: what it is, why, what it goes with, and the button to put it on the list.
    private func card(_ gap: Gap) -> some View {
        let color = gap.color.flatMap(PaletteColor.named)
        let title = Self.title(gap)
        let done = wished.contains(gap.id) || closet.wishes.contains { !$0.bought && $0.title.lowercased() == title.lowercased() }
        let mates = gap.with.compactMap(closet.item)
        // The symbol reads on any color: dark on the light ones, light on the dark ones.
        let bright = color.map { $0.red * 0.299 + $0.green * 0.587 + $0.blue * 0.114 > 150 }
        let ink: Color = bright.map { $0 ? Color.black.opacity(0.7) : Color.white.opacity(0.85) } ?? Theme.sub
        return Panel {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: gap.category.symbol)
                    .font(.title3)
                    .foregroundStyle(ink)
                    .frame(width: 54, height: 62)
                    .background(color?.color.opacity(0.9) ?? Theme.deep, in: Theme.roundSmall)
                    .overlay(Theme.roundSmall.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(Theme.text)
                    Text(Self.reason(gap)).prose().font(.subheadline).foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if gap.unlocks > 0 {
                HStack(spacing: 10) {
                    Text(gap.unlocks == 1 ? String(localized: "1 abbinamento nuovo") : String(localized: "\(gap.unlocks) abbinamenti nuovi"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.accent, in: Capsule())
                    Spacer(minLength: 0)
                }
            }
            if !mates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Per esempio con").font(.caption).foregroundStyle(Theme.sub)
                    HStack(spacing: 8) {
                        ForEach(mates) { item in
                            NavigationLink(value: AppRoute.item(item.id)) {
                                PieceImage(item: item)
                                    .frame(width: 54, height: 62)
                                    .background(Theme.stage, in: Theme.roundSmall)
                                    .clipShape(Theme.roundSmall)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(item.displayName))
                        }
                    }
                }
            }
            Button { wish(gap, title: title) } label: {
                Label(LocalizedStringKey(done ? "Tra le cose da comprare" : "Da comprare"), systemImage: done ? "checkmark" : "cart")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(done)
        }
    }

    /// "Pantaloni neri" is hard to get right in every language: the kind of piece, then the color.
    static func title(_ gap: Gap) -> String {
        guard let color = gap.color.flatMap(PaletteColor.named) else { return gap.category.defaultName }
        return String(localized: "\(gap.category.defaultName), colore \(color.name.lowercased())")
    }

    static func reason(_ gap: Gap) -> String {
        switch gap.reason {
        case .missing: String(localized: "Non ne hai ancora: è il primo capo da prendere.")
        case .pairs: String(localized: "Un colore che non hai e che sta bene con tanti dei tuoi capi.")
        case .balance:
            gap.category == .bottom
                ? String(localized: "Hai molte più maglie che pantaloni: uno in più qui fa tanti outfit nuovi.")
                : String(localized: "Hai molti più pantaloni che maglie: una in più qui fa tanti outfit nuovi.")
        case .shoes: String(localized: "Hai un solo paio di scarpe per tutto: un secondo cambia ogni outfit.")
        case .season: String(localized: "Non hai niente di adatto a questa stagione da mettere sopra.")
        case .formal: String(localized: "Non hai niente di elegante: una camicia chiara risolve cene e colloqui.")
        }
    }

    private func wish(_ gap: Gap, title: String) {
        var wish = Wish(title: title)
        wish.category = gap.category
        wish.notes = String(localized: "Da «Cosa ti manca»: \(Self.reason(gap))")
        closet.add(wish)
        wished.insert(gap.id)
    }
}
