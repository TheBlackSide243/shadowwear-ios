import SwiftUI

/// The day: the weather, what you are wearing, and an idea of what to wear.
struct TodayView: View {
    @Environment(Closet.self) private var closet
    @Environment(WeatherService.self) private var weather
    @Environment(AIService.self) private var ai
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let goToCloset: () -> Void

    @State private var shuffle = 0
    @State private var index = 0
    /// The idea on screen came from the next one (it slides in from the right) or from the one before.
    @State private var forward = true
    @State private var choosingPlace = false
    @State private var saving: OutfitDraft?
    @State private var path: [AppRoute] = []
    /// Where the person is going, as they are writing it for the stylist.
    @State private var plan = ""

    private var today: String { Day.key(Date()) }

    private var outfitLastWorn: [Outfit.ID: String] {
        var last: [Outfit.ID: String] = [:]
        for entry in closet.wears {
            if let id = entry.outfit, (last[id] ?? "") < entry.day { last[id] = entry.day }
        }
        return last
    }

    private var ideas: [Suggestion] {
        // Pieces put away for the season stay out; pieces to wash and the liked ones weigh in.
        Stylist.suggestions(items: closet.items.filter { !$0.stored }, outfits: closet.outfits, lastWorn: closet.lastWorn,
                            outfitLastWorn: outfitLastWorn, conditions: weather.today,
                            seed: SeededRandom.seed(for: today, shuffle: shuffle),
                            taste: Taste(dirty: Set(closet.laundry.map(\.id)), affinity: Care.affinity(closet.wears)))
    }

