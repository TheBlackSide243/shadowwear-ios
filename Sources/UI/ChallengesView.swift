import SwiftUI

/// "Sfide e trofei": the days in a row written in the diary, the challenges to take up, and what
/// was reached so far. Everything is worked out from the closet and the diary.
struct ChallengesView: View {
    @Environment(Closet.self) private var closet
    @State private var leaving: ChallengeRun?

    var body: some View {
        let today = Date()
        let streak = Streak.of(closet.wears, today: today)
        let runs = closet.profile.challenges
        let states = runs.compactMap { Challenges.state($0, items: closet.items, wears: closet.wears, today: today) }
        let trophies = Trophies.all(items: closet.items, outfits: closet.outfits, wears: closet.wears, runs: runs, today: today)
        let earned = trophies.filter(\.earned).count
        let past = states.filter { $0.status != .running }.reversed()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StreakPanel(streak: streak, days: Set(closet.wears.map(\.day)), today: today)
                Panel("Sfide") {
                    ForEach(Challenge.allCases) { challenge in
                        row(challenge, state: states.last { $0.challenge == challenge && $0.status == .running })
                        if challenge != Challenge.allCases.last { Divider().overlay(Theme.line) }
                    }
                }
                Panel(String(localized: "Trofei: \(earned) su \(trophies.count)")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                        ForEach(trophies) { trophy in TrophyCell(trophy: trophy) }
                    }
                }
                if !past.isEmpty {
                    Panel("Sfide finite") {
                        ForEach(Array(past.prefix(8))) { state in
                            HStack(spacing: 10) {
                                Image(systemName: state.status == .won ? "checkmark.circle.fill" : "xmark.circle")
                                    .foregroundStyle(state.status == .won ? Theme.good : Theme.sub)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(state.challenge.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                                    Text(ended(state)).font(.caption).foregroundStyle(Theme.sub)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .screen()
        .navigationTitle("Sfide e trofei")
        .navigationBarTitleDisplayMode(.inline)
        .task { closet.settleChallenges() }
        .confirmationDialog("Lasciare questa sfida?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                            titleVisibility: .visible, presenting: leaving) { run in
            Button("Lascia la sfida", role: .destructive) {
                closet.updateProfile { profile in profile.challenges.removeAll { $0.id == run.id } }
            }
        } message: { _ in
            Text("Quello che hai fatto finora non viene contato. Puoi ricominciarla quando vuoi.")
        }
    }

    /// One challenge: how it stands when it is on, or the button to take it up.
    @ViewBuilder private func row(_ challenge: Challenge, state: ChallengeState?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: challenge.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .iconBox()
                VStack(alignment: .leading, spacing: 3) {
                    Text(challenge.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text(challenge.text).prose().font(.caption).foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let state {
                Bar(value: state.goal > 0 ? Double(state.progress) / Double(state.goal) : 0)
                HStack(alignment: .firstTextBaseline) {
                    Text(progress(state)).font(.caption.weight(.semibold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    Button("Lascia") { leaving = state.run }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.sub)
                }
            } else {
                let goal = challenge == .rescue ? Challenges.rescueGoal(items: closet.items, wears: closet.wears) : nil
                if challenge == .rescue && goal == nil {
                    Text("Non hai abbastanza capi dimenticati per questa sfida: li stai già mettendo tutti.").prose()
                        .font(.caption).foregroundStyle(Theme.sub)
                } else {
                    Button { start(challenge, goal: goal) } label: { Text("Inizia") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private func start(_ challenge: Challenge, goal: Int?) {
        let run = ChallengeRun(kind: challenge.rawValue, started: Day.key(Date()), goal: goal)
        closet.updateProfile { $0.challenges.append(run) }
    }

    private func progress(_ state: ChallengeState) -> String {
        let left = state.daysLeft == 1 ? String(localized: "ultimo giorno") : String(localized: "\(state.daysLeft) giorni rimasti")
        switch state.challenge {
        case .noBuy: return String(localized: "Giorno \(state.progress) di \(state.goal)")
        case .rescue:
            return state.progress == 1 ? String(localized: "1 capo su \(state.goal), \(left)")
                : String(localized: "\(state.progress) capi su \(state.goal), \(left)")
        case .capsule:
            return state.progress == 1 ? String(localized: "1 giorno su \(state.goal) con \(state.pieces) capi, \(left)")
                : String(localized: "\(state.progress) giorni su \(state.goal) con \(state.pieces) capi, \(left)")
        case .noRepeat:
            return state.progress == 1 ? String(localized: "1 giorno su \(state.goal), \(left)")
                : String(localized: "\(state.progress) giorni su \(state.goal), \(left)")
        }
    }

    private func ended(_ state: ChallengeState) -> String {
        let day = state.ended.flatMap { Day.date($0) }?.formatted(date: .abbreviated, time: .omitted) ?? ""
        return state.status == .won ? String(localized: "Vinta il \(day)") : String(localized: "Non riuscita, finita il \(day)")
    }
}

/// The days in a row: the number, the record, and the last seven days one by one.
private struct StreakPanel: View {
    let streak: Streak
    let days: Set<String>
    let today: Date

    var body: some View {
        let week = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: streak.current > 0 ? "flame.fill" : "flame")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(streak.current > 0 ? Theme.accent : Theme.sub)
                    .frame(width: 60, height: 60)
                    .iconBox(big: true)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(streak.current)").font(.display(.largeTitle)).monospacedDigit().foregroundStyle(Theme.text)
                        .contentTransition(.numericText())
                    Text(LocalizedStringKey(streak.current == 1 ? "giorno di fila nel diario" : "giorni di fila nel diario"))
                        .font(.subheadline).foregroundStyle(Theme.sub)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(streak.best)").font(.display(.title3)).monospacedDigit().foregroundStyle(Theme.text)
                    Text("il tuo record").font(.caption).foregroundStyle(Theme.sub)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                ForEach(week, id: \.self) { date in
                    let done = days.contains(Day.key(date))
                    VStack(spacing: 6) {
                        Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(Theme.sub)
                        Image(systemName: done ? "checkmark" : "minus")
                            .font(.caption.bold())
                            .foregroundStyle(done ? Theme.onAccent : Theme.sub)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(done ? Theme.accent : Theme.input, in: Theme.roundSmall)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            if !streak.today {
                Text(LocalizedStringKey(streak.current > 0
                     ? "Segna nel diario cosa indossi oggi per non interromperla."
                     : "Segna nel diario cosa indossi oggi: la serie parte da qui.")).prose()
                    .font(.caption).foregroundStyle(Theme.sub)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// A trophy: bright when it is reached, with how far along it is when it is not.
private struct TrophyCell: View {
    let trophy: Trophy

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: trophy.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(trophy.earned ? Theme.onAccent : Theme.sub)
                .frame(width: 40, height: 40)
                .background(trophy.earned ? Theme.accent : Theme.deep, in: Theme.roundSmall)
                .overlay(Theme.roundSmall.strokeBorder(trophy.earned ? Color.clear : Theme.line, lineWidth: 1))
                .accessibilityHidden(true)
            Text(trophy.title).font(.subheadline.weight(.semibold)).foregroundStyle(trophy.earned ? Theme.text : Theme.sub)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(trophy.text).prose().font(.caption).foregroundStyle(Theme.sub)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if trophy.earned {
                Label("Raggiunto", systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.good)
            } else if trophy.goal > 1 {
                Bar(value: trophy.share)
                Text("\(trophy.value) / \(trophy.goal)").font(.caption2).monospacedDigit().foregroundStyle(Theme.sub)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(Theme.input, in: Theme.round)
        .overlay(Theme.round.strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
