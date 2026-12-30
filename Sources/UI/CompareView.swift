import SwiftUI

/// "Quale dei due?": two outfits side by side, to send to a friend. As a picture, or (with the
/// ShadowWear server) as a link the friend opens to vote, without the app.
struct CompareView: View {
    @Environment(Closet.self) private var closet
    @Environment(SyncService.self) private var sync
    @State private var first: Outfit.ID?
    @State private var second: Outfit.ID?
    @State private var question = ""
    /// The side an outfit is being picked for.
    @State private var picking: Slot?
    @State private var card: Image?
    @State private var polls: [Poll] = []
    @State private var making = false
    @State private var error: String?
    @State private var removing: Poll?

    enum Slot: String, Identifiable {
        case first, second
        var id: String { rawValue }
    }

    private var a: Outfit? { first.flatMap(closet.outfit) }
    private var b: Outfit? { second.flatMap(closet.outfit) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Indeciso tra due outfit? Mettili uno accanto all'altro e chiedi a chi vuoi: mandi un'immagine, oppure un link dove si vota con un tocco.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                if closet.outfits.count < 2 {
                    Empty(symbol: "rectangle.split.2x1", title: "Servono due outfit",
                          text: "Salva almeno due outfit: poi qui li metti a confronto.")
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        side(.first, a, "A")
                        side(.second, b, "B")
                    }
                    Field(title: "La domanda (se vuoi)", text: $question, prompt: "Per la cena di sabato?")
                    if let a, let b {
                        actions(a, b)
                    }
                }
                ErrorBanner(error: $error)
                if !polls.isEmpty {
                    Panel("I tuoi link") {
                        ForEach(polls) { poll in
                            PollRow(poll: poll, link: sync.voteLink(poll)) { removing = poll }
                            if poll.id != polls.last?.id { Divider().overlay(Theme.line) }
                        }
                        Text("Un link vale una settimana. Tira giù per aggiornare i voti.").prose()
                            .font(.caption).foregroundStyle(Theme.sub)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Quale dei due?")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .sheet(item: $picking) { slot in
            OutfitChooser(exclude: slot == .first ? second : first) { id in
                if slot == .first { first = id } else { second = id }
            }
        }
        .task {
            if Demo.screen == "compare" {
                first = closet.outfits.first?.id
                second = closet.outfits.dropFirst().first?.id
                question = String(localized: "Per la cena di sabato?")
                polls = Demo.polls(closet)
                return
            }
            await load()
        }
        .task(id: "\(first?.uuidString ?? "")|\(second?.uuidString ?? "")|\(question)") {
            guard let a, let b else {
                card = nil
                return
            }
            // While the question is being typed the picture waits a moment.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            card = CompareCard.render(question: question, a: a, b: b, closet: closet)
        }
        .confirmationDialog("Chiudere questo link?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { poll in
            Button("Chiudi il link", role: .destructive) { Task { await remove(poll) } }
        } message: { _ in
            Text("Chi lo apre non potrà più votare, e i voti vengono cancellati.")
        }
    }

