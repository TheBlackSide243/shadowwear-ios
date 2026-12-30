import SwiftUI

/// "I tuoi colori": the color season of the person (read by the AI in a selfie, or chosen by
/// hand), the colors that suit them near the face, and the closet seen that way.
struct ColorsView: View {
    @Environment(Closet.self) private var closet
    @Environment(AIService.self) private var ai
    @State private var source: PhotoSource?
    @State private var looking = false
    @State private var error: String?
    @State private var choosing = false

    var body: some View {
        let profile = closet.profile.colors
        let season = profile.flatMap { ColorSeason(rawValue: $0.season) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let profile, let season, !choosing {
                    result(profile, season)
                } else {
                    intro
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("I tuoi colori")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource($source, multiple: false) { images in
            guard let image = images.first else { return }
            Task { await look(image) }
        }
    }

    // MARK: Before

    /// Nothing chosen yet: a selfie for the AI, or the four seasons to pick from.
    @ViewBuilder private var intro: some View {
        Text("Ci sono colori che vicino al viso ti illuminano e altri che ti spengono: dipende da pelle, occhi e capelli. Scoprili con un selfie, o scegli tu la tua stagione.").prose()
            .font(.subheadline).foregroundStyle(Theme.sub)
        Menu { PhotoSourceButtons(source: $source) } label: {
            Label("Scoprili con un selfie", systemImage: "person.crop.square.badge.camera")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.accent, in: Capsule())
                .foregroundStyle(Theme.onAccent)
        }
        .disabled(!ai.canSee || looking)
        .opacity(!ai.canSee || looking ? 0.5 : 1)
        if !ai.canSee {
            AINeeded(text: String(localized: "Per il selfie serve un'IA che guarda le foto. Senza, scegli la stagione qui sotto."))
        } else {
            Text("Alla luce del giorno, senza filtri e senza trucco pesante. Il selfie non viene salvato.").prose()
                .font(.caption).foregroundStyle(Theme.sub)
        }
        if looking {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.accent)
                Text("L'IA guarda pelle, occhi e capelli…").font(.subheadline).foregroundStyle(Theme.sub)
            }
        }
        ErrorBanner(error: $error)
        Panel("Oppure scegli tu") {
            ForEach(ColorSeason.allCases) { season in
                Button { choose(season) } label: { seasonRow(season) }
                    .buttonStyle(.plain)
                if season != ColorSeason.allCases.last { Divider().overlay(Theme.line) }
            }
        }
        if closet.profile.colors != nil {
            Button { choosing = false } label: { Text("Annulla") }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func seasonRow(_ season: ColorSeason) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(season.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(season.text).prose().font(.caption).foregroundStyle(Theme.sub)
                HStack(spacing: -4) {
                    ForEach(season.good.prefix(7), id: \.self) { key in
                        if let color = PaletteColor.named(key) { ColorDot(color: color.color, size: 20) }
                    }
                }
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.sub)
        }
        .contentShape(Rectangle())
    }

    // MARK: After

    @ViewBuilder private func result(_ profile: ColorProfile, _ season: ColorSeason) -> some View {
        let split = ColorMatch.split(closet.items, profile)
        VStack(alignment: .leading, spacing: 10) {
            Text(LocalizedStringKey(profile.byAI ? "L'IA ti vede" : "Hai scelto")).font(.caption).foregroundStyle(Theme.sub)
            Text(season.label).font(.display(.largeTitle)).foregroundStyle(Theme.text)
            Text(season.text).font(.subheadline).foregroundStyle(Theme.sub)
            // The season as a band of its colors.
            HStack(spacing: 0) {
                ForEach(profile.good, id: \.self) { key in
                    (PaletteColor.named(key)?.color ?? Theme.input).frame(height: 26)
                }
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            .accessibilityHidden(true)
            if !profile.note.isEmpty {
                Text(profile.note).prose().font(.subheadline).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()

        Panel("Ti stanno bene") { swatches(profile.good) }
        Panel("Meglio lontano dal viso") { swatches(profile.avoid) }

        if split.counted > 0 {
            Panel("Nel tuo armadio") {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(split.share)%").font(.display(.title2)).monospacedDigit().foregroundStyle(Theme.text)
                    Text("di quello che porti vicino al viso è nei tuoi colori").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                }
                Bar(value: Double(split.share) / 100, color: Theme.good)
                if !split.good.isEmpty {
                    strip(String(localized: "Nei tuoi colori: \(split.good.count)"), split.good)
                }
                if !split.avoid.isEmpty {
                    strip(String(localized: "Meglio con qualcosa di tuo vicino al viso: \(split.avoid.count)"), split.avoid)
                }
            }
        }
        Text("Contano maglie, vestiti e giacche: pantaloni, scarpe e borse stanno lontano dal viso e vanno bene di ogni colore. Nelle idee del giorno i capi nei tuoi colori pesano un po' di più.").prose()
            .font(.caption).foregroundStyle(Theme.sub)
        ErrorBanner(error: $error)
        HStack(spacing: 8) {
            Button { choosing = true } label: { Label("Cambia", systemImage: "arrow.left.arrow.right") }
                .buttonStyle(SecondaryButtonStyle())
            Button {
                closet.updateProfile { $0.colors = nil }
            } label: { Label("Togli", systemImage: "xmark") }
                .buttonStyle(SecondaryButtonStyle(color: Theme.bad))
        }
    }

    private func swatches(_ keys: [String]) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(keys.compactMap(PaletteColor.named)) { color in
                HStack(spacing: 6) {
                    ColorDot(color: color.color, size: 16)
                    Text(color.name).font(.subheadline).foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.input, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            }
        }
    }

    /// Some pieces of the closet in a row, each opening its page.
    private func strip(_ title: String, _ items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.sub)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items.prefix(20)) { item in
                        NavigationLink(value: AppRoute.item(item.id)) {
                            PieceImage(item: item)
                                .frame(width: 64, height: 74)
                                .background(Theme.stage, in: Theme.roundSmall)
                                .clipShape(Theme.roundSmall)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(item.displayName))
                    }
                }
            }
        }
    }

    private func choose(_ season: ColorSeason) {
        closet.updateProfile { $0.colors = season.profile }
        choosing = false
        error = nil
    }

    private func look(_ selfie: UIImage) async {
        error = nil
        looking = true
        defer { looking = false }
        do {
            let profile = try await ai.colors(in: selfie)
            closet.updateProfile { $0.colors = profile }
            choosing = false
        } catch {
            self.error = error.localizedDescription
        }
    }
}
