import SwiftUI

/// "Ispirazioni": the outfits seen somewhere (a screenshot, a photo of a shop window), kept on
/// boards of one's own. Each can be made again with the pieces of the closet.
struct InspirationView: View {
    @Environment(Closet.self) private var closet
    @Environment(\.scenePhase) private var scenePhase
    /// The board shown; nil for all the pictures.
    @State private var board: String?
    /// Boards just named, still without pictures.
    @State private var fresh: [String] = []
    @State private var source: PhotoSource?
    @State private var open: Inspiration.ID?
    @State private var naming = false
    @State private var name = ""
    /// A picture is on the clipboard (a screenshot just copied): it can be pasted.
    @State private var canPaste = false

    private var boards: [String] {
        let known = closet.inspirations.boards
        return known + fresh.filter { new in !known.contains { $0.lowercased() == new.lowercased() } }
    }

    var body: some View {
        let looks = closet.inspirations.on(board)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if closet.inspirations.isEmpty && fresh.isEmpty {
                    Empty(symbol: "photo.stack", title: "Nessuna ispirazione",
                          text: "Tieni qui gli outfit che vedi in giro: uno screenshot, una foto fatta per strada o in un negozio. Li dividi in bacheche e, quando vuoi, li rifai con i tuoi capi.")
                } else {
                    boardBar
                    if looks.isEmpty {
                        Text("Questa bacheca è ancora vuota: aggiungi la prima foto.").prose()
                            .font(.subheadline).foregroundStyle(Theme.sub)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(looks) { look in
                            Button { open = look.id } label: { LookCard(look: look, showBoard: board == nil) }
                                .buttonStyle(PressStyle())
                                .contextMenu { menu(look) }
                        }
                    }
                }
                Menu { PhotoSourceButtons(source: $source) } label: {
                    Label("Aggiungi foto", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(Theme.onAccent)
                }
                if canPaste {
                    Button {
                        if let image = UIPasteboard.general.image { add([image]) }
                    } label: { Label("Incolla la foto copiata", systemImage: "doc.on.clipboard") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Ispirazioni")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource($source) { images in add(images) }
        .navigationDestination(item: $open) { id in InspirationDetail(id: id) }
        .alert("Nuova bacheca", isPresented: $naming) {
            TextField("Nome", text: $name)
            Button("Crea") { create() }
            Button("Annulla", role: .cancel) { name = "" }
        } message: {
            Text("Per esempio Estate, Ufficio, Matrimonio di Giulia.")
        }
        .onAppear { canPaste = UIPasteboard.general.hasImages }
        .onChange(of: scenePhase) { canPaste = UIPasteboard.general.hasImages }
    }

    /// All the pictures, each board, and a new one.
    private var boardBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(text: String(localized: "Tutte"), count: closet.inspirations.count, selected: board == nil) { board = nil }
                ForEach(boards, id: \.self) { name in
                    Chip(text: name, count: closet.inspirations.on(name).count, selected: board?.lowercased() == name.lowercased()) { board = name }
                }
                Chip(text: String(localized: "Nuova bacheca"), systemImage: "plus", selected: false) { naming = true }
            }
        }
    }

    @ViewBuilder private func menu(_ look: Inspiration) -> some View {
        Menu {
            ForEach(boards, id: \.self) { name in
                Button(name) { move(look, to: name) }
            }
            if !look.board.isEmpty {
                Button { move(look, to: "") } label: { Label("Nessuna bacheca", systemImage: "tray") }
            }
        } label: { Label("Sposta in", systemImage: "rectangle.stack") }
        Button(role: .destructive) { closet.deleteInspiration(look.id) } label: { Label("Elimina", systemImage: "trash") }
    }

    private func add(_ images: [UIImage]) {
        for image in images { closet.addInspiration(image, board: board ?? "") }
    }

    private func move(_ look: Inspiration, to board: String) {
        var moved = look
        moved.board = board
        closet.update(moved)
    }

    private func create() {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = ""
        guard !new.isEmpty else { return }
        if let known = boards.first(where: { $0.lowercased() == new.lowercased() }) {
            board = known
        } else {
            fresh.append(new)
            board = new
        }
    }
}

/// A picture kept for inspiration, in the grid.
struct LookCard: View {
    @Environment(Closet.self) private var closet
    let look: Inspiration
    var showBoard = false

