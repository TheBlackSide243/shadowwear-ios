import SwiftUI

/// "Rifallo con i miei": a photo of an outfit seen somewhere (a screenshot, a picture of a friend),
/// and the AI makes it again with the pieces of the closet. What is missing can go among the
/// things to buy. The photo is not kept.
struct RemakeView: View {
    /// A picture to start from at once: one kept among the inspirations.
    var start: UIImage?
    @Environment(Closet.self) private var closet
    @Environment(AIService.self) private var ai
    @Environment(\.scenePhase) private var scenePhase
    @State private var source: PhotoSource?
    @State private var photo: UIImage?
    @State private var pieces: [LookPiece] = []
    @State private var looking = false
    @State private var error: String?
    @State private var saved = false
    @State private var wished: Set<LookPiece.ID> = []
    /// The piece of the look a piece of the closet is being picked for, by hand.
    @State private var choosing: LookPiece?
    /// A picture is on the clipboard (a screenshot just copied): it can be pasted.
    @State private var canPaste = false

    private var matched: [Item] { pieces.compactMap { $0.match.flatMap(closet.item) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !ai.canSee {
                    Panel {
                        AINeeded(text: String(localized: "Per rifare un outfit serve un'IA che guarda le foto: il server ShadowWear o un tuo servizio IA."))
                        NavigationLink(value: MoreView.Tool.ai) { Text("Imposta l'IA") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                Text("Hai visto un outfit che ti piace? Scegli la foto o lo screenshot: l'IA guarda com'è fatto e lo rifà con i capi del tuo armadio. Quello che ti manca lo puoi mettere tra le cose da comprare. La foto non viene salvata.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                if let photo, pieces.isEmpty {
                    Image(uiImage: photo).resizable().scaledToFit()
                        .frame(maxHeight: 320)
                        .frame(maxWidth: .infinity)
                        .clipShape(Theme.round)
                }
                Menu { PhotoSourceButtons(source: $source) } label: {
                    Label(LocalizedStringKey(photo == nil ? "Scegli la foto dell'outfit" : "Un'altra foto"), systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(Theme.onAccent)
                }
                .disabled(!ai.canSee || looking)
                .opacity(!ai.canSee || looking ? 0.5 : 1)
                if canPaste, ai.canSee, !looking {
                    Button {
                        if let image = UIPasteboard.general.image { Task { await look(image) } }
                    } label: { Label("Incolla la foto copiata", systemImage: "doc.on.clipboard") }
                        .buttonStyle(SecondaryButtonStyle())
                }
                if looking {
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.accent)
                        Text("L'IA guarda l'outfit e cerca tra i tuoi capi…").font(.subheadline).foregroundStyle(Theme.sub)
                    }
                }
                ErrorBanner(error: $error)
                if let photo, !pieces.isEmpty, !looking {
                    result(photo)
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Rifallo con i miei")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource($source, multiple: false) { images in
            guard let image = images.first else { return }
            Task { await look(image) }
        }
        .sheet(item: $choosing) { piece in
            PiecePicker(exclude: Set(pieces.compactMap(\.match)), only: piece.category == .other ? nil : piece.category) { id in
                set(piece.id, to: id)
            }
        }
        .onAppear { canPaste = UIPasteboard.general.hasImages }
        .onChange(of: scenePhase) { canPaste = UIPasteboard.general.hasImages }
        .task {
            if let start, photo == nil, ai.canSee, !Demo.isOn {
                await look(start)
                return
            }
            // For the picture: a look already read, without asking anybody.
            guard Demo.screen == "remake", photo == nil else { return }
            let demo = Demo.look(closet)
            photo = demo.photo
            pieces = demo.pieces
        }
    }

    /// The photo beside the outfit made again, then piece by piece.
    @ViewBuilder private func result(_ photo: UIImage) -> some View {
        let have = matched.count
        HStack(alignment: .top, spacing: 10) {
            side("L'originale") {
                Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }
            }
            side("Con i tuoi capi") {
                OutfitCollage(items: matched, spacing: 6)
            }
        }
        Panel(String(localized: "Ne hai \(have) su \(pieces.count)")) {
            ForEach(pieces) { piece in
                row(piece)
                if piece.id != pieces.last?.id { Divider().overlay(Theme.line) }
            }
        }
        Button { save() } label: { Label("Salva come outfit", systemImage: "square.and.arrow.down") }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(have < 2 || saved)
        if saved {
            Label("Salvato negli outfit.", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.good)
        } else if have < 2 {
            Text("Per salvarlo servono almeno due capi tuoi.").prose().font(.caption).foregroundStyle(Theme.sub)
        }
    }

    private func side<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
                .frame(maxWidth: .infinity)
                .frame(height: 250)
                .clipShape(Theme.round)
                .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
            Text(title).font(.caption).foregroundStyle(Theme.sub)
        }
    }

    /// One piece of the look: what it is, and the piece of the closet that takes its place.
    @ViewBuilder private func row(_ piece: LookPiece) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(piece.what).font(.caption.weight(.semibold)).foregroundStyle(Theme.sub)
            if let item = piece.match.flatMap(closet.item) {
                PieceLine(item: item, detail: item.category.label) {
                    Menu {
                        Button { choosing = piece } label: { Label("Scegline un altro", systemImage: "arrow.left.arrow.right") }
                        Button { set(piece.id, to: nil) } label: { Label("Non ce l'ho", systemImage: "xmark") }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Theme.sub)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("Cambia"))
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: piece.category.symbol)
                        .font(.title3).foregroundStyle(Theme.sub)
                        .frame(width: 54, height: 62)
                        .background(Theme.deep, in: Theme.roundSmall)
                        .overlay(Theme.roundSmall.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    Text("Ti manca").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    let done = wished.contains(piece.id)
                    Button { wish(piece) } label: {
                        Label(LocalizedStringKey(done ? "Tra le cose da comprare" : "Da comprare"), systemImage: done ? "checkmark" : "cart")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(done)
                    Button { choosing = piece } label: { Text("Scegli dai tuoi") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private func set(_ id: LookPiece.ID, to item: Item.ID?) {
        guard let index = pieces.firstIndex(where: { $0.id == id }) else { return }
        pieces[index].match = item
        saved = false
    }

    private func wish(_ piece: LookPiece) {
        var wish = Wish(title: piece.what)
        wish.category = piece.category == .other ? nil : piece.category
        wish.notes = String(localized: "Da un outfit visto in una foto.")
        closet.add(wish)
        wished.insert(piece.id)
    }

    private func save() {
        let items = matched
        guard items.count >= 2 else { return }
        var outfit = Outfit(name: Outfit.name(for: items), items: items.map(\.id))
        outfit.notes = String(localized: "Rifatto da una foto.")
        closet.add(outfit)
        saved = true
    }

    private func look(_ image: UIImage) async {
        photo = image
        pieces = []
        wished = []
        saved = false
        error = nil
        looking = true
        defer { looking = false }
        do {
            pieces = try await ai.remake(image, items: closet.items)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
