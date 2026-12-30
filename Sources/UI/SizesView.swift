import SwiftUI

/// "Le mie taglie": the size worn of each kind of piece, and brand by brand, read from the
/// closet and from what the person writes by hand. Handy in a shop or when buying online.
struct SizesView: View {
    @Environment(Closet.self) private var closet
    @State private var query = ""
    @State private var editing: SizeNote?

    var body: some View {
        let notes = closet.profile.sizes
        let usual = Sizes.usual(items: closet.items, notes: notes)
        let all = Sizes.brands(items: closet.items, notes: notes)
        let brands = Sizes.search(all, query)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Le taglie dei tuoi capi, marca per marca: quando compri sai subito quale prendere. Si leggono dalla marca e dalla taglia scritte nella scheda di ogni capo, e puoi aggiungerne a mano.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                if usual.isEmpty && all.isEmpty {
                    Empty(symbol: "ruler", title: "Nessuna taglia ancora",
                          text: "Scrivi marca e taglia nella scheda dei tuoi capi (l'IA le legge dall'etichetta, se la fotografi), oppure aggiungine una qui sotto.")
                }
                if !usual.isEmpty {
                    Panel("Di solito porti") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                            ForEach(usual) { entry in usualTile(entry) }
                        }
                    }
                }
                if !all.isEmpty {
                    Panel("Marca per marca") {
                        if brands.isEmpty {
                            Text("Nessuna marca con questo nome.").font(.subheadline).foregroundStyle(Theme.sub)
                        }
                        ForEach(brands) { brand in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(brand.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                                FlowLayout(spacing: 8) {
                                    ForEach(brand.entries) { entry in sizeTag(entry) }
                                }
                            }
                            if brand.id != brands.last?.id { Divider().overlay(Theme.line) }
                        }
                        if all.contains(where: { $0.entries.contains(where: \.differs) }) {
                            Label("Diversa da quella che porti di solito", systemImage: "exclamationmark.circle")
                                .font(.caption).foregroundStyle(Theme.warn)
                        }
                    }
                }
                Button { editing = SizeNote() } label: { Label("Aggiungi una taglia", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Le mie taglie")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: Text("Cerca una marca"))
        .sheet(item: $editing) { note in
            SizeNoteEditor(note: note, isNew: !notes.contains { $0.id == note.id })
        }
    }

    /// The usual size of a kind of piece, big.
    private func usualTile(_ entry: Sizes.Entry) -> some View {
        Button {
            if let id = entry.note, let note = closet.profile.sizes.first(where: { $0.id == id }) {
                editing = note
            } else {
                editing = SizeNote(category: entry.category, size: entry.size)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: entry.category.symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .iconBox()
                    .accessibilityHidden(true)
                Text(entry.size).font(.display(.title2)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.5)
                Text(entry.category.label).font(.caption).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.7)
                Text(entry.note != nil ? String(localized: "scritta da te") : pieces(entry.count))
                    .font(.caption2).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.input, in: Theme.round)
            .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Cambia la taglia di sempre"))
    }

    /// A size of a brand: the kind of piece, the size, how many pieces say so. The ones written
    /// by hand open to be changed.
    @ViewBuilder private func sizeTag(_ entry: Sizes.Entry) -> some View {
        let face = HStack(spacing: 6) {
            Image(systemName: entry.category.symbol).font(.caption).foregroundStyle(entry.differs ? Theme.warn : Theme.accent)
            Text(entry.size).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            if entry.count > 1 { Text("×\(entry.count)").font(.caption).foregroundStyle(Theme.sub) }
            if entry.note != nil { Image(systemName: "pencil").font(.caption2).foregroundStyle(Theme.sub) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.input, in: Capsule())
        .overlay(Capsule().strokeBorder(entry.differs ? Theme.warn.opacity(0.7) : Theme.line, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(entry.category.label): \(entry.size)"))
        if let id = entry.note, let note = closet.profile.sizes.first(where: { $0.id == id }) {
            Button { editing = note } label: { face }.buttonStyle(.plain)
        } else {
            face
        }
    }

    private func pieces(_ count: Int) -> String {
        count == 1 ? String(localized: "da 1 capo") : String(localized: "da \(count) capi")
    }
}

/// A size written by hand: for a brand, or (without a brand) the one worn as a rule.
struct SizeNoteEditor: View {
    @Environment(Closet.self) private var closet
    @Environment(\.dismiss) private var dismiss
    @State var note: SizeNote
    let isNew: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Field(title: "Marca", text: $note.brand, prompt: "Vuota: la tua taglia di sempre")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Che cosa").font(.caption.weight(.semibold)).foregroundStyle(Theme.sub)
                        FlowLayout(spacing: 8) {
                            ForEach(Sizes.kinds, id: \.self) { kind in
                                Chip(text: kind.label, systemImage: kind.symbol, selected: note.category == kind) {
                                    note.category = note.category == kind ? nil : kind
                                }
                            }
                        }
                    }
                    Field(title: "Taglia", text: $note.size, prompt: "M, 42, 32/34…", keyboard: .asciiCapable)
                    Text("Senza marca è la taglia che porti di solito per quel tipo di capo: le marche che vestono diverso vengono segnate.").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                    if !isNew {
                        Button {
                            closet.updateProfile { profile in profile.sizes.removeAll { $0.id == note.id } }
                            dismiss()
                        } label: { Label("Elimina", systemImage: "trash") }
                            .buttonStyle(SecondaryButtonStyle(color: Theme.bad))
                    }
                }
                .padding(16)
            }
            .screen()
            .navigationTitle(Text(LocalizedStringKey(isNew ? "Nuova taglia" : "Taglia")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { save() }
                        .disabled(Sizes.clean(note.size).isEmpty || (note.brand.trimmingCharacters(in: .whitespaces).isEmpty && note.category == nil))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        var saved = note
        saved.brand = note.brand.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.size = Sizes.clean(note.size)
        closet.updateProfile { profile in
            if let index = profile.sizes.firstIndex(where: { $0.id == saved.id }) {
                profile.sizes[index] = saved
            } else {
                profile.sizes.append(saved)
            }
        }
        dismiss()
    }
}
