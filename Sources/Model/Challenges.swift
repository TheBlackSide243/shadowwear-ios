import Foundation

/// The days in a row with something written in the diary.
struct Streak: Equatable {
    /// The run that is still open: it counts up to today, or up to yesterday when today has
    /// nothing yet (there is still time to write it).
    var current = 0
    var best = 0
    /// Something is written for today.
    var today = false

    static func of(_ wears: [Wear], today date: Date = Date(), calendar: Calendar = .current) -> Streak {
        let days = Set(wears.map(\.day))
        guard !days.isEmpty else { return Streak() }
        var streak = Streak()
        streak.today = days.contains(Day.key(date, calendar: calendar))
        var cursor = streak.today ? date : (calendar.date(byAdding: .day, value: -1, to: date) ?? date)
        while days.contains(Day.key(cursor, calendar: calendar)) {
            streak.current += 1
            guard let before = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = before
        }
        // The longest run ever: every day that starts one (nothing the day before) is walked forward.
        for day in days {
            guard let start = Day.date(day, calendar: calendar),
                  let before = calendar.date(byAdding: .day, value: -1, to: start),
                  !days.contains(Day.key(before, calendar: calendar)) else { continue }
            var length = 0
            var walk = start
            while days.contains(Day.key(walk, calendar: calendar)) {
                length += 1
                guard let next = calendar.date(byAdding: .day, value: 1, to: walk) else { break }
                walk = next
            }
            streak.best = max(streak.best, length)
        }
        streak.best = max(streak.best, streak.current)
        return streak
    }
}

/// The challenges of the app. The raw values are stored in the profile: never rename them.
enum Challenge: String, CaseIterable, Identifiable {
    /// Thirty days without a new piece in the closet.
    case noBuy
    /// Wear again ten pieces left aside for two months.
    case rescue
    /// Seven days written in the diary with ten pieces in all.
    case capsule
    /// Fourteen days written in the diary, never the same outfit twice.
    case noRepeat

    var id: String { rawValue }

    /// How long there is to do it, in days from the first one.
    var days: Int {
        switch self {
        case .noBuy: 30
        case .rescue: 30
        case .capsule: 10
        case .noRepeat: 21
        }
    }

    /// What is counted, when it does not depend on the closet (see `Challenges.rescueGoal`).
    var goal: Int {
        switch self {
        case .noBuy: 30
        case .rescue: 10
        case .capsule: 7
        case .noRepeat: 14
        }
    }

    var title: String {
        switch self {
        case .noBuy: String(localized: "Un mese senza comprare")
        case .rescue: String(localized: "Rimetti i capi dimenticati")
        case .capsule: String(localized: "Una settimana con 10 capi")
        case .noRepeat: String(localized: "Mai lo stesso outfit")
        }
    }

    var text: String {
        switch self {
        case .noBuy: String(localized: "Trenta giorni senza aggiungere capi nuovi all'armadio.")
        case .rescue: String(localized: "In trenta giorni rimetti i capi che non indossi da almeno due mesi.")
        case .capsule: String(localized: "Sette giorni nel diario usando in tutto dieci capi, scarpe e accessori a parte.")
        case .noRepeat: String(localized: "Quattordici giorni nel diario senza ripetere lo stesso abbinamento.")
        }
    }

    var symbol: String {
        switch self {
        case .noBuy: "bag.badge.minus"
        case .rescue: "arrow.uturn.backward.circle"
        case .capsule: "square.grid.3x3"
        case .noRepeat: "repeat.circle"
        }
    }
}

/// Where a challenge taken up stands today.
struct ChallengeState: Identifiable, Equatable {
    enum Status: Equatable { case running, won, lost }

    var run: ChallengeRun
    var challenge: Challenge
    var status: Status
    /// What was done so far, out of `goal`.
    var progress: Int
    var goal: Int
    /// Days left to do it, today included; 0 when it is over.
    var daysLeft: Int
    /// For the week with ten pieces: how many different ones were worn.
    var pieces = 0
    /// The day it was won or lost.
    var ended: String?

