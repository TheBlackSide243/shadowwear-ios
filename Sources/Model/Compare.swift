import Foundation

/// "Quale dei due?": two outfits side by side, and a link for a friend to say which one. The
/// votes are kept by the server (the friend has no app and no account).
struct Poll: Decodable, Identifiable, Equatable {
    struct Side: Decodable, Equatable {
        var name: String
        var items: [Item.ID]

        init(name: String, items: [Item.ID]) {
            self.name = name
            self.items = items
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            // Ids the server wrote in another form are skipped, not the whole side.
            items = ((try? c.decodeIfPresent([String].self, forKey: .items)) ?? []).compactMap(UUID.init(uuidString:))
        }

        private enum CodingKeys: String, CodingKey { case name, items }
    }

    struct Votes: Decodable, Equatable {
        var a = 0
        var b = 0
    }

    var id: String
    /// What the link carries: whoever has it can vote.
    var token: String
    var question: String
    var a: Side
    var b: Side
    var votes: Votes
    var created: Date
    var expires: Date

    var total: Int { votes.a + votes.b }

    /// The side ahead: "a", "b", or nil for a tie or no votes.
    var leading: String? {
        votes.a == votes.b ? nil : (votes.a > votes.b ? "a" : "b")
    }

    /// The page a friend opens to vote. The token is after the #: it never reaches a log on the way.
    func link(server: URL) -> URL? {
        guard var parts = URLComponents(url: server.appendingPathComponent("vote.html"), resolvingAgainstBaseURL: false) else { return nil }
        parts.fragment = token
        return parts.url
    }
}

/// "Provalo addosso": the outfit drawn on a photo of the person by a service that makes pictures.
/// What is sent is put together here. Pure functions, so they can be tested.
enum TryOn {
    /// More pieces than this confuse the picture: the clothes first, then shoes and the rest.
    static let limit = 5
    private static let order: [Category] = [.dress, .top, .bottom, .outerwear, .shoes, .ski, .bag, .accessory, .other]

    /// The pieces to send, the ones that cover the most first.
    static func pieces(_ items: [Item]) -> [Item] {
        Array(items.sorted { (order.firstIndex(of: $0.category) ?? 9) < (order.firstIndex(of: $1.category) ?? 9) }.prefix(limit))
    }

    /// What is asked of the service, in English (the models follow it best): the first picture is
    /// the person, the others the clothes, in this order.
    static func prompt(_ names: [String]) -> String {
        let list = names.enumerated().map { "image \($0.offset + 2): \($0.element)" }.joined(separator: "; ")
        return """
        The first image is a photo of a person. The other images are pieces of clothing (\(list)). \
        Show the same person wearing all of these pieces together as one outfit. \
        Keep the person's face, hair, skin, body shape, pose and the background exactly as in the first image: change only the clothes. \
        Keep each piece true to its picture: the same color, cut, fabric and details. \
        A realistic full-body photo, natural light, no text.
        """
    }

    /// A multipart form for the OpenAI-style "images/edits": the fields, then every picture as "image[]".
    static func form(fields: [(String, String)], images: [Data], boundary: String) -> Data {
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        for (name, value) in fields {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        for (index, image) in images.enumerated() {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"image[]\"; filename=\"\(index).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
            body.append(image)
            add("\r\n")
        }
        add("--\(boundary)--\r\n")
        return body
    }

    /// The picture in the answer of the service: base64 in "b64_json", or an address to fetch it from.
    static func answer(_ object: [String: Any]?) -> (data: Data?, url: URL?) {
        let first = (object?["data"] as? [[String: Any]])?.first
        if let text = first?["b64_json"] as? String, let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters), !data.isEmpty {
            return (data, nil)
        }
        if let text = first?["url"] as? String, let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            return (nil, url)
        }
        return (nil, nil)
    }
}
