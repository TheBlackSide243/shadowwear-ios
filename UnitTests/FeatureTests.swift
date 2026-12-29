import UIKit
import XCTest
@testable import ShadowWear

/// A fixed day, so that the tests do not depend on when they run.
private let today = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 12))!

private func at(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

private func before(_ days: Int) -> String {
    Day.key(Calendar.current.date(byAdding: .day, value: -days, to: today)!)
}

private func piece(_ n: Int, _ category: ShadowWear.Category, _ colors: [String] = [], created: Date = at(2026, 1, 10)) -> Item {
    var item = Item(name: "\(category.rawValue) \(n)", category: category, colors: colors)
    item.created = created
    return item
}

final class InspirationTests: XCTestCase {
    func testTheBoardsOnceEachAndThePicturesOfOne() {
        func look(_ board: String, _ day: Int) -> Inspiration {
            var look = Inspiration(photo: UUID(), board: board)
            look.created = at(2026, 6, day)
            return look
        }
        let looks = [look("Estate", 1), look(" estate ", 3), look("Ufficio", 2), look("", 4)]
        XCTAssertEqual(looks.boards, ["Estate", "Ufficio"])
        XCTAssertEqual(looks.on("estate").map(\.id), [looks[1].id, looks[0].id])
        XCTAssertEqual(looks.on("").map(\.id), [looks[3].id])
        XCTAssertEqual(looks.on(nil).count, 4)
        XCTAssertEqual(looks.on(nil).first?.id, looks[3].id)
    }

    func testALinkIsOnlyAWebAddress() {
        var look = Inspiration(photo: UUID())
        look.link = " https://example.org/look "
        XCTAssertEqual(look.url?.host, "example.org")
        look.link = "javascript:alert(1)"
        XCTAssertNil(look.url)
        look.link = ""
        XCTAssertNil(look.url)
    }

    func testOldFilesAndHalfWrittenRecordsStillDecode() throws {
        let json = #"{"id":"11111111-2222-4333-8444-555566667777","photo":"99999999-2222-4333-8444-555566667777"}"#
        let look = try Closet.decoder.decode(Inspiration.self, from: Data(json.utf8))
        XCTAssertEqual(look.board, "")
        XCTAssertEqual(look.fileName, "99999999-2222-4333-8444-555566667777.jpg")
        let profile = try Closet.decoder.decode(Profile.self, from: Data(#"{"sizes":[{"size":"M"}],"challenges":"nonsense"}"#.utf8))
        XCTAssertEqual(profile.id, Profile.recordID)
        XCTAssertEqual(profile.sizes.first?.size, "M")
        XCTAssertTrue(profile.challenges.isEmpty)
        XCTAssertNil(profile.colors)
        XCTAssertFalse(profile.touched)
    }
}

@MainActor
final class ProfileOnDiskTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func image(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
    }

    func testInspirationsAndTheProfileSurviveARestart() throws {
        let closet = Closet(root: root)
        XCTAssertFalse(closet.profile.touched)
        let look = try XCTUnwrap(closet.addInspiration(image(.red), board: " Estate ", note: "Bello"))
        XCTAssertEqual(look.board, "Estate")
        closet.updateProfile { profile in
            profile.sizes = [SizeNote(brand: "Linea", category: .top, size: "M")]
            profile.colors = ColorSeason.autumn.profile
            profile.challenges = [ChallengeRun(kind: Challenge.noBuy.rawValue, started: "2026-11-01")]
        }
        XCTAssertTrue(closet.profile.touched)

        let reopened = Closet(root: root)
        XCTAssertNil(reopened.error)
        XCTAssertEqual(reopened.inspirations.map(\.note), ["Bello"])
        XCTAssertNotNil(reopened.image(of: look))
        XCTAssertNotNil(reopened.image(of: look, thumbnail: true))
        XCTAssertEqual(reopened.profile.sizes.first?.brand, "Linea")
        XCTAssertEqual(reopened.profile.colors?.season, "autumn")
        XCTAssertEqual(reopened.profile.challenges.first?.kind, "noBuy")
        XCTAssertEqual(reopened.profile.updated.ms, closet.profile.updated.ms)
        XCTAssertEqual(reopened.taste.good, Set(ColorSeason.autumn.good))

        // Deleted with its file, and remembered for the other devices.
        let folder = root.appendingPathComponent("Foto")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
        reopened.deleteInspiration(look.id)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 0)
        XCTAssertTrue(reopened.pendingDeletes.contains { $0.kind == "inspirations" && $0.id == look.id })
    }

    func testAChangeThatChangesNothingDoesNotTouchTheProfile() {
        let closet = Closet(root: root)
        closet.updateProfile { $0.sizes = [] }
        XCTAssertFalse(closet.profile.touched)
    }

    func testAChallengeThatIsOverGetsItsResultWritten() {
        let closet = Closet(root: root)
        closet.updateProfile { $0.challenges = [ChallengeRun(kind: Challenge.noBuy.rawValue, started: "2026-01-01")] }
        closet.settleChallenges(today: at(2026, 3, 1))
        XCTAssertEqual(closet.profile.challenges.first?.won, true)
        XCTAssertEqual(closet.profile.challenges.first?.ended, "2026-01-31")
    }
}

final class SizesTests: XCTestCase {
    private func sized(_ n: Int, _ category: ShadowWear.Category, _ brand: String, _ size: String, created: Date = at(2026, 1, 10)) -> Item {
        var item = piece(n, category, created: created)
        item.brand = brand
        item.size = size
        return item
    }

    func testTheUsualSizeAndBrandByBrandWithTheExceptionsMarked() {
        let items = [
            sized(1, .top, "Linea", "M"), sized(2, .top, "linea", "m "), sized(3, .top, "Basic Co.", "L"),
            sized(4, .bottom, "Linea", "32"), sized(5, .top, "Senza taglia", ""), sized(6, .bag, "", "U"),
        ]
        let notes = [SizeNote(brand: "", category: .shoes, size: "43"), SizeNote(brand: "Vetta", category: .top, size: "l")]
        let usual = Sizes.usual(items: items, notes: notes)
        XCTAssertEqual(usual.map(\.category), [.top, .bottom, .shoes, .bag])
        XCTAssertEqual(usual.map(\.size), ["M", "32", "43", "U"])
        XCTAssertEqual(usual.map(\.count), [2, 1, 0, 1])
        XCTAssertEqual(usual[2].note, notes[0].id)

        let brands = Sizes.brands(items: items, notes: notes)
        XCTAssertEqual(brands.map(\.name), ["Basic Co.", "Linea", "Vetta"])
        XCTAssertEqual(brands[0].entries.map(\.size), ["L"])
        XCTAssertEqual(brands[0].entries.map(\.differs), [true])
        XCTAssertEqual(brands[1].entries.map(\.size), ["M", "32"])
        XCTAssertEqual(brands[1].entries.map(\.count), [2, 1])
        XCTAssertEqual(brands[1].entries.map(\.differs), [false, false])
        XCTAssertEqual(brands[2].entries.first?.note, notes[1].id)
        XCTAssertEqual(brands[2].entries.first?.size, "L")
        XCTAssertEqual(brands[2].entries.first?.differs, true)
        XCTAssertEqual(Sizes.search(brands, "LIN").map(\.name), ["Linea"])
        XCTAssertEqual(Sizes.search(brands, " ").count, 3)
    }

    func testATieGoesToTheNewestPiece() {
        let tie = [sized(1, .top, "", "M", created: at(2026, 1, 1)), sized(2, .top, "", "L", created: at(2026, 2, 1))]
        XCTAssertEqual(Sizes.usual(items: tie, notes: []).first?.size, "L")
    }
}

final class GapsTests: XCTestCase {
    func testThePieceThatGoesWithTheMostOfWhatIsThere() {
        let closet = [piece(1, .top, ["white"]), piece(2, .top, ["black"]), piece(3, .top, ["red"]),
                      piece(4, .bottom, ["blue"]), piece(5, .shoes, ["white"]), piece(6, .ski, ["orange"])]
        let found = Gaps.find(items: closet, season: .winter)
        XCTAssertEqual(found.map(\.id), ["outerwear-any-missing", "bottom-black-balance", "bottom-beige-balance", "top-any-season"])
        XCTAssertEqual(found[0].unlocks, 3)
        XCTAssertEqual(found[1].unlocks, 3)
        XCTAssertEqual(Set(found[1].with), Set(closet.prefix(3).map(\.id)))
        // In summer a jacket matters less.
        XCTAssertEqual(Gaps.find(items: closet, season: .summer).first?.id, "bottom-black-balance")
        // Too few pieces to say anything; the ski gear does not count.
        XCTAssertTrue(Gaps.find(items: Array(closet.prefix(3)), season: .winter).isEmpty)
        XCTAssertTrue(Gaps.find(items: Array(closet.prefix(3)) + [closet[5]], season: .winter).isEmpty)
        // A strong color goes with the neutral ones and with denim, not with another strong color.
        let bottoms = [piece(1, .bottom, ["blue"]), piece(2, .bottom, ["red"]), piece(3, .bottom, ["black"])]
        XCTAssertEqual(Gaps.partners(.top, "burgundy", among: bottoms).map(\.id), [bottoms[0].id, bottoms[2].id])
        XCTAssertEqual(Gaps.partners(.top, "white", among: bottoms).count, 3)
    }

    func testShoesSomethingDressedUpAndTwoForEachKindAtMost() {
        func casual(_ n: Int, _ category: ShadowWear.Category, _ color: String, winter: Bool = false) -> Item {
            var item = piece(n, category, [color])
            item.formality = .casual
            if winter { item.seasons = [.winter] }
            return item
        }
        let tops = ["white", "black", "grey", "navy"].enumerated().map { casual($0.offset + 1, .top, $0.element, winter: true) }
        let bottoms = ["blue", "black"].enumerated().map { casual($0.offset + 10, .bottom, $0.element) }
        let closet = tops + bottoms + [casual(20, .shoes, "white"), casual(21, .outerwear, "navy")]
        let found = Gaps.find(items: closet, season: .winter, limit: 20)
        let shoes = found.first { $0.category == .shoes }
        XCTAssertEqual(shoes?.reason, .shoes)
        XCTAssertEqual(shoes?.color, "black")
        XCTAssertEqual(shoes?.unlocks, 8)
        XCTAssertTrue(found.contains { $0.reason == .formal })
        XCTAssertFalse(found.contains { $0.reason == .missing || $0.reason == .season })
        for kind in [ShadowWear.Category.top, .bottom, .shoes] {
            XCTAssertLessThanOrEqual(found.filter { $0.category == kind }.count, 2)
        }
    }
}

final class ChallengeTests: XCTestCase {
    private func worn(_ day: String, _ items: [Item]) -> Wear { Wear(day: day, items: items.map(\.id)) }

    func testTheStreakTheLongestEverAndTodayStillToWrite() {
        let tee = piece(1, .top)
        func days(_ list: [Int]) -> [Wear] { list.map { worn(before($0), [tee]) } }
        XCTAssertEqual(Streak.of(days([0, 1, 2, 5, 6, 7, 8]), today: today), Streak(current: 3, best: 4, today: true))
        XCTAssertEqual(Streak.of(days([1, 2, 5]), today: today), Streak(current: 2, best: 2, today: false))
        XCTAssertEqual(Streak.of(days([3, 4]), today: today), Streak(current: 0, best: 2, today: false))
        XCTAssertEqual(Streak.of([], today: today), Streak())
    }

    func testAMonthWithoutBuying() throws {
        let closet = [piece(1, .top), piece(2, .bottom)]
        let run = ChallengeRun(kind: "noBuy", started: "2026-11-01")
        var state = try XCTUnwrap(Challenges.state(run, items: closet, wears: [], today: today))
        XCTAssertEqual(state.status, .running)
        XCTAssertEqual([state.progress, state.goal, state.daysLeft], [20, 30, 10])
        // A piece added on the first day was there before; one added later ends it.
        let sameDay = piece(3, .top, created: at(2026, 11, 1))
        XCTAssertEqual(Challenges.state(run, items: closet + [sameDay], wears: [], today: today)?.status, .running)
        let bought = piece(4, .top, created: at(2026, 11, 10))
        state = try XCTUnwrap(Challenges.state(run, items: closet + [bought], wears: [], today: today))
        XCTAssertEqual(state.status, .lost)
        XCTAssertEqual(state.ended, "2026-11-10")
        XCTAssertEqual([state.progress, state.daysLeft], [9, 0])
        state = try XCTUnwrap(Challenges.state(run, items: closet, wears: [], today: at(2026, 12, 1)))
        XCTAssertEqual(state.status, .won)
        XCTAssertEqual(state.ended, "2026-12-01")
        XCTAssertEqual(state.progress, 30)
        XCTAssertNil(Challenges.state(ChallengeRun(kind: "whatever", started: "2026-11-01"), items: closet, wears: [], today: today))
    }

    func testWearTheForgottenPiecesAgain() throws {
        let closet = (1...4).map { piece($0, .top) }
        let recent = Wear(day: "2026-10-20", items: [closet[0].id])
        XCTAssertEqual(Challenges.forgotten(items: closet, wears: [recent], on: "2026-11-01").map(\.id), closet.dropFirst().map(\.id))
        XCTAssertEqual(Challenges.rescueGoal(items: closet, wears: [recent], today: at(2026, 11, 1)), 3)
        XCTAssertNil(Challenges.rescueGoal(items: Array(closet.prefix(3)), wears: [recent], today: at(2026, 11, 1)))
        // New pieces and pieces put away are not forgotten.
        var stored = piece(8, .top)
        stored.stored = true
        XCTAssertTrue(Challenges.forgotten(items: [piece(7, .top, created: at(2026, 10, 15)), stored], wears: [], on: "2026-11-01").isEmpty)

        let run = ChallengeRun(kind: "rescue", started: "2026-11-01", goal: 3)
        let two = [recent, Wear(day: "2026-11-02", items: [closet[1].id]), Wear(day: "2026-11-05", items: [closet[2].id, closet[0].id])]
        var state = try XCTUnwrap(Challenges.state(run, items: closet, wears: two, today: today))
        XCTAssertEqual(state.status, .running)
        XCTAssertEqual([state.progress, state.goal], [2, 3])
        state = try XCTUnwrap(Challenges.state(run, items: closet, wears: two + [Wear(day: "2026-11-10", items: [closet[3].id])], today: today))
        XCTAssertEqual(state.status, .won)
        XCTAssertEqual(state.ended, "2026-11-10")
        state = try XCTUnwrap(Challenges.state(run, items: closet, wears: two, today: at(2026, 12, 5)))
        XCTAssertEqual(state.status, .lost)
        XCTAssertEqual(state.ended, "2026-11-30")
    }

    func testAWeekWithTenPieces() throws {
        let tops = (1...12).map { piece($0, .top) }
        let jeans = piece(50, .bottom)
        let shoes = (100..<112).map { piece($0, .shoes) }
        let run = ChallengeRun(kind: "capsule", started: "2026-11-10")
        func day(_ n: Int) -> String { String(format: "2026-11-%02d", 10 + n) }
        // Seven days, three tops and one pair of jeans; the shoes do not count.
        let week = (0..<7).map { Wear(day: day($0), items: [tops[$0 % 3].id, jeans.id, shoes[$0].id]) }
        let all = tops + [jeans] + shoes
        var state = try XCTUnwrap(Challenges.state(run, items: all, wears: week, today: today))
        XCTAssertEqual(state.status, .won)
        XCTAssertEqual(state.ended, "2026-11-16")
        XCTAssertEqual([state.progress, state.pieces], [7, 4])
        state = try XCTUnwrap(Challenges.state(run, items: all, wears: Array(week.prefix(4)), today: at(2026, 11, 14)))
        XCTAssertEqual(state.status, .running)
        XCTAssertEqual([state.progress, state.pieces, state.daysLeft], [4, 4, 6])
        // An eleventh piece ends it.
        let many = (0..<6).map { Wear(day: day($0), items: [tops[$0 * 2].id, tops[$0 * 2 + 1].id]) }
        state = try XCTUnwrap(Challenges.state(run, items: all, wears: many, today: today))
        XCTAssertEqual(state.status, .lost)
        XCTAssertEqual(state.ended, "2026-11-15")
        // Not enough days written in time.
        state = try XCTUnwrap(Challenges.state(run, items: all, wears: Array(week.prefix(4)), today: today))
        XCTAssertEqual(state.status, .lost)
        XCTAssertEqual(state.ended, "2026-11-19")
    }

    func testNeverTheSameOutfitAndTheResultThatStays() throws {
        let t1 = piece(1, .top), t2 = piece(2, .top), jeans = piece(3, .bottom), s1 = piece(4, .shoes), s2 = piece(5, .shoes)
        let closet = [t1, t2, jeans, s1, s2]
        let run = ChallengeRun(kind: "noRepeat", started: "2026-11-01")
        let diary = [
            Wear(day: "2026-11-01", items: [t1.id, jeans.id, s1.id]),
            Wear(day: "2026-11-02", items: [t2.id, jeans.id]),
            // Other shoes are not another outfit.
            Wear(day: "2026-11-03", items: [t1.id, jeans.id, s2.id]),
        ]
        var state = try XCTUnwrap(Challenges.state(run, items: closet, wears: Array(diary.prefix(2)), today: today))
        XCTAssertEqual(state.status, .running)
        XCTAssertEqual([state.progress, state.goal], [2, 14])
        state = try XCTUnwrap(Challenges.state(run, items: closet, wears: diary, today: today))
        XCTAssertEqual(state.status, .lost)
        XCTAssertEqual(state.ended, "2026-11-03")

        // Written down once it is over, and then it stays even if the diary changes.
        let settled = try XCTUnwrap(Challenges.settled([run], items: closet, wears: diary, today: today))
        XCTAssertEqual(settled.first?.won, false)
        XCTAssertEqual(settled.first?.ended, "2026-11-03")
        XCTAssertNil(Challenges.settled(settled, items: closet, wears: diary, today: today))
        XCTAssertEqual(Challenges.state(settled[0], items: closet, wears: Array(diary.prefix(2)), today: today)?.status, .lost)
        XCTAssertNil(Challenges.settled([run], items: closet, wears: Array(diary.prefix(2)), today: today))
        XCTAssertEqual(Challenges.open(.noRepeat, in: [run])?.id, run.id)
        XCTAssertNil(Challenges.open(.noRepeat, in: settled))
        XCTAssertNil(Challenges.open(.noBuy, in: [run]))
    }

    func testTrophiesFromTheClosetTheDiaryAndTheChallengesWon() throws {
        var tee = piece(1, .top)
        tee.price = 6
        let diary = (0..<8).map { n in Wear(day: before(n), items: [tee.id], rating: n < 3 ? 1 : nil) }
        var won = ChallengeRun(kind: "noBuy", started: "2026-09-01")
        won.won = true
        var lost = ChallengeRun(kind: "capsule", started: "2026-10-01")
        lost.won = false
        let list = Dictionary(Trophies.all(items: [tee], outfits: [], wears: diary, runs: [won, lost], today: today).map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(list["first"]?.earned, true)
        XCTAssertEqual(list["streak7"]?.earned, true)
        XCTAssertEqual(list["streak30"]?.value, 8)
        XCTAssertEqual(list["streak30"]?.earned, false)
        XCTAssertEqual(list["wears30"]?.value, 8)
        XCTAssertEqual(list["paid"]?.earned, true)
        XCTAssertEqual(list["rated20"]?.value, 3)
        XCTAssertEqual(list["won-noBuy"]?.earned, true)
        XCTAssertEqual(list["won-capsule"]?.earned, false)
        XCTAssertEqual(list["won5"]?.value, 1)
        XCTAssertEqual(list["inuse"]?.earned, false)
        XCTAssertEqual(list.count, 16)
        // Eight pieces in ten worn in the last three months.
        let old = (1...10).map { piece($0, .top) }
        let used = old.prefix(8).enumerated().map { Wear(day: before($0.offset + 1), items: [$0.element.id]) }
        XCTAssertEqual(Trophies.all(items: old, outfits: [], wears: used, runs: [], today: today).first { $0.id == "inuse" }?.earned, true)
        XCTAssertEqual(Trophies.all(items: old, outfits: [], wears: Array(used.prefix(7)), runs: [], today: today).first { $0.id == "inuse" }?.earned, false)
    }

    func testEveryChallengeAndSeasonHasItsWords() {
        for challenge in Challenge.allCases {
            XCTAssertFalse(challenge.title.isEmpty)
            XCTAssertFalse(challenge.text.isEmpty)
            XCTAssertGreaterThanOrEqual(challenge.days, challenge.goal == 30 ? 30 : challenge.goal)
        }
        for season in ColorSeason.allCases {
            XCTAssertFalse(season.label.isEmpty)
            XCTAssertFalse(season.text.isEmpty)
            XCTAssertTrue(Set(season.good).isDisjoint(with: season.avoid), season.rawValue)
            for key in season.good + season.avoid { XCTAssertNotNil(PaletteColor.named(key), key) }
        }
    }
}

final class ColorMatchTests: XCTestCase {
    func testWhatSuitsNearTheFaceAndTheClosetInThree() {
        let autumn = ColorSeason.autumn.profile
        let olive = piece(1, .top, ["olive", "black"]), black = piece(2, .outerwear, ["black"]), white = piece(3, .dress, ["white"])
        let trousers = piece(4, .bottom, ["black"]), plain = piece(5, .top)
        XCTAssertEqual(ColorMatch.verdict(olive, autumn), .good)
        XCTAssertEqual(ColorMatch.verdict(black, autumn), .avoid)
        XCTAssertEqual(ColorMatch.verdict(white, autumn), .neutral)
        XCTAssertNil(ColorMatch.verdict(trousers, autumn))
        XCTAssertNil(ColorMatch.verdict(plain, autumn))
        let split = ColorMatch.split([olive, black, white, trousers, plain, piece(6, .ski, ["olive"])], autumn)
        XCTAssertEqual([split.good.count, split.avoid.count, split.neutral.count, split.share], [1, 1, 1, 33])
    }

    func testTheAnswerOfTheAIIsKeptToThePalette() throws {
        let read = try XCTUnwrap(ColorMatch.read(["season": "Deep Autumn", "best": ["olive", "Marrone", "orange", "glitter", "olive"],
                                                  "avoid": ["nero", "orange"], "why": " Pelle calda. "]))
        XCTAssertEqual(read.season, "autumn")
        XCTAssertEqual(read.good, ["olive", "brown", "orange"])
        XCTAssertEqual(read.avoid, ["black"])
        XCTAssertEqual(read.note, "Pelle calda.")
        XCTAssertTrue(read.byAI)
        // Too few colors named: the ones of the season, without what it said to avoid.
        let filled = try XCTUnwrap(ColorMatch.read(["season": "winter", "best": ["pink"], "avoid": "pink, beige"]))
        XCTAssertEqual(filled.avoid, ["pink", "beige"])
        XCTAssertEqual(filled.good, ColorSeason.winter.good.filter { $0 != "pink" })
        XCTAssertNil(ColorMatch.read(["season": ""]))
        XCTAssertNil(ColorMatch.read([:]))
    }

    func testTheColorsWeighALittleOnTheIdeasOfTheDay() {
        let olive = piece(1, .top, ["olive"]), trousers = piece(2, .bottom, ["olive"])
        func score(_ item: Item, _ taste: Taste) -> Double {
            Stylist.score([item], lastWorn: [:], today: today, conditions: nil, taste: taste)
        }
        let plain = score(olive, .none)
        XCTAssertGreaterThan(score(olive, Taste(good: ["olive"])), plain)
        XCTAssertLessThan(score(olive, Taste(avoid: ["olive"])), plain)
        // Not for what is worn far from the face.
        XCTAssertEqual(score(trousers, Taste(avoid: ["olive"])), score(trousers, .none))
    }
}

final class TryOnTests: XCTestCase {
    func testTheClothesFirstFivePiecesAtMostAndThePicturesNamedInOrder() {
        let pieces = [piece(1, .bag), piece(2, .shoes), piece(3, .bottom), piece(4, .top), piece(5, .accessory), piece(6, .outerwear), piece(7, .dress)]
        XCTAssertEqual(TryOn.pieces(pieces).map(\.category), [.dress, .top, .bottom, .outerwear, .shoes])
        let prompt = TryOn.prompt(["Maglietta nera", "Jeans dritti"])
        XCTAssertTrue(prompt.contains("image 2: Maglietta nera; image 3: Jeans dritti"))
        XCTAssertTrue(prompt.contains("first image is a photo of a person"))
    }

    func testTheFormAndTheAnswerOfThePictureService() throws {
        let form = TryOn.form(fields: [("model", "gpt-image-1"), ("prompt", "Dress")], images: [Data([1, 2, 3]), Data([4, 5])], boundary: "B")
        let text = String(decoding: form, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("--B\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\ngpt-image-1\r\n"))
        XCTAssertEqual(text.components(separatedBy: "name=\"image[]\"").count - 1, 2)
        XCTAssertTrue(text.contains("filename=\"1.jpg\""))
        XCTAssertTrue(text.hasSuffix("--B--\r\n"))

        XCTAssertEqual(TryOn.answer(["data": [["b64_json": "AQID"]]]).data, Data([1, 2, 3]))
        XCTAssertEqual(TryOn.answer(["data": [["url": "https://example.org/a.png"]]]).url?.host, "example.org")
        XCTAssertNil(TryOn.answer(["data": [["url": "file:///etc/passwd"]]]).url)
        XCTAssertNil(TryOn.answer(["data": [[String: Any]]()]).data)
        XCTAssertNil(TryOn.answer(nil).url)
    }

    func testThePageToVoteCarriesTheTokenAfterTheHash() throws {
        let json = """
        {"id":"ABC","token":"0123456789abcdefghijkl","question":"Quale?","a":{"name":"Uno","items":["6A9D6F1C-2E1B-4C55-9C4B-6C0F9D1E2A11","not an id"]},
         "b":{"name":"Due","items":[]},"votes":{"a":2,"b":5},"created":"2026-11-21T10:00:00.000Z","expires":"2026-11-28T10:00:00.000Z"}
        """
        let poll = try Closet.decoder.decode(Poll.self, from: Data(json.utf8))
        XCTAssertEqual(poll.a.items.count, 1)
        XCTAssertEqual(poll.total, 7)
        XCTAssertEqual(poll.leading, "b")
        let link = try XCTUnwrap(poll.link(server: try XCTUnwrap(URL(string: "http://192.168.1.10:30320"))))
        XCTAssertEqual(link.absoluteString, "http://192.168.1.10:30320/vote.html#0123456789abcdefghijkl")
    }
}

/// The new records through a real ShadowWear server (started by the workflow; skipped without it).
@MainActor
final class NewRecordsSyncTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() async throws {
        for root in roots { try? FileManager.default.removeItem(at: root) }
    }

    private func phone(_ name: String) -> (Closet, SyncService) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        roots.append(root)
        let closet = Closet(root: root)
        let defaults = UserDefaults(suiteName: "sync-test-\(name)-\(UUID().uuidString)")!
        return (closet, SyncService(closet: closet, defaults: defaults, keychain: "sync-test-\(name)-\(UUID().uuidString)"))
    }

    private func image(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
    }

    func testInspirationsTheProfileAndAPollGoThroughTheServer() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["SW_TEST_SERVER"], let password = env["SW_TEST_PASSWORD"] else {
            throw XCTSkip("No test server")
        }
        let (a, syncA) = phone("looks-a")
        let (b, syncB) = phone("looks-b")
        let look = try XCTUnwrap(a.addInspiration(image(.red), board: "Estate", note: "Bello"))
        a.updateProfile { profile in
            profile.sizes = [SizeNote(brand: "Linea", category: .top, size: "M")]
            profile.colors = ColorSeason.autumn.profile
        }
        try await syncA.connect(address: address, user: "ci", password: password)
        XCTAssertNil(syncA.error)
        try await syncB.connect(address: address, user: "ci", password: password)
        XCTAssertNil(syncB.error)
        XCTAssertEqual(b.inspiration(look.id)?.board, "Estate")
        XCTAssertEqual(b.inspiration(look.id)?.note, "Bello")
        XCTAssertNotNil(b.image(of: look))
        XCTAssertEqual(b.profile.sizes.first?.size, "M")
        XCTAssertEqual(b.profile.colors?.season, "autumn")

        // The second phone takes up a challenge and throws the picture away: the first one follows.
        b.updateProfile { $0.challenges.append(ChallengeRun(kind: Challenge.noBuy.rawValue, started: "2026-11-01")) }
        b.deleteInspiration(look.id)
        await syncB.sync()
        XCTAssertNil(syncB.error)
        await syncA.sync()
        XCTAssertNil(syncA.error)
        XCTAssertEqual(a.profile.challenges.map(\.kind), ["noBuy"])
        XCTAssertEqual(a.profile.sizes.first?.size, "M")
        XCTAssertNil(a.inspiration(look.id))

        // "Quale dei due?": the link, a friend's vote without an account, the votes back on the phone.
        let photo = try XCTUnwrap(a.store(ProcessedPhoto(original: image(.red), cutout: image(.blue), colors: ["red"], category: .top)))
        let top = Item(name: "Maglia del sondaggio", category: .top, colors: ["red"], photos: [photo])
        let jeans = Item(name: "Jeans del sondaggio", category: .bottom)
        a.add(top)
        a.add(jeans)
        let poll = try await syncA.makePoll(question: "Quale?", a: Poll.Side(name: "Uno", items: [top.id]), b: Poll.Side(name: "Due", items: [jeans.id]))
        XCTAssertEqual(poll.a.items, [top.id])
        XCTAssertEqual(poll.total, 0)
        let link = try XCTUnwrap(syncA.voteLink(poll))
        XCTAssertTrue(link.absoluteString.hasSuffix("/vote.html#" + poll.token))

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(address)/api/vote/\(poll.token)")))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["choice": "b", "voter": "friend-0001"])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let mine = try await syncA.polls()
        XCTAssertEqual(mine.first { $0.id == poll.id }?.votes.b, 1)
        XCTAssertEqual(mine.first { $0.id == poll.id }?.leading, "b")
        try await syncA.deletePoll(poll.id)
        let left = try await syncA.polls()
        XCTAssertFalse(left.contains { $0.id == poll.id })

        // Nothing left behind for the other tests, which share this server.
        a.delete(top.id)
        a.delete(jeans.id)
        await syncA.sync()
        XCTAssertNil(syncA.error)
    }
}