    var id: ChallengeRun.ID { run.id }
}

/// The challenges, worked out from the closet and the diary. Pure functions, so they can be tested.
enum Challenges {
    /// The clothes that count for "ten pieces" and for "the same outfit": not shoes, bags, accessories.
    static let clothes: Set<Category> = [.top, .bottom, .dress, .outerwear]

    /// The pieces left aside on a day: in the closet for at least two months, not put away, and not
    /// worn in the two months before.
    static func forgotten(items: [Item], wears: [Wear], on day: String, calendar: Calendar = .current) -> [Item] {
        guard let date = Day.date(day, calendar: calendar), let limit = calendar.date(byAdding: .day, value: -60, to: date) else { return [] }
        let limitKey = Day.key(limit, calendar: calendar)
        var last: [Item.ID: String] = [:]
        for entry in wears where entry.day < day {
            for id in entry.items where (last[id] ?? "") < entry.day { last[id] = entry.day }
        }
        return items.filter { item in
            !item.category.apart && !item.stored && Day.key(item.created, calendar: calendar) <= limitKey && (last[item.id] ?? "") < limitKey
        }
    }

    /// How many pieces a "wear the forgotten ones again" started today would ask for: ten, or all
    /// of them when they are fewer. Under three there is no challenge.
    static func rescueGoal(items: [Item], wears: [Wear], today: Date = Date(), calendar: Calendar = .current) -> Int? {
        let count = forgotten(items: items, wears: wears, on: Day.key(today, calendar: calendar), calendar: calendar).count
        return count >= 3 ? min(Challenge.rescue.goal, count) : nil
    }

    /// The challenge as it stands today. A run already closed keeps the result it was closed with.
    static func state(_ run: ChallengeRun, items: [Item], wears: [Wear], today: Date = Date(), calendar: Calendar = .current) -> ChallengeState? {
        guard let challenge = Challenge(rawValue: run.kind), let start = Day.date(run.started, calendar: calendar) else { return nil }
        let todayKey = Day.key(today, calendar: calendar)
        let passed = max(0, Day.distance(from: run.started, to: today, calendar: calendar) ?? 0)
        let last = Day.key(calendar.date(byAdding: .day, value: challenge.days - 1, to: start) ?? start, calendar: calendar)
        var state = ChallengeState(run: run, challenge: challenge, status: .running, progress: 0, goal: run.goal ?? challenge.goal,
                                   daysLeft: max(0, challenge.days - passed))
        // The diary of the challenge: from its first day to its last, one entry after the other.
        let window = wears.filter { $0.day >= run.started && $0.day <= last && $0.day <= todayKey }.sorted { $0.day < $1.day }
        let logged = Array(Set(window.map(\.day))).sorted()
        let kinds = Dictionary(items.map { ($0.id, $0.category) }, uniquingKeysWith: { a, _ in a })

        switch challenge {
        case .noBuy:
            state.progress = min(challenge.goal, passed)
            // A piece added after the first day (the ones of the first day were there before).
            let bought = items.map { Day.key($0.created, calendar: calendar) }.filter { $0 > run.started && $0 <= last }.min()
            if let bought {
                state.status = .lost
                state.ended = bought
                state.progress = max(0, Day.distance(from: run.started, to: Day.date(bought, calendar: calendar) ?? today, calendar: calendar) ?? 0)
            } else if passed >= challenge.goal {
                state.status = .won
                state.ended = Day.key(calendar.date(byAdding: .day, value: challenge.goal, to: start) ?? start, calendar: calendar)
            }
        case .rescue:
            let aside = Set(forgotten(items: items, wears: wears, on: run.started, calendar: calendar).map(\.id))
            var back = Set<Item.ID>()
            for entry in window {
                back.formUnion(entry.items.filter(aside.contains))
                if back.count >= state.goal, state.ended == nil { state.ended = entry.day }
            }
            state.progress = min(state.goal, back.count)
            if back.count >= state.goal {
                state.status = .won
            } else if todayKey > last {
                state.status = .lost
                state.ended = last
            }
        case .capsule:
            var worn = Set<Item.ID>()
            var days = Set<String>()
            for entry in window {
                worn.formUnion(entry.items.filter { clothes.contains(kinds[$0] ?? .other) })
                days.insert(entry.day)
                if worn.count > 10 {
                    state.status = .lost
                    state.ended = entry.day
                    break
                }
                if days.count >= challenge.goal, state.ended == nil {
                    state.status = .won
                    state.ended = entry.day
                    break
                }
            }
            state.pieces = worn.count
            state.progress = min(challenge.goal, days.count)
            if state.status == .running, todayKey > last {
                state.status = .lost
                state.ended = last
            }
        case .noRepeat:
            // The outfit of a day: the clothes of all its entries together.
            var seen: [Set<Item.ID>: String] = [:]
            var count = 0
            for day in logged {
                let outfit = Set(window.filter { $0.day == day }.flatMap(\.items).filter { clothes.contains(kinds[$0] ?? .other) })
                guard !outfit.isEmpty else { continue }
                if seen[outfit] != nil {
                    state.status = .lost
                    state.ended = day
                    break
                }
                seen[outfit] = day
                count += 1
                if count >= challenge.goal {
                    state.status = .won
                    state.ended = day
                    break
                }
            }
            state.progress = min(challenge.goal, count)
            if state.status == .running, todayKey > last {
                state.status = .lost
                state.ended = last
            }
        }
        // Closed before (on another device, or the closet changed since): the result it had stays.
        if let won = run.won {
            state.status = won ? .won : .lost
            state.ended = run.ended ?? state.ended
        }
        if state.status != .running { state.daysLeft = 0 }
        return state
    }

