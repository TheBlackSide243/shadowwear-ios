import Foundation

/// A size written by hand: of a brand not yet in the closet, or the usual one of a kind of piece
/// (no brand). The sizes of the pieces themselves are read from the closet.
struct SizeNote: Codable, Hashable, Identifiable {
    var id = UUID()
    var brand = ""
    var category: Category?
    var size = ""

    init(brand: String = "", category: Category? = nil, size: String = "") {
        self.brand = brand
        self.category = category
        self.size = size
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        brand = (try? c.decodeIfPresent(String.self, forKey: .brand)) ?? ""
        category = try? c.decodeIfPresent(Category.self, forKey: .category)
        size = (try? c.decodeIfPresent(String.self, forKey: .size)) ?? ""
    }
}

/// A challenge taken up: which one, the day it started and, once it is over, how it went.
struct ChallengeRun: Codable, Hashable, Identifiable {
    var id = UUID()
    /// `Challenge.rawValue`; a kind this version does not know is kept and not shown.
    var kind: String
    /// yyyy-MM-dd, as in the diary.
    var started: String
    /// How many pieces to bring back, fixed when the challenge starts (the forgotten ones change).
    var goal: Int?
    var ended: String?
    var won: Bool?

    init(kind: String, started: String, goal: Int? = nil) {
        self.kind = kind
        self.started = started
        self.goal = goal
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        started = (try? c.decodeIfPresent(String.self, forKey: .started)) ?? ""
        goal = try? c.decodeIfPresent(Int.self, forKey: .goal)
        ended = try? c.decodeIfPresent(String.self, forKey: .ended)
        won = try? c.decodeIfPresent(Bool.self, forKey: .won)
    }
}

/// The colors that suit the person: a color season, chosen by hand or read by the AI in a selfie.
struct ColorProfile: Codable, Equatable {
    /// `ColorSeason.rawValue`.
    var season: String
    /// PaletteColor keys.
    var good: [String]
    var avoid: [String]
    /// The AI's sentence on why, empty when chosen by hand.
    var note = ""
    var byAI = false

    init(season: String, good: [String], avoid: [String], note: String = "", byAI: Bool = false) {
        self.season = season
        self.good = good
        self.avoid = avoid
        self.note = note
        self.byAI = byAI
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        season = (try? c.decodeIfPresent(String.self, forKey: .season)) ?? ""
        good = (try? c.decodeIfPresent([String].self, forKey: .good)) ?? []
        avoid = (try? c.decodeIfPresent([String].self, forKey: .avoid)) ?? []
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        byAI = (try? c.decodeIfPresent(Bool.self, forKey: .byAI)) ?? false
    }
}

/// What the closet knows about the person, one record kept in sync like the pieces: the sizes
/// written by hand, the challenges and the colors that suit them.
struct Profile: Codable, Equatable {
    /// One profile per closet: the same id on every device and on the server.
    static let recordID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!

    var id = Profile.recordID
    var sizes: [SizeNote] = []
    var challenges: [ChallengeRun] = []
    var colors: ColorProfile?
    /// 1970 until something is written: an untouched profile is never sent to the server.
    var updated = Date(timeIntervalSince1970: 0)

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sizes = (try? c.decodeIfPresent([SizeNote].self, forKey: .sizes)) ?? []
        challenges = (try? c.decodeIfPresent([ChallengeRun].self, forKey: .challenges)) ?? []
        colors = try? c.decodeIfPresent(ColorProfile.self, forKey: .colors)
        updated = (try? c.decodeIfPresent(Date.self, forKey: .updated)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Whether anything was ever written in it.
    var touched: Bool { updated.ms > 0 }
}

/// A picture kept for inspiration: an outfit seen somewhere, on a board of the person's own.
/// Its file is <photo>.jpg among the photos of the closet.
struct Inspiration: Codable, Hashable, Identifiable {
    var id = UUID()
    var photo = UUID()
    /// The board it is on; empty for none.
    var board = ""
    var note = ""
    /// Where it comes from, when the person wrote it.
    var link = ""
    var created = Date()
    var updated = Date()

    init(photo: UUID, board: String = "") {
        self.photo = photo
        self.board = board
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        photo = (try? c.decodeIfPresent(UUID.self, forKey: .photo)) ?? UUID()
        board = (try? c.decodeIfPresent(String.self, forKey: .board)) ?? ""
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        link = (try? c.decodeIfPresent(String.self, forKey: .link)) ?? ""
        created = (try? c.decodeIfPresent(Date.self, forKey: .created)) ?? Date()
        updated = (try? c.decodeIfPresent(Date.self, forKey: .updated)) ?? created
    }

    var fileName: String { photo.uuidString + ".jpg" }

    var url: URL? {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}

extension Array where Element == Inspiration {
    /// The names of the boards, in alphabetical order, each once whatever its capitals.
    var boards: [String] {
        var seen: [String: String] = [:]
        for look in self {
            let name = look.board.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if seen[name.lowercased()] == nil { seen[name.lowercased()] = name }
        }
        return seen.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The pictures of a board (nil: all of them, "": the ones on no board), the newest first.
    func on(_ board: String?) -> [Inspiration] {
        filter { look in
            guard let board else { return true }
            return look.board.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == board.lowercased()
        }
        .sorted { $0.created > $1.created }
    }
}