    var body: some View {
        @Bindable var closet = closet
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ErrorBanner(error: $closet.error)
                    if width == .regular {
                        // A wide screen (iPad): the day on the left, the idea beside it.
                        HStack(alignment: .top, spacing: 18) {
                            VStack(alignment: .leading, spacing: 18) {
                                day
                                WeatherCard(choosePlace: { choosingPlace = true })
                                wornToday
                                occasion
                                laundryHint
                            }
                            .frame(maxWidth: 420)
                            idea
                        }
                    } else {
                        day
                        WeatherCard(choosePlace: { choosingPlace = true })
                        wornToday
                        idea
                        occasion
                        laundryHint
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await weather.refresh(force: true) }
            .sensoryFeedback(.success, trigger: closet.wears.count)
            .sensoryFeedback(.selection, trigger: index)
            .screen()
            .navigationTitle("Oggi")
            .navigationBarTitleDisplayMode(.inline)
            .sideMenuButton()
            .toolbar {
                // The stylist one tap away, when there is an AI that writes.
                if ai.canTalk {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { path.append(.stylist("")) } label: {
                            Label("Chiedi allo stylist", systemImage: "bubble.left.and.text.bubble.right")
                        }
                    }
                }
            }
            .appDestinations()
        }
        .sheet(isPresented: $choosingPlace) { PlacePicker() }
        .sheet(item: $saving) { draft in
            OutfitEditor(draft: draft) { saved in
                saving = nil
                if let saved { path = [.outfit(saved)] }
            }
        }
        .task { await weather.refresh() }
    }

    /// The day, in the app's own voice: the weekday small, the date big.
    private var day: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date().formatted(.dateTime.weekday(.wide)).capitalized)
                .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(1.5).foregroundStyle(Theme.accent)
            Text(Date().formatted(.dateTime.day().month(.wide)))
                .font(.display(.largeTitle)).hero().foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Stasera ho una cena elegante": a line for the stylist, who answers with the outfit. Only
    /// with an AI that writes and something in the closet: without, there is nothing to ask.
    @ViewBuilder private var occasion: some View {
        if ai.canTalk, !closet.items.isEmpty {
            let question = plan.trimmingCharacters(in: .whitespacesAndNewlines)
            Panel("Hai un impegno?") {
                Text("Scrivi dove vai o cosa devi fare: lo stylist ti prepara l'outfit con i tuoi capi.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("Stasera ho una cena elegante…", text: $plan, axis: .vertical)
                        .lineLimit(1...3)
                        .submitLabel(.send)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Theme.deep, in: Theme.round)
                        .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
                    Button {
                        path.append(.stylist(question))
                        plan = ""
                    } label: {
                        Image(systemName: "arrow.up").font(.headline)
                            .frame(width: 38, height: 38)
                            .background(Theme.accent, in: Circle())
                            .foregroundStyle(Theme.onAccent)
                    }
                    .disabled(question.isEmpty)
                    .opacity(question.isEmpty ? 0.5 : 1)
                    .accessibilityLabel(Text("Chiedi allo stylist"))
                }
            }
        }
    }

    /// To the next idea or back to the one before; after the last one, a new round of ideas.
    private func step(_ by: Int, of count: Int) {
        guard by > 0 || index > 0 else { return }
        forward = by > 0
        withAnimation(.snappy(duration: 0.3)) {
            if by < 0 {
                index -= 1
            } else if index + 1 >= count {
                shuffle += 1
                index = 0
            } else {
                index += 1
            }
        }
    }

    @ViewBuilder private var wornToday: some View {
        let entries = closet.wears(on: today)
        if !entries.isEmpty {
            Panel("Oggi indossi") {
                ForEach(entries) { entry in
                    let pieces = entry.items.compactMap(closet.item)
                    HStack(spacing: 12) {
                        OutfitCollage(items: pieces, spacing: 3)
                            .frame(width: 70, height: 86)
                            .clipShape(Theme.roundSmall)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.outfit.flatMap(closet.outfit)?.displayName ?? String(localized: "Capi scelti"))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                            Text(pieces.map(\.displayName).joined(separator: ", "))
                                .font(.caption).foregroundStyle(Theme.sub).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        RatingButtons(entry: entry)
                        Button { withAnimation(.snappy(duration: 0.3)) { closet.removeWear(entry.id) } } label: { Image(systemName: "xmark.circle.fill") }
                            .foregroundStyle(Theme.sub)
                            .accessibilityLabel(Text("Togli dal diario"))
                    }
                }
            }
        }
    }

    @ViewBuilder private var idea: some View {
        let list = ideas
        if closet.items.isEmpty {
            Panel("Idea per oggi") {
                Text("Il tuo armadio è vuoto: aggiungi i capi e qui trovi ogni giorno un'idea di cosa mettere, col meteo.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                Button(action: goToCloset) { Label("Vai all'armadio", systemImage: "hanger") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        } else if list.isEmpty {
            Panel("Idea per oggi") {
                Text("Per avere un'idea al giorno servono almeno una maglia e dei pantaloni, oppure un vestito.").prose()
                    .font(.subheadline).foregroundStyle(Theme.sub)
                Button(action: goToCloset) { Label("Aggiungi capi", systemImage: "plus") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } else {
            let suggestion = list[index % list.count]
            let pieces = suggestion.items.compactMap(closet.item)
            let outfit = suggestion.outfit.flatMap(closet.outfit)
            Panel("Idea per oggi", trailing: AnyView(Text("\(index % list.count + 1) di \(list.count)").font(.caption).foregroundStyle(Theme.sub))) {
                // Short enough for the button under it to stay on screen; a swipe on it goes to the
                // next idea or back, and the idea slides in from that side.
                OutfitCollage(items: pieces, spacing: 8, thumbnail: false)
                    .frame(height: width == .regular ? 420 : 210)
                    .id(suggestion.items)
                    .transition(reduceMotion ? .opacity : .push(from: forward ? .trailing : .leading))
                    .frame(maxWidth: .infinity)
                    .clipShape(Theme.round)
                    .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                        let across = drag.translation.width
                        guard abs(across) > 50, abs(across) > abs(drag.translation.height) * 1.5 else { return }
                        step(across < 0 ? 1 : -1, of: list.count)
                    })
                    .accessibilityAction(named: Text("Un'altra idea")) { step(1, of: list.count) }
                if list.count > 1, list.count <= 12 {
                    HStack(spacing: 5) {
                        ForEach(0..<list.count, id: \.self) { i in
                            Capsule().fill(i == index % list.count ? Theme.accent : Theme.line)
                                .frame(width: i == index % list.count ? 16 : 6, height: 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    if let outfit {
                        NavigationLink(value: AppRoute.outfit(outfit.id)) {
                            HStack(spacing: 6) {
                                Text(outfit.displayName).font(.title3.bold()).foregroundStyle(Theme.text)
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.sub)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Nuova combinazione").font(.title3.bold()).foregroundStyle(Theme.text)
                    }
                    Text(pieces.map(\.displayName).joined(separator: ", ")).prose()
                        .font(.subheadline).foregroundStyle(Theme.sub)
                    if let tip = WeatherTip.text(weather.today) {
                        // Advice, not something to press: never in the color of the buttons.
                        Label(tip, systemImage: "thermometer.medium").font(.footnote).foregroundStyle(Theme.sub).prose()
                            .padding(.top, 2)
                    }
                }
                Button {
                    withAnimation(.snappy(duration: 0.3)) { closet.wear(suggestion.items, outfit: suggestion.outfit) }
                } label: { Label("Lo metto oggi", systemImage: "checkmark.circle") }
                    .buttonStyle(PrimaryButtonStyle())
                HStack(spacing: 10) {
                    Button {
                        step(1, of: list.count)
                    } label: { Label("Un'altra idea", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                    if outfit == nil {
                        Button {
                            saving = OutfitDraft(outfit: Outfit(name: "", items: suggestion.items))
                        } label: { Label("Salva", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }
}

extension TodayView {
    /// A line when pieces wait for a wash.
    @ViewBuilder var laundryHint: some View {
        let n = closet.laundry.count
        if n > 0 {
            Label(n == 1 ? String(localized: "1 capo è da lavare: lo trovi in Strumenti → Da lavare.")
                         : String(localized: "\(n) capi sono da lavare: li trovi in Strumenti → Da lavare."), systemImage: "washer")
                .font(.footnote).foregroundStyle(Theme.sub)
        }
    }
}

/// Thumbs up or down on a day of the diary: the ideas of the day learn from them.
struct RatingButtons: View {
    @Environment(Closet.self) private var closet
    let entry: Wear

    var body: some View {
        HStack(spacing: 6) {
            thumb(1, "hand.thumbsup", "Mi è piaciuto")
            thumb(-1, "hand.thumbsdown", "Non mi è piaciuto")
        }
    }

    private func thumb(_ value: Int, _ symbol: String, _ label: String) -> some View {
        let on = entry.rating == value
        return Button {
            closet.rate(entry.id, on ? nil : value)
        } label: {
            Image(systemName: on ? symbol + ".fill" : symbol)
                .font(.subheadline)
                .foregroundStyle(on ? (value > 0 ? Theme.good : Theme.bad) : Theme.sub)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A line of advice from the weather.
enum WeatherTip {
    static func text(_ conditions: Conditions?) -> String? {
        guard let conditions else { return nil }
        var parts: [String] = []
        switch conditions.band {
        case .cold: parts.append(String(localized: "Fa freddo: serve il cappotto."))
        case .cool: parts.append(String(localized: "È fresco: porta una giacca."))
        case .mild: parts.append(String(localized: "Temperatura mite."))
        case .hot: parts.append(String(localized: "Fa caldo: vestiti leggeri."))
        }
        if conditions.rainy { parts.append(String(localized: "Può piovere: prendi l'ombrello.")) }
        return parts.joined(separator: " ")
    }
}

/// Today's weather, or how to get it.
struct WeatherCard: View {
    @Environment(WeatherService.self) private var weather
    let choosePlace: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let forecast = weather.forecast, forecast.day == Day.key(Date()) {
                // The temperature big on the left, the sky on the right; under them the day's three
                // numbers and the town, which is also the button to change it.
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Int((forecast.now ?? forecast.high).rounded()))°")
                            .font(.display(.largeTitle)).foregroundStyle(Theme.text)
                        Text(forecast.summary).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: forecast.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 46))
                        .symbolEffect(.pulse, isActive: weather.loading)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 6) {
                    HStack(spacing: 12) {
                        measure("arrow.up", "\(Int(forecast.high.rounded()))°")
                        measure("arrow.down", "\(Int(forecast.low.rounded()))°")
                        measure("umbrella", "\(forecast.rain)%")
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Max \(Int(forecast.high.rounded()))° · min \(Int(forecast.low.rounded()))° · pioggia \(forecast.rain)%"))
                    Spacer(minLength: 6)
                    if weather.loading { ProgressView().controlSize(.small).tint(Theme.accent) }
                    Button(action: choosePlace) {
                        HStack(spacing: 5) {
                            Image(systemName: "location.fill").font(.caption2)
                            Text(forecast.place).lineLimit(1)
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Theme.input, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
                    .accessibilityLabel(Text(forecast.place))
                    .accessibilityHint(Text("Cambia città"))
                }
            } else if weather.place != nil {
                HStack(spacing: 10) {
                    if weather.loading {
                        ProgressView().tint(Theme.accent)
                        Text("Carico il meteo…").font(.subheadline).foregroundStyle(Theme.sub)
                    } else {
                        Image(systemName: "cloud.sun").foregroundStyle(Theme.sub)
                        Text("Meteo non ancora caricato.").font(.subheadline).foregroundStyle(Theme.sub)
                        Spacer()
                        Button("Riprova") { Task { await weather.refresh(force: true) } }.font(.caption.weight(.semibold))
                    }
                }
                Button("Cambia città", action: choosePlace).font(.caption.weight(.semibold))
            } else {
                Label("Aggiungi il meteo", systemImage: "cloud.sun").font(.headline).foregroundStyle(Theme.text)
                Text("Con il meteo del giorno, ShadowWear propone capi caldi o leggeri e ti avvisa se piove. Chiede a Open-Meteo solo la città, senza account.").prose()
                    .font(.caption).foregroundStyle(Theme.sub)
                Button(action: choosePlace) { Label("Scegli la città", systemImage: "magnifyingglass") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if let error = weather.error {
                Text(error).prose().font(.caption).foregroundStyle(Theme.warn)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) { glow }
        .background(Theme.panel)
        .clipShape(Theme.round)
        .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
    }

    /// One of the day's numbers, with its symbol.
    private func measure(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2.bold()).foregroundStyle(Theme.sub)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.text)
        }
    }

    /// A light in the corner in the color of the day: blue when cold, orange when hot.
    @ViewBuilder private var glow: some View {
        if let band = weather.today?.band {
            Circle().fill(Self.color(of: band).opacity(0.28)).frame(width: 220, height: 220).blur(radius: 60).offset(x: 70, y: -90)
                .accessibilityHidden(true)
        }
    }

    private static func color(of band: Conditions.Band) -> Color {
        switch band {
        case .cold: return Color(red: 0.36, green: 0.62, blue: 1)
        case .cool: return Color(red: 0.36, green: 0.82, blue: 0.86)
        case .mild: return Theme.accent
        case .hot: return Color(red: 1, green: 0.58, blue: 0.2)
        }
    }
}

/// Picks the town for the weather: by name, or the phone's position.
struct PlacePicker: View {
    @Environment(WeatherService.self) private var weather
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var searching = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        Task {
                            await weather.useCurrentLocation()
                            if weather.error == nil { dismiss() }
                        }
                    } label: { Label("Usa la mia posizione", systemImage: "location.fill") }
                    if weather.place != nil {
                        Button(role: .destructive) {
                            Task {
                                await weather.setPlace(nil)
                                dismiss()
                            }
                        } label: { Label("Togli il meteo", systemImage: "cloud.slash") }
                    }
                }
                .listRowBackground(Theme.panel)
                if searching {
                    ProgressView().tint(Theme.accent).listRowBackground(Theme.bg)
                } else if failed {
                    Text("Ricerca non riuscita: controlla la connessione.").foregroundStyle(Theme.warn).listRowBackground(Theme.bg)
                }
                if !results.isEmpty {
                    Section {
                        ForEach(results, id: \.self) { place in
                            Button {
                                Task {
                                    await weather.setPlace(place)
                                    dismiss()
                                }
                            } label: { Text(place.name).foregroundStyle(Theme.text) }
                        }
                    }
                    .listRowBackground(Theme.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Cerca una città"))
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                searching = query.trimmingCharacters(in: .whitespaces).count >= 2
                defer { searching = false }
                do {
                    results = try await WeatherService.search(query)
                    failed = false
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
            .navigationTitle("Città del meteo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            }
        }
    }
}