    /// The runs with what today says about them: the ones that are over get their result written.
    /// Returns nil when nothing changed.
    static func settled(_ runs: [ChallengeRun], items: [Item], wears: [Wear], today: Date = Date(), calendar: Calendar = .current) -> [ChallengeRun]? {
        var changed = false
        let out = runs.map { run -> ChallengeRun in
            guard run.won == nil, let now = Self.state(run, items: items, wears: wears, today: today, calendar: calendar),
                  now.status != .running else { return run }
            var closed = run
            closed.won = now.status == .won
            closed.ended = now.ended ?? Day.key(today, calendar: calendar)
            changed = true
            return closed
        }
        return changed ? out : nil
    }

    /// The run of a challenge that is still open, if there is one.
    static func open(_ challenge: Challenge, in runs: [ChallengeRun]) -> ChallengeRun? {
        runs.last { $0.kind == challenge.rawValue && $0.won == nil }
    }
}

/// Something reached with the closet: a number to get to, and how far along it is.
struct Trophy: Identifiable, Equatable {
    var id: String
    var symbol: String
    var title: String
    var text: String
    var value: Int
    var goal: Int

    var earned: Bool { value >= goal }
    var share: Double { goal > 0 ? min(1, Double(value) / Double(goal)) : 0 }
}

