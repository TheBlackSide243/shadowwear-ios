import Foundation
import Observation
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Where the AI runs. Stored in UserDefaults: never rename the raw values.
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    /// No AI: the app works the same, without the AI buttons.
    case off
    /// The model chosen on the ShadowWear server (Ollama on the NAS).
    case server
    /// Apple Intelligence on this iPhone: text only, nothing leaves the phone.
    case device
    /// A service of the user's own: Ollama, LM Studio, OpenAI or anything with the same API.
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: String(localized: "Nessuna")
        case .server: String(localized: "Server ShadowWear")
        case .device: String(localized: "Apple Intelligence")
        case .custom: String(localized: "Un tuo servizio IA")
        }
    }

    var symbol: String {
        switch self {
        case .off: "slash.circle"
        case .server: "server.rack"
        case .device: "sparkles"
        case .custom: "network"
        }
    }
}

/// The AI settings of this device. The key of the user's service is in the Keychain.
struct AIConfig: Codable, Equatable {
    var provider: AIProvider = .off
    /// The address of the user's own service, e.g. http://192.168.1.10:11434 (Ollama).
    var customURL = ""
    /// The model that sees photos, and the one that writes (empty: the same one).
    var visionModel = ""
    var textModel = ""
    /// The model of the server's Ollama this iPhone uses (empty: the one chosen on the site).
    var serverModel = ""
    /// The model of the user's service that makes pictures, for "Provalo addosso" (e.g. gpt-image-1).
    var imageModel = ""
    /// New pieces are named and tagged by the AI as they are added.
    var autoTag = true
    /// The provider was chosen once (at the first launch or in Settings): not asked again.
    var chosen = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = (try? c.decodeIfPresent(AIProvider.self, forKey: .provider)) ?? .off
        customURL = try c.decodeIfPresent(String.self, forKey: .customURL) ?? ""
        visionModel = try c.decodeIfPresent(String.self, forKey: .visionModel) ?? ""
        textModel = try c.decodeIfPresent(String.self, forKey: .textModel) ?? ""
        serverModel = try c.decodeIfPresent(String.self, forKey: .serverModel) ?? ""
        imageModel = try c.decodeIfPresent(String.self, forKey: .imageModel) ?? ""
        autoTag = try c.decodeIfPresent(Bool.self, forKey: .autoTag) ?? true
        chosen = try c.decodeIfPresent(Bool.self, forKey: .chosen) ?? false
    }
}

enum AIError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}

/// The AI of the app, whichever it is. The questions (prompts) are written here, the same for every
/// provider; each provider only carries them.
@MainActor
@Observable
final class AIService {
    private(set) var config: AIConfig
    private let sync: SyncService
    private let defaults: UserDefaults
    /// The README pictures: the AI shows as ready, nothing is asked.
    private let demo: Bool
    private static let key = "aiConfig"
    static let keychain = "win.shadowbyte.shadowwear.ai"

