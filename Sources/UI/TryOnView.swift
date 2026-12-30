import SwiftUI

/// The photo of the person for "Provalo addosso": kept on this iPhone only (never synced), so it
/// does not have to be chosen every time.
@MainActor enum TryOnPhoto {
    private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("tryon-person.jpg")
    }

    static func load() -> UIImage? { UIImage(contentsOfFile: file.path) }

    static func save(_ image: UIImage) {
        try? Closet.thumbnail(image, side: 1600).jpegData(compressionQuality: 0.88)?.write(to: file, options: [.atomic, .completeFileProtection])
    }

    static func delete() { try? FileManager.default.removeItem(at: file) }
}

/// "Provalo addosso": an outfit of the closet drawn on a photo of the person, by a service that
/// makes pictures (the server's, or the person's own).
struct TryOnView: View {
    @Environment(Closet.self) private var closet
    @Environment(AIService.self) private var ai
    @State private var person: UIImage?
    @State private var outfit: Outfit.ID?
    @State private var source: PhotoSource?
    @State private var picking = false
    @State private var working = false
    @State private var result: UIImage?
    @State private var error: String?

    private var chosen: Outfit? { outfit.flatMap(closet.outfit) }

    /// The pieces that go to the service: the ones with a photo, the clothes first, five at most.
    private var sent: [Item] {
        guard let chosen else { return [] }
        return TryOn.pieces(closet.pieces(of: chosen).filter { !$0.photos.isEmpty })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Guarda come ti sta un outfit prima di metterlo: scegli una tua foto e un outfit, e un servizio che crea immagini te lo disegna addosso.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                if !ai.canDress {
                    Panel {
                        AINeeded(text: String(localized: "Serve un servizio che crea immagini: si imposta sul sito del server ShadowWear, oppure qui con un tuo servizio IA e il suo modello per le immagini."))
                        NavigationLink(value: MoreView.Tool.ai) { Text("Imposta l'IA") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    personSide
                    outfitSide
                }
                if person != nil {
                    Text("La tua foto resta su questo iPhone. Parte, insieme alle foto dei capi, solo quando tocchi «Provalo addosso», verso il servizio delle immagini che hai impostato.").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                }
                Button { Task { await dress() } } label: {
                    HStack {
                        if working { ProgressView().tint(Theme.onAccent) }
                        Label(LocalizedStringKey(working ? "Lo disegno…" : "Provalo addosso"), systemImage: "wand.and.stars")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(working || person == nil || sent.isEmpty || !ai.canDress)
                if working {
                    Text("Può volerci anche un minuto: lascia aperta questa schermata.").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                } else if let chosen, closet.pieces(of: chosen).count > sent.count {
                    Text("Mando \(sent.count) capi: quelli con una foto, prima i vestiti e poi le scarpe, al massimo \(TryOn.limit).").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                }
                ErrorBanner(error: $error)
                if let result {
                    shown(result)
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Provalo addosso")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource($source, multiple: false) { images in
            guard let image = images.first else { return }
            person = image
            result = nil
            if !Demo.isOn { TryOnPhoto.save(image) }
        }
        .sheet(isPresented: $picking) {
            OutfitChooser { id in
                outfit = id
                result = nil
            }
        }
        .task {
            guard person == nil else { return }
            if Demo.isOn {
                guard Demo.screen == "tryon" else { return }
                person = Demo.person()
                outfit = closet.outfits.first?.id
            } else {
                person = TryOnPhoto.load()
            }
        }
    }

    /// The photo of the person, or the place to choose it.
    private var personSide: some View {
        VStack(spacing: 8) {
            Menu {
                PhotoSourceButtons(source: $source)
                if person != nil {
                    Button(role: .destructive) {
                        person = nil
                        result = nil
                        TryOnPhoto.delete()
                    } label: { Label("Togli la foto", systemImage: "trash") }
                }
            } label: {
                Group {
                    if let person {
                        Color.clear.overlay { Image(uiImage: person).resizable().scaledToFill() }
                    } else {
                        Theme.deep.overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "figure.stand").font(.largeTitle).foregroundStyle(Theme.accent)
                                Text("La tua foto").font(.caption).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 250)
                .clipShape(Theme.round)
                .overlay(Theme.round.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: person == nil ? [5, 5] : [])))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(LocalizedStringKey(person == nil ? "Scegli la tua foto" : "Cambia la tua foto")))
            Text(LocalizedStringKey(person == nil ? "Intera, in piedi, di fronte" : "Tu")).font(.caption).foregroundStyle(Theme.sub)
        }
    }

    /// The outfit to try, or the place to choose it.
    private var outfitSide: some View {
        VStack(spacing: 8) {
            Button { picking = true } label: {
                Group {
                    if let chosen {
                        OutfitCollage(items: closet.pieces(of: chosen), spacing: 6)
                    } else {
                        Theme.deep.overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "square.stack.3d.up").font(.largeTitle).foregroundStyle(Theme.accent)
                                Text("L'outfit").font(.caption).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 250)
                .clipShape(Theme.round)
                .overlay(Theme.round.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: chosen == nil ? [5, 5] : [])))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(closet.outfits.isEmpty)
            .accessibilityLabel(Text(LocalizedStringKey(chosen == nil ? "Scegli l'outfit" : "Cambia l'outfit")))
            Text(chosen?.displayName ?? (closet.outfits.isEmpty ? String(localized: "Prima salva un outfit") : String(localized: "Scegli un outfit")))
                .font(.caption).foregroundStyle(Theme.sub).lineLimit(1)
        }
    }

    @ViewBuilder private func shown(_ image: UIImage) -> some View {
        let picture = Image(uiImage: image)
        VStack(alignment: .leading, spacing: 12) {
            picture.resizable().scaledToFit()
                .frame(maxWidth: .infinity)
                .clipShape(Theme.round)
                .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
                .accessibilityLabel(Text("Tu con l'outfit addosso"))
            ShareLink(item: picture, preview: SharePreview("Provalo addosso", image: picture)) {
                Label("Salva o condividi", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryButtonStyle())
            Text("È un disegno fatto da un'IA: dà un'idea dell'insieme, non della vestibilità. L'immagine non viene salvata nell'app.").prose()
                .font(.caption).foregroundStyle(Theme.sub)
        }
    }

    private func dress() async {
        guard let person else { return }
        let pieces: [(name: String, image: UIImage)] = sent.compactMap { item in
            guard let photo = item.photos.first, let image = closet.image(of: photo, thumbnail: false) else { return nil }
            return (name: item.displayName, image: image)
        }
        guard !pieces.isEmpty else {
            error = String(localized: "I capi di questo outfit non hanno foto.")
            return
        }
        error = nil
        working = true
        defer { working = false }
        do {
            result = try await ai.tryOn(person: person, pieces: pieces)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