/// The trophies, all worked out from the closet, the diary and the challenges won: nothing is
/// stored, so they are the same on every device. Pure functions, so they can be tested.
enum Trophies {
    static func all(items: [Item], outfits: [Outfit], wears: [Wear], runs: [ChallengeRun], today: Date = Date(),
                    calendar: Calendar = .current) -> [Trophy] {
        let streak = Streak.of(wears, today: today, calendar: calendar)
        let days = Set(wears.map(\.day))
        var worn: [Item.ID: Set<String>] = [:]
        for entry in wears { for id in entry.items { worn[id, default: []].insert(entry.day) } }
        let most = worn.values.map(\.count).max() ?? 0
        // The pieces of every day that have been in the closet for a month: how many were worn in
        // the last three.
        let since = Day.key(calendar.date(byAdding: .day, value: -90, to: today) ?? today, calendar: calendar)
        let old = Day.key(calendar.date(byAdding: .day, value: -30, to: today) ?? today, calendar: calendar)
        let everyday = items.filter { !$0.category.apart && !$0.stored && Day.key($0.created, calendar: calendar) <= old }
        let used = everyday.filter { item in (worn[item.id] ?? []).contains { $0 >= since } }.count
        let inUse = everyday.count >= 10 ? Int((Double(used) / Double(everyday.count) * 100).rounded()) : 0
        // A piece that cost something and now costs a euro a wear or less.
        let paid = items.contains { item in
            guard let price = item.price, price > 0, let times = worn[item.id]?.count, times > 0 else { return false }
            return price / Double(times) <= 1
        }
        let rated = Set(wears.filter { $0.rating != nil }.map(\.day)).count
        let won = runs.filter { $0.won == true }

        var list: [Trophy] = [
            Trophy(id: "first", symbol: "flag", title: String(localized: "Si parte"),
                   text: String(localized: "Il primo giorno nel diario."), value: min(1, days.count), goal: 1),
            Trophy(id: "streak7", symbol: "flame", title: String(localized: "Una settimana di fila"),
                   text: String(localized: "Sette giorni di seguito nel diario."), value: min(7, streak.best), goal: 7),
            Trophy(id: "streak30", symbol: "flame.fill", title: String(localized: "Un mese di fila"),
                   text: String(localized: "Trenta giorni di seguito nel diario."), value: min(30, streak.best), goal: 30),
            Trophy(id: "streak100", symbol: "bolt.fill", title: String(localized: "Cento giorni"),
                   text: String(localized: "Cento giorni di seguito nel diario."), value: min(100, streak.best), goal: 100),
            Trophy(id: "pieces25", symbol: "hanger", title: String(localized: "Armadio in ordine"),
                   text: String(localized: "Venticinque capi nell'armadio."), value: min(25, items.count), goal: 25),
            Trophy(id: "pieces100", symbol: "cabinet", title: String(localized: "Tutto catalogato"),
                   text: String(localized: "Cento capi nell'armadio."), value: min(100, items.count), goal: 100),
            Trophy(id: "outfits10", symbol: "square.stack.3d.up", title: String(localized: "Dieci outfit"),
                   text: String(localized: "Dieci outfit salvati."), value: min(10, outfits.count), goal: 10),
            Trophy(id: "wears30", symbol: "30.circle", title: String(localized: "Trenta volte"),
                   text: String(localized: "Un capo messo trenta giorni."), value: min(30, most), goal: 30),
            Trophy(id: "inuse", symbol: "checkmark.seal", title: String(localized: "Niente che dorme"),
                   text: String(localized: "Otto capi su dieci messi negli ultimi tre mesi."), value: min(80, inUse), goal: 80),
            Trophy(id: "paid", symbol: "eurosign.circle", title: String(localized: "Ripagato"),
                   text: String(localized: "Un capo che costa un euro a uso, o meno."), value: paid ? 1 : 0, goal: 1),
            Trophy(id: "rated20", symbol: "hand.thumbsup", title: String(localized: "So cosa mi piace"),
                   text: String(localized: "Venti giorni con il pollice su o giù."), value: min(20, rated), goal: 20),
        ]
        for challenge in Challenge.allCases {
            let times = won.filter { $0.kind == challenge.rawValue }.count
            list.append(Trophy(id: "won-" + challenge.rawValue, symbol: challenge.symbol, title: challenge.title,
                               text: String(localized: "Sfida vinta."), value: min(1, times), goal: 1))
        }
        list.append(Trophy(id: "won5", symbol: "trophy", title: String(localized: "Cinque sfide"),
                           text: String(localized: "Cinque sfide vinte."), value: min(5, won.count), goal: 5))
        return list
    }
}