    var body: some View {
        Color.clear
            .aspectRatio(0.75, contentMode: .fit)
            .overlay {
                if let image = closet.image(of: look, thumbnail: true) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    // Not here yet: the photo comes with the next sync.
                    Image(systemName: "photo").font(.title2).foregroundStyle(Theme.sub)
                }
            }
            .background(Theme.deep)
            .clipShape(Theme.round)
            .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
            .overlay(alignment: .bottomLeading) {
                if showBoard, !look.board.isEmpty {
                    Text(look.board)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Theme.bg.opacity(0.85), in: Capsule())
                        .padding(8)
                }
            }
            .contentShape(Rectangle())
            .accessibilityLabel(Text(look.note.isEmpty ? String(localized: "Ispirazione") : look.note))
    }
}

/// One picture: big, with its board, what the person wrote about it, and "Rifallo con i miei".
struct InspirationDetail: View {
    let id: Inspiration.ID
    @Environment(Closet.self) private var closet
    @Environment(AIService.self) private var ai
    @Environment(\.dismiss) private var dismiss
    @State private var board = ""
    @State private var note = ""
    @State private var link = ""
    @State private var loaded = false
    @State private var remaking = false
    @State private var deleting = false

    var body: some View {
        ScrollView {
            if let look = closet.inspiration(id) {
                let image = closet.image(of: look)
                VStack(alignment: .leading, spacing: 18) {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(Theme.round)
                            .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
                    } else {
                        Empty(symbol: "photo", title: "La foto non è ancora qui", text: "Arriva dal server alla prossima sincronizzazione.")
                    }
                    Button { remaking = true } label: { Label("Rifallo con i miei", systemImage: "photo.on.rectangle.angled") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(image == nil || !ai.canSee)
                    if !ai.canSee {
                        AINeeded(text: String(localized: "Per rifare un outfit serve un'IA che guarda le foto: il server ShadowWear o un tuo servizio IA."))
                    }
                    Panel("Bacheca") {
                        Field(title: "Nome della bacheca", text: $board, prompt: "Nessuna")
                        let others = closet.inspirations.boards.filter { $0.lowercased() != board.trimmingCharacters(in: .whitespaces).lowercased() }
                        if !others.isEmpty {
                            FlowLayout(spacing: 8) {
                                ForEach(others, id: \.self) { name in
                                    Chip(text: name, selected: false) { board = name }
                                }
                            }
                        }
                    }
                    Panel("Appunti") {
                        TextField("Cosa ti piace di questo outfit?", text: $note, axis: .vertical)
                            .lineLimit(2...6)
                            .fontDesign(nil)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 16)
                            .background(Theme.deep, in: Theme.round)
                            .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
                        Field(title: "Da dove viene (link)", text: $link, prompt: "https://", keyboard: .URL)
                        if let url = look.url {
                            Link(destination: url) { Label("Apri il link", systemImage: "arrow.up.right.square") }
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    HStack(spacing: 8) {
                        if let image {
                            let picture = Image(uiImage: image)
                            ShareLink(item: picture, preview: SharePreview("Ispirazione", image: picture)) {
                                Label("Condividi", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                        Button { deleting = true } label: { Label("Elimina", systemImage: "trash") }
                            .buttonStyle(SecondaryButtonStyle(color: Theme.bad))
                    }
                }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
                .navigationDestination(isPresented: $remaking) { RemakeView(start: image) }
            }
        }
        .screen()
        .navigationTitle("Ispirazione")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: load)
        .onDisappear(perform: save)
        .confirmationDialog("Eliminare questa foto?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                loaded = false
                closet.deleteInspiration(id)
                dismiss()
            }
        }
    }

    private func load() {
        guard !loaded, let look = closet.inspiration(id) else { return }
        board = look.board
        note = look.note
        link = look.link
        loaded = true
    }

    /// What was written is kept when the screen is left.
    private func save() {
        guard loaded, var look = closet.inspiration(id) else { return }
        let trimmed = board.trimmingCharacters(in: .whitespacesAndNewlines)
        guard look.board != trimmed || look.note != note || look.link != link else { return }
        look.board = trimmed
        look.note = note
        look.link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        closet.update(look)
    }
}