    /// One of the two: the outfit chosen, or the place to choose it.
    private func side(_ slot: Slot, _ outfit: Outfit?, _ letter: String) -> some View {
        Button { picking = slot } label: {
            VStack(spacing: 8) {
                ZStack(alignment: .topLeading) {
                    if let outfit {
                        OutfitCollage(items: closet.pieces(of: outfit), spacing: 6)
                    } else {
                        Theme.deep.overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(Theme.accent)
                                Text("Scegli").font(.caption).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                    LetterMark(letter: letter).padding(8)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .clipShape(Theme.round)
                .overlay(Theme.round.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: outfit == nil ? [5, 5] : [])))
                Text(outfit?.displayName ?? String(localized: "Outfit \(letter)"))
                    .font(.caption.weight(.semibold)).foregroundStyle(outfit == nil ? Theme.sub : Theme.text).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(outfit.map { String(localized: "Outfit \(letter): \($0.displayName). Cambia") } ?? String(localized: "Scegli l'outfit \(letter)")))
    }

    @ViewBuilder private func actions(_ a: Outfit, _ b: Outfit) -> some View {
        if sync.isOn {
            Button { Task { await make(a, b) } } label: {
                HStack {
                    if making { ProgressView().tint(Theme.onAccent) }
                    Label("Crea il link per votare", systemImage: "link")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(making)
            Text("Chi apre il link vede i due outfit e vota, senza app e senza account. Vede solo questi capi, non il resto dell'armadio.").prose()
                .font(.caption).foregroundStyle(Theme.sub)
        }
        if let card {
            if sync.isOn {
                ShareLink(item: card, preview: SharePreview("Quale dei due?", image: card)) {
                    Label("Manda come immagine", systemImage: "photo")
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                ShareLink(item: card, preview: SharePreview("Quale dei due?", image: card)) {
                    Label("Manda come immagine", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())
                Text("Con il server ShadowWear collegato puoi mandare anche un link dove si vota con un tocco.").prose()
                    .font(.caption).foregroundStyle(Theme.sub)
            }
        }
    }

    private func load() async {
        guard sync.isOn, !Demo.isOn else { return }
        // The links are an extra: when the server does not answer the screen still does its job.
        if let fetched = try? await sync.polls() { polls = fetched }
    }

    private func make(_ a: Outfit, _ b: Outfit) async {
        making = true
        defer { making = false }
        do {
            let poll = try await sync.makePoll(question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                                               a: Poll.Side(name: a.displayName, items: a.items),
                                               b: Poll.Side(name: b.displayName, items: b.items))
            polls.insert(poll, at: 0)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove(_ poll: Poll) async {
        do {
            try await sync.deletePoll(poll.id)
            polls.removeAll { $0.id == poll.id }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The letter of a side, on its picture.
struct LetterMark: View {
    let letter: String

    var body: some View {
        Text(letter)
            .font(.system(size: 15, weight: .bold, design: .monospaced))
            .foregroundStyle(Theme.onAccent)
            .frame(width: 30, height: 30)
            .background(Theme.accent, in: Circle())
            .accessibilityHidden(true)
    }
}

/// A link already made: the two outfits small, the votes, and the buttons to send it again or close it.
private struct PollRow: View {
    @Environment(Closet.self) private var closet
    let poll: Poll
    let link: URL?
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !poll.question.isEmpty {
                Text(poll.question).prose().font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            }
            HStack(alignment: .top, spacing: 10) {
                votes("A", poll.a, poll.votes.a, leading: poll.leading == "a")
                votes("B", poll.b, poll.votes.b, leading: poll.leading == "b")
            }
            HStack(spacing: 8) {
                if let link {
                    ShareLink(item: link, message: Text(poll.question.isEmpty ? String(localized: "Quale dei due?") : poll.question)) {
                        Label("Manda il link", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Button(action: remove) { Label("Chiudi", systemImage: "xmark") }
                    .buttonStyle(SecondaryButtonStyle(color: Theme.bad))
                Spacer(minLength: 0)
            }
            Text(summary).font(.caption).foregroundStyle(Theme.sub)
        }
    }

    private var summary: String {
        let until = poll.expires.formatted(date: .abbreviated, time: .omitted)
        switch poll.total {
        case 0: return String(localized: "Ancora nessun voto. Vale fino al \(until).")
        case 1: return String(localized: "1 voto. Vale fino al \(until).")
        default: return String(localized: "\(poll.total) voti. Vale fino al \(until).")
        }
    }

    private func votes(_ letter: String, _ side: Poll.Side, _ count: Int, leading: Bool) -> some View {
        let share = poll.total > 0 ? Double(count) / Double(poll.total) : 0
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                OutfitCollage(items: side.items.compactMap(closet.item), spacing: 4)
                LetterMark(letter: letter).scaleEffect(0.8).padding(4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 130)
            .clipShape(Theme.roundSmall)
            .overlay(Theme.roundSmall.strokeBorder(leading ? Theme.accent : Theme.line, lineWidth: leading ? 2 : 1))
            HStack(spacing: 6) {
                Text("\(count)").font(.display(.title3)).monospacedDigit().foregroundStyle(Theme.text)
                if leading { Image(systemName: "crown.fill").font(.caption).foregroundStyle(Theme.accent) }
                Spacer(minLength: 0)
                Text(verbatim: "\(Int((share * 100).rounded()))%").font(.caption).monospacedDigit().foregroundStyle(Theme.sub)
            }
            Bar(value: share, color: leading ? Theme.accent : Theme.sub)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(letter), \(side.name): \(count)"))
    }
}

/// Picks one of the saved outfits.
struct OutfitChooser: View {
    @Environment(Closet.self) private var closet
    @Environment(\.dismiss) private var dismiss
    var exclude: Outfit.ID?
    let pick: (Outfit.ID) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 16) {
                    ForEach(closet.outfits.filter { $0.id != exclude }) { outfit in
                        Button {
                            pick(outfit.id)
                            dismiss()
                        } label: { OutfitCard(outfit: outfit) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .screen()
            .navigationTitle("Scegli un outfit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
        }
    }
}

/// The picture to send: the question, the two outfits with their letters, and the name of the app.
struct CompareCard: View {
    @Environment(Closet.self) private var closet
    let question: String
    let a: Outfit
    let b: Outfit

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question.isEmpty ? String(localized: "Quale dei due?") : question)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 10) {
                half(a, "A")
                half(b, "B")
            }
            HStack {
                Text(question.isEmpty ? "" : String(localized: "Quale dei due?"))
                Spacer()
                Text(verbatim: "ShadowWear")
            }
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.sub)
        }
        .padding(18)
        .frame(width: 360)
        .background(Theme.bg)
    }

    private func half(_ outfit: Outfit, _ letter: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                OutfitCollage(items: closet.pieces(of: outfit), spacing: 5, thumbnail: false)
                LetterMark(letter: letter).padding(7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 250)
            .clipShape(Theme.round)
            .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
            Text(outfit.displayName)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
    }

    /// The picture, three times the size of the view.
    @MainActor static func render(question: String, a: Outfit, b: Outfit, closet: Closet) -> Image? {
        let renderer = ImageRenderer(content: CompareCard(question: question.trimmingCharacters(in: .whitespacesAndNewlines), a: a, b: b).environment(closet))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