    init(sync: SyncService, defaults: UserDefaults = .standard, demo: Bool = false) {
        self.sync = sync
        self.defaults = defaults
        self.demo = demo
        if demo {
            var config = AIConfig()
            config.provider = .server
            config.chosen = true
            self.config = config
            return
        }
        config = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AIConfig.self, from: $0) } ?? AIConfig()
    }

    func update(_ change: (inout AIConfig) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        config = next
        defaults.set(try? JSONEncoder().encode(next), forKey: Self.key)
    }

    var apiKey: String {
        get { Keychain.read(service: Self.keychain) ?? "" }
        set { Keychain.write(newValue.isEmpty ? nil : newValue, service: Self.keychain) }
    }

    // MARK: What can be done

    /// Whether Apple Intelligence can answer on this iPhone (iOS 26 or later, turned on, model ready).
    static var deviceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    /// Why Apple Intelligence cannot answer, in words for the settings.
    static var deviceProblem: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.deviceNotEligible): return String(localized: "Questo iPhone non ha Apple Intelligence.")
            case .unavailable(.appleIntelligenceNotEnabled): return String(localized: "Attiva Apple Intelligence in Impostazioni → Apple Intelligence e Siri.")
            case .unavailable(.modelNotReady): return String(localized: "Il modello di Apple Intelligence si sta ancora scaricando: riprova più tardi.")
            default: return String(localized: "Apple Intelligence non è disponibile adesso.")
            }
        }
        #endif
        return String(localized: "Serve iOS 26 o successivo.")
    }

    /// The AI can look at photos (tags, selfie).
    var canSee: Bool {
        if demo { return true }
        return switch config.provider {
        case .off, .device: false
        case .server: serverReady
        case .custom: customBase != nil && !(config.visionModel.isEmpty && config.textModel.isEmpty)
        }
    }

    /// The server answers with a model: the one of the site, or the one this iPhone chose.
    private var serverReady: Bool {
        sync.isOn && (sync.aiReady || (sync.aiAvailable && !config.serverModel.isEmpty))
    }

    /// The AI can write (stylist, ideas around a piece, packing tips).
    var canTalk: Bool {
        if demo { return true }
        return switch config.provider {
        case .off: false
        case .device: Self.deviceAvailable
        case .server: serverReady
        case .custom: customBase != nil && !(config.visionModel.isEmpty && config.textModel.isEmpty)
        }
    }

    var isOn: Bool { canSee || canTalk }

    /// There is a service that makes pictures (for "Provalo addosso"): the server's, or the user's own.
    var canDress: Bool {
        if demo { return true }
        return switch config.provider {
        case .off, .device: false
        case .server: sync.isOn && sync.aiImages
        case .custom: customBase != nil && !config.imageModel.isEmpty
        }
    }

    /// One line on what the AI is now, for the settings and the tools.
    var summary: String {
        if demo { return String(localized: "IA del server ShadowWear") }
        switch config.provider {
        case .off: return String(localized: "IA spenta")
        case .server:
            if !sync.isOn { return String(localized: "Server non collegato") }
            if !config.serverModel.isEmpty, sync.aiAvailable { return String(localized: "\(config.serverModel) · server ShadowWear") }
            return sync.aiReady ? String(localized: "IA del server ShadowWear") : String(localized: "Il server non ha ancora un modello IA")
        case .device:
            return Self.deviceAvailable ? String(localized: "Apple Intelligence sull'iPhone") : (Self.deviceProblem ?? "")
        case .custom:
            guard let base = customBase else { return String(localized: "Indirizzo del servizio IA mancante") }
            let model = config.visionModel.isEmpty ? config.textModel : config.visionModel
            return model.isEmpty ? String(localized: "Scegli un modello") : "\(model) · \(base.host ?? "")"
        }
    }

    /// The user's service with its /v1 path: "http://nas:11434" → "http://nas:11434/v1".
    var customBase: URL? {
        Self.base(config.customURL)
    }

    nonisolated static func base(_ text: String) -> URL? {
        guard var url = SyncService.address(text) else { return nil }
        if !url.path.hasSuffix("/v1") && !url.path.contains("/v1/") {
            url = url.appendingPathComponent("v1")
        }
        return url
    }

    // MARK: Asking

    /// Asks the AI; `json` asks for a JSON object as the answer. A photo needs a provider that sees.
    func ask(system: String, prompt: String, image: UIImage? = nil, json: Bool = false) async throws -> String {
        switch config.provider {
        case .off:
            throw AIError.message(String(localized: "L'IA è spenta: accendila in Impostazioni → Intelligenza artificiale."))
        case .server:
            return try await sync.askAI(system: system, prompt: prompt, image: image.flatMap(Self.jpeg), json: json,
                                        model: config.serverModel)
        case .device:
            guard image == nil else {
                throw AIError.message(String(localized: "Apple Intelligence non guarda le foto: per questo serve l'IA del server o un tuo servizio IA."))
            }
            return try await Self.askDevice(system: system, prompt: prompt, json: json)
        case .custom:
            return try await askCustom(system: system, prompt: prompt, image: image, json: json)
        }
    }

    private static func jpeg(_ image: UIImage) -> Data? {
        Closet.thumbnail(image, side: 1024).jpegData(compressionQuality: 0.85)
    }

    private static func askDevice(system: String, prompt: String, json: Bool) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else {
                throw AIError.message(deviceProblem ?? String(localized: "Apple Intelligence non è disponibile adesso."))
            }
            let instructions = json ? system + "\n" + String(localized: "Rispondi solo con un oggetto JSON valido, senza altro testo.") : system
            let session = LanguageModelSession(instructions: instructions)
            do {
                return try await session.respond(to: prompt).content
            } catch {
                throw AIError.message(String(localized: "Apple Intelligence non ha risposto: \(error.localizedDescription)"))
            }
        }
        #endif
        throw AIError.message(String(localized: "Serve iOS 26 o successivo."))
    }

    private func askCustom(system: String, prompt: String, image: UIImage?, json: Bool) async throws -> String {
        guard let base = customBase else { throw AIError.message(String(localized: "Scrivi l'indirizzo del tuo servizio IA.")) }
        let model = image != nil
            ? (config.visionModel.isEmpty ? config.textModel : config.visionModel)
            : (config.textModel.isEmpty ? config.visionModel : config.textModel)
        guard !model.isEmpty else { throw AIError.message(String(localized: "Scegli il modello del tuo servizio IA.")) }
        var content: [[String: Any]] = [["type": "text", "text": prompt]]
        if let image, let data = Self.jpeg(image) {
            content.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + data.base64EncodedString()]])
        }
        var body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": system], ["role": "user", "content": content]],
            "temperature": json ? 0.2 : 0.6,
            "stream": false,
        ]
        if json { body["response_format"] = ["type": "json_object"] }
        do {
            return try await chatCompletion(base, body)
        } catch let AIError.message(text) where json && text.contains("400") {
            // Some servers do not know response_format: once more without it.
            body.removeValue(forKey: "response_format")
            return try await chatCompletion(base, body)
        }
    }

    private func chatCompletion(_ base: URL, _ body: [String: Any]) async throws -> String {
        var request = URLRequest(url: base.appendingPathComponent("chat/completions"), timeoutInterval: 240)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError.message(String(localized: "Il servizio IA non risponde: \(error.localizedDescription)"))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard (200..<300).contains(status) else {
            let detail = (object?["error"] as? [String: Any])?["message"] as? String ?? (object?["error"] as? String) ?? ""
            throw AIError.message(String(localized: "Il servizio IA ha risposto \(status). \(detail)"))
        }
        guard let choices = object?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String, !text.isEmpty else {
            throw AIError.message(String(localized: "Il servizio IA ha dato una risposta vuota."))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The models of the user's service, to choose from.
    func customModels(url: String, key: String) async throws -> [String] {
        guard let base = Self.base(url) else { throw AIError.message(String(localized: "Indirizzo non valido.")) }
        var request = URLRequest(url: base.appendingPathComponent("models"), timeoutInterval: 15)
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError.message(String(localized: "Il servizio IA non risponde: \(error.localizedDescription)"))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw AIError.message(String(localized: "Il servizio IA ha risposto \(status).")) }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = (object?["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        return list.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: The questions

    private var italian: Bool { Locale.current.language.languageCode?.identifier != "en" }

    private var languageRule: String {
        italian ? "Rispondi sempre in italiano." : "Always answer in English."
    }

    /// What the piece in the photo is, for a new piece or "Descrivi con l'IA".
    func describe(_ image: UIImage) async throws -> AIDescription {
        let system = """
        You tag clothes for a digital closet. You look at one photo with one piece of clothing (or shoes, a bag, an accessory) and describe it. \(languageRule)
        """
        let prompt = """
        Describe the piece in the photo. Answer only with a JSON object with these keys:
        "name": a short name, 2-4 words, in \(italian ? "Italian" : "English"), starting with the exact kind of piece (\(italian ? "T-shirt, polo, camicia, felpa, maglione, jeans, chino, gonna, sneakers, stivaletti, zaino…" : "T-shirt, polo, shirt, sweatshirt, jumper, jeans, chinos, skirt, sneakers, boots, backpack…")), then the color or what makes it stand out (e.g. \(italian ? "\"T-shirt bianca con stampa\", \"Felpa grigia con cappuccio\"" : "\"White printed T-shirt\", \"Grey hooded sweatshirt\"")),
        "brand": the brand, only when you can read it on a logo, a print or a label in the photo; otherwise "",
        "size": the size, only when you can read it on a label in the photo; otherwise "",
        "category": one of \(Category.allCases.map(\.rawValue).joined(separator: ", ")),
        "colors": 1-3 of these English words, exactly as written: \(PaletteColor.all.map(\.key).joined(separator: ", ")), the main one first,
        "warmth": light, medium or warm,
        "material": the fabric, a word or two,
        "pattern": solid, striped, checked, floral, printed… in a word or two,
        "style": casual, smart, sporty, elegant… in a word or two,
        "formality": one of casual, smart, formal, sporty,
        "seasons": the seasons it is for, from spring, summer, autumn, winter,
        "notes": one sentence on what it goes with or how to care for it.
        The words of name, material, pattern, style and notes in \(italian ? "Italian" : "English"). Never guess a brand from the style alone.
        """
        let text: String
        do {
            text = try await ask(system: system, prompt: prompt, image: image, json: true)
        } catch SyncService.SyncError.oldServer {
            // A server before 0.5 knows only its own question.
            return try await sync.describe(image, model: config.serverModel)
        }
        guard let object = AIJSON.object(text) else { throw AIError.message(String(localized: "L'IA ha risposto in un modo che non capisco: riprova.")) }
        return AIDescription(json: object)
    }

    /// What the label inside a piece says: brand, size, fabric and how to wash it.
    func readLabel(_ image: UIImage) async throws -> AILabel {
        let system = "You read the labels sewn inside clothes: the brand label and the care label. \(languageRule)"
        let prompt = """
        The photo shows the label of a piece of clothing. Read what is written on it and answer only with a JSON object with these keys:
        "brand": the brand, as written,
        "size": the size, as written in the biggest letters (e.g. M, 42, 32/34); when it is given for several countries, the letter size (S, M, L…) if there is one, otherwise the European one,
        "material": the fabric composition, short, in \(italian ? "Italian" : "English") (e.g. \(italian ? "\"100% cotone\", \"80% lana, 20% poliammide\"" : "\"100% cotton\", \"80% wool, 20% polyamide\"")),
        "care": how to wash and dry it, one short sentence in \(italian ? "Italian" : "English"), from the words and the care symbols (e.g. \(italian ? "\"Lavare a 30 gradi, non in asciugatrice\"" : "\"Wash at 30 degrees, no tumble dryer\"")).
        Use "" for what you cannot read. Never guess.
        """
        let text = try await ask(system: system, prompt: prompt, image: image, json: true)
        guard let object = AIJSON.object(text) else { throw AIError.message(String(localized: "L'IA ha risposto in un modo che non capisco: riprova.")) }
        let label = AILabel(json: object)
        if label.isEmpty { throw AIError.message(String(localized: "Sull'etichetta non sono riuscito a leggere niente: riprova con una foto più vicina e a fuoco.")) }
        return label
    }

    /// The pieces of the closet as a numbered list, one line each, for the questions that need it.
    static func catalogue(_ items: [Item], limit: Int = 400) -> String {
        items.prefix(limit).enumerated().map { index, item in
            let colors = item.colors.compactMap { PaletteColor.named($0)?.name }.joined(separator: "/")
            let extra = [item.category.label, colors, item.effectiveWarmth.label, item.material, item.pattern, item.style, item.brand]
                .filter { !$0.isEmpty }.joined(separator: ", ")
            return "\(index + 1). \(item.displayName) (\(extra))"
        }.joined(separator: "\n")
    }

    /// Which pieces of the closet are in a photo of the user wearing them.
    func whichPieces(in photo: UIImage, items: [Item]) async throws -> [Item.ID] {
        let list = Array(items.prefix(300))
        let system = "You recognise clothes. You compare a photo of a person with the numbered list of the clothes they own. \(languageRule)"
        let prompt = """
        These are the clothes the person owns:
        \(Self.catalogue(list))

        Which of them is the person wearing in the photo? Only the ones you are fairly sure of, at most one per kind of piece.
        Answer only with a JSON object: {"pieces": [the numbers]}.
        """
        let text = try await ask(system: system, prompt: prompt, image: photo, json: true)
        let numbers = AIJSON.numbers(text, key: "pieces")
        var seen = Set<Item.ID>()
        return numbers.compactMap { n in
            guard n >= 1, n <= list.count else { return nil }
            let id = list[n - 1].id
            return seen.insert(id).inserted ? id : nil
        }
    }

    /// An outfit seen in a photo (somebody else's, a screenshot), made again with the pieces of the
    /// closet: what it is made of, and for each piece the one of the closet that stands in for it.
    func remake(_ photo: UIImage, items: [Item]) async throws -> [LookPiece] {
        let owned = items.filter { !$0.stored }
        let list = Array(owned.prefix(300))
        let system = "You are a stylist who rebuilds an outfit seen in a photo with the clothes a person already owns. \(languageRule)"
        let prompt = """
        The photo shows an outfit: somebody wearing it, or its pieces laid out. First work out what it is made of: every piece of clothing, the shoes, the bag and the accessories that stand out, from the head to the feet, at most \(Remake.limit). Leave out what you cannot see.

        These are the clothes the person owns, numbered:
        \(Self.catalogue(list))

        For each piece of the outfit, pick the owned piece that could take its place: the same kind of piece (a jacket for a jacket, trousers for trousers, shoes for shoes), then the closest color and style. Use 0 when nothing owned is close enough. Never use the same number twice.
        Answer only with a JSON object: {"pieces": [{"what": "...", "category": "...", "colors": ["..."], "match": 0}]} where
        "what": a short name of the piece in the photo, 2-4 words, in \(italian ? "Italian" : "English"), the kind first and then the color (e.g. \(italian ? "\"Giacca di pelle nera\", \"Jeans chiari\"" : "\"Black leather jacket\", \"Light jeans\"")),
        "category": one of \(Category.allCases.map(\.rawValue).joined(separator: ", ")),
        "colors": 1-2 of these English words, exactly as written: \(PaletteColor.all.map(\.key).joined(separator: ", ")), the main one first,
        "match": the number of the owned piece, or 0.
        """
        let text = try await ask(system: system, prompt: prompt, image: photo, json: true)
        guard let object = AIJSON.object(text) else { throw AIError.message(String(localized: "L'IA ha risposto in un modo che non capisco: riprova.")) }
        let pieces = Remake.read(object, list: list, items: owned)
        if pieces.isEmpty {
            throw AIError.message(String(localized: "Nella foto non ho trovato un outfit: riprova con una foto in cui i vestiti si vedono bene."))
        }
        return pieces
    }

    /// Outfits built around one piece, with a sentence on each.
    func pairings(for item: Item, items: [Item], conditions: Conditions?) async throws -> [AIOutfit] {
        let others = items.filter { $0.id != item.id && !$0.stored }
        let list = Array(others.prefix(250))
        let weather = conditions.map { "The weather today: \(Int($0.low))-\(Int($0.high)) °C, rain \($0.rain)%." } ?? ""
        let system = "You are a personal stylist. You build outfits only from the clothes the person owns. \(languageRule)"
        let prompt = """
        The piece to wear: \(item.displayName) (\(item.category.label), \(item.colors.compactMap { PaletteColor.named($0)?.name }.joined(separator: "/"))).
        The other clothes, numbered:
        \(Self.catalogue(list))
        \(weather)

        Make 3 different outfits with this piece and some of the numbered clothes: something for the body and the legs (or a dress), shoes, and a coat or accessories when they help.
        Answer only with a JSON object: {"outfits": [{"pieces": [numbers], "why": "one short sentence"}]}.
        """
        let text = try await ask(system: system, prompt: prompt, json: true)
        guard let object = AIJSON.object(text), let outfits = object["outfits"] as? [[String: Any]] else {
            throw AIError.message(String(localized: "L'IA ha risposto in un modo che non capisco: riprova."))
        }
        return outfits.compactMap { entry in
            let numbers = AIJSON.ints(entry["pieces"])
            var ids = [item.id]
            for n in numbers where n >= 1 && n <= list.count && !ids.contains(list[n - 1].id) { ids.append(list[n - 1].id) }
            guard ids.count > 1 else { return nil }
            return AIOutfit(items: ids, why: (entry["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// How the stylist answers when the person says where they are going: one outfit, and a last
    /// line with its pieces that the app turns into an outfit to wear or to save (see Advice).
    static let outfitRule = """
    When the person says where they are going or what they have to do (a dinner, work, a date, a trip), propose one complete outfit for it from the closet: fit for the occasion, the weather and the hour, and say why in a sentence or two. Whenever you propose an outfit to wear, end the answer with one last line that lists its pieces, exactly in this form: OUTFIT: [3] [7] [12] (a top and a bottom, or a dress; shoes; a jacket, a bag or accessories when they help). Leave that line out when you are not proposing an outfit.
    """

    /// The hour as the AI reads it: 19:05.
    static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// One answer of the stylist chat: the closet, the weather and what was said so far.
    func stylist(_ history: [ChatMessage], items: [Item], wears: [Wear], conditions: Conditions?) async throws -> String {
        // Apple's model reads about 4000 words in all: a shorter list there.
        let limit = config.provider == .device ? 60 : 300
        let list = Array(items.filter { !$0.stored }.prefix(limit))
        let lastWorn = Dictionary(wears.flatMap { w in w.items.map { ($0, w.day) } }, uniquingKeysWith: { max($0, $1) })
        let recent = list.enumerated().compactMap { index, item in lastWorn[item.id].map { "\(index + 1): \($0)" } }.prefix(40)
        let weather = conditions.map { "Today: \(Int($0.low))-\(Int($0.high)) °C, rain \($0.rain)%." } ?? "The weather is not known."
        let system = """
        You are the personal stylist inside the ShadowWear app. You know the person's closet (the numbered list) and suggest what to wear, what goes with what, what is missing, how to care for the clothes. When you mention a piece of the closet, write its number in square brackets, e.g. [3]. Be concise and practical, no more than about 120 words. \(languageRule)
        \(Self.outfitRule)
        The closet:
        \(Self.catalogue(list, limit: limit))
        \(weather)
        Last worn (number: day): \(recent.joined(separator: ", "))
        Today is \(Day.key(Date())), and it is \(Self.clock(Date())) now.
        """
        let talk = history.suffix(10).map { ($0.fromUser ? "Person: " : "Stylist: ") + $0.text }.joined(separator: "\n")
        return try await ask(system: system, prompt: talk + "\nStylist:")
    }

    /// Which colors suit the person in a selfie: one of the four color seasons, and the colors of
    /// the palette to wear near the face and to leave alone.
    func colors(in selfie: UIImage) async throws -> ColorProfile {
        let system = "You are a personal color analyst. You look at a photo of a person's face and say which colors suit them, from the tone of the skin, the color of the eyes and the hair. \(languageRule)"
        let prompt = """
        Look at the person in the photo: the undertone of the skin (warm or cool), how light or deep the skin, the eyes and the hair are, and how much contrast there is between them. Choose the color season that fits best.
        Answer only with a JSON object with these keys:
        "season": one of spring, summer, autumn, winter,
        "best": 6-8 of these English words, exactly as written, the colors to wear near the face, the best first: \(PaletteColor.all.map(\.key).joined(separator: ", ")),
        "avoid": 3-5 of the same words, the colors that take the light off the face,
        "why": two short sentences in \(italian ? "Italian" : "English") on what you saw and why this season.
        If no face shows in the photo, answer {"season": ""}.
        """
        let text = try await ask(system: system, prompt: prompt, image: selfie, json: true)
        guard let object = AIJSON.object(text) else { throw AIError.message(String(localized: "L'IA ha risposto in un modo che non capisco: riprova.")) }
        guard let profile = ColorMatch.read(object) else {
            throw AIError.message(String(localized: "Nella foto non ho visto bene il viso: riprova con un selfie alla luce del giorno, senza filtri."))
        }
        return profile
    }

    /// The outfit drawn on the photo of the person, by the server's picture service or the user's own.
    func tryOn(person: UIImage, pieces: [(name: String, image: UIImage)]) async throws -> UIImage {
        guard let personData = Self.flat(person, side: 1024) else { throw AIError.message(String(localized: "Foto non leggibile.")) }
        let garments = pieces.compactMap { Self.flat($0.image, side: 768) }
        guard !garments.isEmpty, garments.count == pieces.count else { throw AIError.message(String(localized: "Le foto dei capi non si leggono.")) }
        let prompt = TryOn.prompt(pieces.map(\.name))
        let data: Data
        switch config.provider {
        case .server:
            data = try await sync.tryOn(person: personData, garments: garments, prompt: prompt)
        case .custom:
            data = try await tryOnCustom(person: personData, garments: garments, prompt: prompt)
        case .off, .device:
            throw AIError.message(String(localized: "Per provare un outfit addosso serve un servizio che crea immagini: quello del server ShadowWear o un tuo servizio IA."))
        }
        guard let image = UIImage(data: data) else { throw AIError.message(String(localized: "Il servizio delle immagini ha dato una risposta vuota.")) }
        return image
    }

    /// A photo as a JPEG on white (a cut-out has no background of its own), no bigger than `side`.
    private static func flat(_ image: UIImage, side: CGFloat) -> Data? {
        let small = Closet.thumbnail(image, side: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let flat = UIGraphicsImageRenderer(size: small.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: small.size))
            small.draw(in: CGRect(origin: .zero, size: small.size))
        }
        return flat.jpegData(compressionQuality: 0.9)
    }

    private func tryOnCustom(person: Data, garments: [Data], prompt: String) async throws -> Data {
        guard let base = customBase else { throw AIError.message(String(localized: "Scrivi l'indirizzo del tuo servizio IA.")) }
        guard !config.imageModel.isEmpty else { throw AIError.message(String(localized: "Scegli il modello che crea le immagini.")) }
        let boundary = "shadowwear-" + UUID().uuidString
        var request = URLRequest(url: base.appendingPathComponent("images/edits"), timeoutInterval: 420)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let key = apiKey
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = TryOn.form(fields: [("model", config.imageModel), ("prompt", prompt), ("n", "1")],
                                      images: [person] + garments, boundary: boundary)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError.message(String(localized: "Il servizio IA non risponde: \(error.localizedDescription)"))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard (200..<300).contains(status) else {
            let detail = (object?["error"] as? [String: Any])?["message"] as? String ?? (object?["error"] as? String) ?? ""
            throw AIError.message(String(localized: "Il servizio IA ha risposto \(status). \(detail)"))
        }
        let answer = TryOn.answer(object)
        if let image = answer.data { return image }
        if let url = answer.url, let (fetched, _) = try? await URLSession.shared.data(from: url), !fetched.isEmpty { return fetched }
        throw AIError.message(String(localized: "Il servizio delle immagini ha dato una risposta vuota."))
    }

    /// A few tips for the suitcase, on top of the list the app makes.
    func packingTips(trip: TripPlan, list: [PackingLine]) async throws -> String {
        let system = "You are a practical travel stylist. \(languageRule)"
        let lines = list.map { "\($0.count) × \($0.category.label)" }.joined(separator: ", ")
        let weather = trip.days.compactMap(\.conditions).map { "\(Int($0.low))-\(Int($0.high)) °C rain \($0.rain)%" }.joined(separator: "; ")
        let prompt = """
        A trip to \(trip.place.name), \(trip.nights) nights, for: \(trip.occasionNames.joined(separator: ", ")).\(trip.manual ? " The person packs by hand." : "")
        Weather by day: \(weather.isEmpty ? "not known" : weather).
        The suitcase so far: \(lines).
        Give 3-5 short tips (one line each, starting with "• ") on what to add, leave home or watch out for.
        """
        return try await ask(system: system, prompt: prompt)
    }
}

/// An outfit the AI put together, with its reason.
/// What the AI read on the label of a piece.
struct AILabel: Equatable {
    var brand = ""
    var size = ""
    var material = ""
    var care = ""

    init(brand: String = "", size: String = "", material: String = "", care: String = "") {
        self.brand = brand
        self.size = size
        self.material = material
        self.care = care
    }

    init(json: [String: Any]) {
        func text(_ key: String, _ limit: Int) -> String {
            let value = AIJSON.string(json[key])
            // Some models write "unknown" or "N/A" instead of leaving it empty.
            return ["unknown", "n/a", "none", "-", "—", "sconosciuto", "sconosciuta", "non leggibile"].contains(value.lowercased()) ? "" : String(value.prefix(limit))
        }
        self.init(brand: text("brand", 60), size: text("size", 30), material: text("material", 80), care: text("care", 200))
    }

    var isEmpty: Bool { brand.isEmpty && size.isEmpty && material.isEmpty && care.isEmpty }

    /// The label is what the piece really is: what it says replaces the fields, and the care goes into the notes.
    func apply(to item: inout Item) {
        if !brand.isEmpty { item.brand = brand }
        if !size.isEmpty { item.size = size }
        if !material.isEmpty { item.material = material }
        if !care.isEmpty, !item.notes.localizedCaseInsensitiveContains(care) {
            item.notes = item.notes.isEmpty ? care : item.notes + "\n" + care
        }
    }
}

struct AIOutfit: Identifiable, Equatable {
    let id = UUID()
    var items: [Item.ID]
    var why: String
}

/// One message of the stylist chat.
struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    var fromUser: Bool
    var text: String
}

/// Reading the AI's JSON, which is not always clean: code fences, words around it, numbers as text.
enum AIJSON {
    static func object(_ text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func ints(_ value: Any?) -> [Int] {
        guard let array = value as? [Any] else { return [] }
        return array.compactMap { element in
            if let n = element as? Int { return n }
            if let n = element as? Double { return Int(n) }
            if let s = element as? String { return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "[]# "))) }
            return nil
        }
    }

    static func numbers(_ text: String, key: String) -> [Int] {
        ints(object(text)?[key])
    }

    static func string(_ value: Any?) -> String {
        (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func strings(_ value: Any?) -> [String] {
        if let array = value as? [Any] { return array.compactMap { ($0 as? String)?.lowercased() } }
        if let text = value as? String { return text.lowercased().split(whereSeparator: { ",; ".contains($0) }).map(String.init) }
        return []
    }
}
