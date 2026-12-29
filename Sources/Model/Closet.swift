import ImageIO
import Observation
import UIKit

/// The closet on this device: Documents/Armadio/items.json, outfits.json, diario.json and the
/// photos in Documents/Armadio/Foto, also visible in the Files app. Written on every change.
@MainActor
@Observable
final class Closet {
    private(set) var items: [Item] = []
    private(set) var outfits: [Outfit] = []
    /// What was worn, a day at a time (several entries on the same day are allowed).
    private(set) var wears: [Wear] = []
    /// Things to buy (Cosa comprare).
    private(set) var wishes: [Wish] = []
    /// Pictures kept for inspiration, on their boards.
    private(set) var inspirations: [Inspiration] = []
    /// The sizes written by hand, the challenges and the colors that suit the person.
    private(set) var profile = Profile()
    /// The last thing that went wrong while reading or writing, for the error banner.
    var error: String?
    /// Deleted here and not yet told to the server.
    private(set) var pendingDeletes: [Tombstone] = []
    /// Photo files changed here (a new cut-out) that must go up again even if the server has them.
    private(set) var pendingPhotos: Set<String> = []
    /// Called after every change made on this device (not for changes that came from the server).
    @ObservationIgnored var onLocalChange: (() -> Void)?
    @ObservationIgnored private var applyingRemote = false

    let root: URL
    private var photos: URL { root.appendingPathComponent("Foto", isDirectory: true) }
    private var file: URL { root.appendingPathComponent("items.json") }
    private var outfitsFile: URL { root.appendingPathComponent("outfits.json") }
    private var wearsFile: URL { root.appendingPathComponent("diario.json") }
    private var wishesFile: URL { root.appendingPathComponent("desideri.json") }
    private var inspirationsFile: URL { root.appendingPathComponent("ispirazioni.json") }
    private var profileFile: URL { root.appendingPathComponent("profilo.json") }
    /// Hidden from the Files app (dot file): what is still to send to the server.
    private var syncFile: URL { root.appendingPathComponent(".sync.json") }
    private let cache = NSCache<NSString, UIImage>()

    nonisolated static var defaultRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Armadio", isDirectory: true)
    }

    init(root: URL = Closet.defaultRoot) {
        self.root = root
        try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        load()
        loadSync()
    }

    // MARK: Items

    func item(_ id: Item.ID) -> Item? { items.first { $0.id == id } }

    func add(_ item: Item) {
        items.append(item)
        save()
    }

    func update(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return add(item) }
        var changed = item
        changed.updated = Self.stamp(after: items[i].updated)
        // Photos the edit dropped leave the disk with it.
        let kept = Set(changed.photos.map(\.id))
        for photo in items[i].photos where !kept.contains(photo.id) { deleteFiles(of: photo) }
        items[i] = changed
        save()
    }

    func delete(_ id: Item.ID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        for photo in items[i].photos { deleteFiles(of: photo) }
        // After the copy deleted, or the other devices would keep it (its stamp would look newer).
        let at = Self.stamp(after: items[i].updated)
        items.remove(at: i)
        remember(.init(kind: "items", id: id, at: at))
        save()
        // Outfits lose the piece; the diary keeps its id (the day shows the pieces still there).
        if outfits.contains(where: { $0.items.contains(id) }) {
            for j in outfits.indices where outfits[j].items.contains(id) {
                outfits[j].items.removeAll { $0 == id }
                outfits[j].updated = Self.stamp(after: outfits[j].updated)
            }
            saveOutfits()
        }
    }

    func toggleFavorite(_ id: Item.ID) {
        guard var item = item(id) else { return }
        item.favorite.toggle()
        update(item)
    }

    // MARK: Outfits

    func outfit(_ id: Outfit.ID) -> Outfit? { outfits.first { $0.id == id } }

    func add(_ outfit: Outfit) {
        outfits.append(outfit)
        saveOutfits()
    }

    func update(_ outfit: Outfit) {
        guard let i = outfits.firstIndex(where: { $0.id == outfit.id }) else { return add(outfit) }
        var changed = outfit
        changed.updated = Self.stamp(after: outfits[i].updated)
        outfits[i] = changed
        saveOutfits()
    }

    func deleteOutfit(_ id: Outfit.ID) {
        let at = Self.stamp(after: outfit(id)?.updated)
        outfits.removeAll { $0.id == id }
        remember(.init(kind: "outfits", id: id, at: at))
        saveOutfits()
    }

    func toggleFavoriteOutfit(_ id: Outfit.ID) {
        guard var outfit = outfit(id) else { return }
        outfit.favorite.toggle()
        update(outfit)
    }

    /// The pieces of an outfit that are still in the closet, in its order.
    func pieces(of outfit: Outfit) -> [Item] { outfit.items.compactMap(item) }

    // MARK: Diary

    /// Writes down that these pieces (or this outfit) were worn on that day.
    @discardableResult
    func wear(_ itemIDs: [Item.ID], outfit: Outfit.ID? = nil, on date: Date = Date()) -> Wear {
        let entry = Wear(day: Day.key(date), outfit: outfit, items: itemIDs)
        wears.append(entry)
        saveWears()
        return entry
    }

    func wear(_ outfit: Outfit, on date: Date = Date()) {
        wear(outfit.items, outfit: outfit.id, on: date)
    }

    func removeWear(_ id: Wear.ID) {
        wears.removeAll { $0.id == id }
        remember(.init(kind: "wears", id: id, at: Self.stamp()))
        saveWears()
    }

    func wears(on day: String) -> [Wear] { wears.filter { $0.day == day } }

    /// Liked or not liked. Diary entries never change on the server, so the entry is replaced by a
    /// new one with the same day and pieces.
    func rate(_ id: Wear.ID, _ rating: Int?) {
        guard let i = wears.firstIndex(where: { $0.id == id }), wears[i].rating != rating else { return }
        let old = wears[i]
        wears[i] = Wear(day: old.day, outfit: old.outfit, items: old.items, rating: rating)
        remember(.init(kind: "wears", id: old.id, at: Self.stamp()))
        saveWears()
    }

    // MARK: Care

    /// Washed today: the count of wears starts again.
    func markWashed(_ ids: [Item.ID], on date: Date = Date()) {
        var touched = false
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }) else { continue }
            items[i].washed = date
            items[i].updated = Self.stamp(after: items[i].updated)
            touched = true
        }
        if touched { save() }
    }

    /// Put away for the season, or brought out again.
    func setStored(_ ids: [Item.ID], _ stored: Bool) {
        var touched = false
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }), items[i].stored != stored else { continue }
            items[i].stored = stored
            items[i].updated = Self.stamp(after: items[i].updated)
            touched = true
        }
        if touched { save() }
    }

    /// Kept in the clear-out: not proposed again for a while.
    func keep(_ id: Item.ID, until date: Date) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].keepUntil = date
        items[i].updated = Self.stamp(after: items[i].updated)
        save()
    }

    /// The days each piece was worn after its last wash.
    func wearsSinceWash(_ item: Item) -> Int { Care.wearsSinceWash(item, wears: wears) }

    /// The pieces to wash now.
    var laundry: [Item] { Care.laundry(items, wears: wears) }

    // MARK: Wishes

    func wish(_ id: Wish.ID) -> Wish? { wishes.first { $0.id == id } }

    func add(_ wish: Wish) {
        wishes.append(wish)
        saveWishes()
    }

    func update(_ wish: Wish) {
        guard let i = wishes.firstIndex(where: { $0.id == wish.id }) else { return add(wish) }
        var changed = wish
        changed.updated = Self.stamp(after: wishes[i].updated)
        wishes[i] = changed
        saveWishes()
    }

    func deleteWish(_ id: Wish.ID) {
        let at = Self.stamp(after: wish(id)?.updated)
        wishes.removeAll { $0.id == id }
        remember(.init(kind: "wishes", id: id, at: at))
        saveWishes()
    }

    // MARK: Inspirations

    func inspiration(_ id: Inspiration.ID) -> Inspiration? { inspirations.first { $0.id == id } }

    /// Keeps a picture for inspiration: a copy no bigger than it needs to be, on a board or on none.
    @discardableResult
    func addInspiration(_ image: UIImage, board: String = "", note: String = "", link: String = "") -> Inspiration? {
        var look = Inspiration(photo: UUID(), board: board.trimmingCharacters(in: .whitespacesAndNewlines))
        look.note = note
        look.link = link
        guard let jpeg = Self.thumbnail(image, side: 1600).jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try jpeg.write(to: photos.appendingPathComponent(look.fileName), options: .atomic)
        } catch {
            self.error = String(localized: "Non riesco a salvare la foto: \(error.localizedDescription)")
            return nil
        }
        inspirations.append(look)
        saveInspirations()
        return look
    }

    func update(_ look: Inspiration) {
        guard let i = inspirations.firstIndex(where: { $0.id == look.id }) else { return }
        var changed = look
        changed.board = look.board.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.updated = Self.stamp(after: inspirations[i].updated)
        inspirations[i] = changed
        saveInspirations()
    }

    func deleteInspiration(_ id: Inspiration.ID) {
        guard let i = inspirations.firstIndex(where: { $0.id == id }) else { return }
        let at = Self.stamp(after: inspirations[i].updated)
        deleteFile(of: inspirations[i])
        inspirations.remove(at: i)
        remember(.init(kind: "inspirations", id: id, at: at))
        saveInspirations()
    }

    /// The picture of an inspiration, small for the grids.
    func image(of look: Inspiration, thumbnail: Bool = false) -> UIImage? {
        let key = "look-\(look.photo.uuidString)-\(thumbnail)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let file = photos.appendingPathComponent(look.fileName)
        guard let image = thumbnail ? Self.thumbnail(at: file, side: 480) : UIImage(contentsOfFile: file.path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private func deleteFile(of look: Inspiration) {
        try? FileManager.default.removeItem(at: photos.appendingPathComponent(look.fileName))
        for thumb in [true, false] { cache.removeObject(forKey: "look-\(look.photo.uuidString)-\(thumb)" as NSString) }
    }

    // MARK: Profile

    /// Changes the profile (sizes, challenges, colors) and writes it down.
    func updateProfile(_ change: (inout Profile) -> Void) {
        var next = profile
        change(&next)
        guard next != profile else { return }
        next.updated = Self.stamp(after: profile.updated)
        profile = next
        saveProfile()
    }

    /// The challenges that are over get their result written, so that it stays.
    func settleChallenges(today: Date = Date()) {
        guard let settled = Challenges.settled(profile.challenges, items: items, wears: wears, today: today) else { return }
        updateProfile { $0.challenges = settled }
    }

    /// What the diary and the profile add to the ideas of the day.
    var taste: Taste {
        Taste(dirty: Set(laundry.map(\.id)), affinity: Care.affinity(wears),
              good: Set(profile.colors?.good ?? []), avoid: Set(profile.colors?.avoid ?? []))
    }

    /// Days a piece was worn, newest first, each day once.
    func days(worn id: Item.ID) -> [String] {
        Array(Set(wears.filter { $0.items.contains(id) }.map(\.day))).sorted(by: >)
    }

    func days(wornOutfit id: Outfit.ID) -> [String] {
        Array(Set(wears.filter { $0.outfit == id }.map(\.day))).sorted(by: >)
    }

    /// The last day each piece was worn, for the suggestions.
    var lastWorn: [Item.ID: String] {
        var last: [Item.ID: String] = [:]
        for entry in wears {
            for id in entry.items where (last[id] ?? "") < entry.day { last[id] = entry.day }
        }
        return last
    }

    // MARK: Files

    private func load() {
        items = read([Item].self, from: file, what: String(localized: "L'armadio salvato")) ?? []
        outfits = read([Outfit].self, from: outfitsFile, what: String(localized: "Gli outfit salvati")) ?? []
        wears = read([Wear].self, from: wearsFile, what: String(localized: "Il diario salvato")) ?? []
        wishes = read([Wish].self, from: wishesFile, what: String(localized: "La lista di cose da comprare")) ?? []
        inspirations = read([Inspiration].self, from: inspirationsFile, what: String(localized: "Le ispirazioni salvate")) ?? []
        profile = read(Profile.self, from: profileFile, what: String(localized: "Il profilo salvato")) ?? Profile()
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL, what: String) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Self.decoder.decode(type, from: Data(contentsOf: url))
        } catch {
            // Keep the unreadable file aside instead of writing over it on the next save.
            let base = url.deletingPathExtension().lastPathComponent
            let aside = root.appendingPathComponent("\(base)-illeggibile-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            self.error = String(localized: "\(what) non si leggeva: l'ho messo da parte in \(aside.lastPathComponent).")
            return nil
        }
    }

    /// Dates as ISO 8601, with or without fractional seconds (the web site and the server may add them).
    nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { from in
            let container = try from.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = isoDate(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        return decoder
    }

    nonisolated static func isoDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    /// Dates as ISO 8601 with milliseconds, on disk and to the server. Whole seconds are not enough:
    /// the copies on the devices and on the server are told apart by these stamps, and two changes
    /// in the same second would look the same age (the newer one was dropped).
    nonisolated static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, to in
            var container = to.singleValueContainer()
            try container.encode(isoString(date))
        }
        return encoder
    }

    /// "2026-11-19T10:00:00.345Z": written from the whole milliseconds, so it reads back to the same
    /// stamp (the formatter alone may write .344 for a .345 it holds as 0.34499…).
    nonisolated static func isoString(_ date: Date) -> String {
        let ms = date.ms
        let seconds = ms >= 0 ? ms / 1000 : (ms - 999) / 1000
        let base = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
        let fraction = String(ms - seconds * 1000)
        return String(base.dropLast()) + "." + String(repeating: "0", count: 3 - fraction.count) + fraction + "Z"
    }

    /// The stamp of a change made here: now, to the millisecond, and always after the copy it
    /// replaces, even one made in the same millisecond or by a device whose clock is ahead.
    nonisolated static func stamp(after previous: Date? = nil) -> Date {
        Date(ms: max(Date().ms, (previous?.ms ?? 0) + 1))
    }

    private func save() {
        write(items, to: file)
        changed()
    }

    private func saveOutfits() {
        write(outfits, to: outfitsFile)
        changed()
    }

    private func saveWears() {
        write(wears, to: wearsFile)
        changed()
    }

    private func saveWishes() {
        write(wishes, to: wishesFile)
        changed()
    }

    private func saveInspirations() {
        write(inspirations, to: inspirationsFile)
        changed()
    }

    private func saveProfile() {
        write(profile, to: profileFile)
        changed()
    }

    private func changed() {
        if !applyingRemote { onLocalChange?() }
    }

    // MARK: Sync

    private struct SyncState: Codable {
        var deletes: [Tombstone] = []
        var photos: [String] = []
    }

    private func remember(_ tombstone: Tombstone) {
        guard !applyingRemote else { return }
        pendingDeletes.append(tombstone)
        // Old ones the server never got (no server, for months) are dropped.
        if pendingDeletes.count > 2000 { pendingDeletes.removeFirst(pendingDeletes.count - 2000) }
        saveSync()
    }

    func clearPendingDeletes(_ sent: [Tombstone]) {
        let gone = Set(sent)
        pendingDeletes.removeAll { gone.contains($0) }
        saveSync()
    }

    private func loadSync() {
        guard let data = try? Data(contentsOf: syncFile), let state = try? Self.decoder.decode(SyncState.self, from: data) else { return }
        pendingDeletes = state.deletes
        pendingPhotos = Set(state.photos)
    }

    private func saveSync() {
        try? Self.encoder.encode(SyncState(deletes: pendingDeletes, photos: Array(pendingPhotos))).write(to: syncFile, options: .atomic)
    }

    /// Records from the server: newer ones replace these, deletions are carried out. No tombstones
    /// and no new sync come out of this.
    func applyRemote(items remoteItems: [Item], outfits remoteOutfits: [Outfit], wears remoteWears: [Wear],
                     wishes remoteWishes: [Wish] = [], inspirations remoteLooks: [Inspiration] = [],
                     profile remoteProfile: Profile? = nil, deleted: [Tombstone]) {
        applyingRemote = true
        defer { applyingRemote = false }
        var touchedItems = false, touchedOutfits = false, touchedWears = false, touchedWishes = false, touchedLooks = false
        for gone in deleted {
            switch gone.kind {
            case "items":
                if let i = items.firstIndex(where: { $0.id == gone.id }), items[i].updated.ms <= gone.at.ms {
                    for photo in items[i].photos { deleteFiles(of: photo) }
                    items.remove(at: i)
                    touchedItems = true
                }
            case "outfits":
                if let i = outfits.firstIndex(where: { $0.id == gone.id }), outfits[i].updated.ms <= gone.at.ms {
                    outfits.remove(at: i)
                    touchedOutfits = true
                }
            case "wears":
                if let i = wears.firstIndex(where: { $0.id == gone.id }) {
                    wears.remove(at: i)
                    touchedWears = true
                }
            case "wishes":
                if let i = wishes.firstIndex(where: { $0.id == gone.id }), wishes[i].updated.ms <= gone.at.ms {
                    wishes.remove(at: i)
                    touchedWishes = true
                }
            case "inspirations":
                if let i = inspirations.firstIndex(where: { $0.id == gone.id }), inspirations[i].updated.ms <= gone.at.ms {
                    deleteFile(of: inspirations[i])
                    inspirations.remove(at: i)
                    touchedLooks = true
                }
            default: break
            }
        }
        for item in remoteItems {
            if let i = items.firstIndex(where: { $0.id == item.id }) {
                guard item.updated.ms > items[i].updated.ms else { continue }
                let kept = Set(item.photos.map(\.id))
                for photo in items[i].photos where !kept.contains(photo.id) { deleteFiles(of: photo) }
                for photo in item.photos { invalidate(photo) }
                items[i] = item
            } else {
                items.append(item)
            }
            touchedItems = true
        }
        for outfit in remoteOutfits {
            if let i = outfits.firstIndex(where: { $0.id == outfit.id }) {
                guard outfit.updated.ms > outfits[i].updated.ms else { continue }
                outfits[i] = outfit
            } else {
                outfits.append(outfit)
            }
            touchedOutfits = true
        }
        for wear in remoteWears where !wears.contains(where: { $0.id == wear.id }) {
            wears.append(wear)
            touchedWears = true
        }
        for wish in remoteWishes {
            if let i = wishes.firstIndex(where: { $0.id == wish.id }) {
                guard wish.updated.ms > wishes[i].updated.ms else { continue }
                wishes[i] = wish
            } else {
                wishes.append(wish)
            }
            touchedWishes = true
        }
        for look in remoteLooks {
            if let i = inspirations.firstIndex(where: { $0.id == look.id }) {
                guard look.updated.ms > inspirations[i].updated.ms else { continue }
                inspirations[i] = look
            } else {
                inspirations.append(look)
            }
            touchedLooks = true
        }
        if touchedItems { save() }
        if touchedOutfits { saveOutfits() }
        if touchedWears { saveWears() }
        if touchedWishes { saveWishes() }
        if touchedLooks { saveInspirations() }
        if let remoteProfile, remoteProfile.updated.ms > profile.updated.ms {
            profile = remoteProfile
            saveProfile()
        }
    }

    /// The photo files the pieces use (<id>.jpg always, <id>.png when cut out) and, when asked,
    /// the pictures kept for inspiration (a server before 0.13 does not know them).
    func photoFileNames(inspirations withLooks: Bool = true) -> [String] {
        let pieces = items.flatMap(\.photos).flatMap { photo -> [String] in
            let base = photo.id.uuidString
            return photo.hasCutout ? [base + ".jpg", base + ".png"] : [base + ".jpg"]
        }
        return withLooks ? pieces + inspirations.map(\.fileName) : pieces
    }

    private func photoFile(_ name: String) -> URL { photos.appendingPathComponent(name) }

    func hasPhotoFile(_ name: String) -> Bool { FileManager.default.fileExists(atPath: photoFile(name).path) }

    func photoData(_ name: String) -> Data? { try? Data(contentsOf: photoFile(name)) }

    func storePhotoFile(_ name: String, _ data: Data) {
        try? data.write(to: photoFile(name), options: .atomic)
        cache.removeAllObjects()
    }

    func photoUploaded(_ name: String) {
        guard pendingPhotos.remove(name) != nil else { return }
        saveSync()
    }


    private func write<T: Encodable>(_ value: T, to url: URL) {
        do {
            let encoder = Self.encoder
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(value).write(to: url, options: .atomic)
        } catch {
            self.error = String(localized: "Non riesco a salvare l'armadio: \(error.localizedDescription)")
        }
    }

    // MARK: Photos

    /// Writes a processed photo to disk and returns it, to put in an item.
    func store(_ processed: ProcessedPhoto) -> Photo? {
        let photo = Photo(hasCutout: processed.cutout != nil)
        do {
            guard let jpeg = processed.original.jpegData(compressionQuality: 0.85) else { return nil }
            try jpeg.write(to: url(of: photo, cutout: false), options: .atomic)
            if let cutout = processed.cutout, let png = cutout.pngData() {
                try png.write(to: url(of: photo, cutout: true), options: .atomic)
            }
            return photo
        } catch {
            self.error = String(localized: "Non riesco a salvare la foto: \(error.localizedDescription)")
            deleteFiles(of: photo)
            return nil
        }
    }

    /// Adds a cut-out to a photo that has none yet (made later with Remove background).
    func storeCutout(_ image: UIImage, for photo: Photo) -> Photo? {
        guard let png = image.pngData() else { return nil }
        do {
            try png.write(to: url(of: photo, cutout: true), options: .atomic)
            invalidate(photo)
            pendingPhotos.insert(photo.id.uuidString + ".png")
            saveSync()
            var changed = photo
            changed.hasCutout = true
            changed.showCutout = true
            return changed
        } catch {
            self.error = String(localized: "Non riesco a salvare la foto: \(error.localizedDescription)")
            return nil
        }
    }

    /// The photo as shown: without background when it has one and should show it.
    func image(of photo: Photo, thumbnail: Bool = false) -> UIImage? {
        let cutout = photo.usesCutout
        let key = "\(photo.id.uuidString)-\(cutout)-\(thumbnail)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let file = url(of: photo, cutout: cutout)
        guard let image = thumbnail ? Self.thumbnail(at: file, side: 480) : UIImage(contentsOfFile: file.path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// The photo as it was taken, for redoing the cut-out.
    func original(of photo: Photo) -> UIImage? {
        UIImage(contentsOfFile: url(of: photo, cutout: false).path)
    }

    /// Files of photos that were stored but never made it into an item (an import that was cancelled).
    func discard(_ photos: [Photo]) {
        for photo in photos { deleteFiles(of: photo) }
    }

    /// Bytes used by the closet's folder.
    func diskUsage() -> Int64 {
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: Set(keys)).fileSize) ?? 0)
        }
        return total
    }

    var photoCount: Int { items.reduce(0) { $0 + $1.photos.count } }

    private func url(of photo: Photo, cutout: Bool) -> URL {
        photos.appendingPathComponent(photo.id.uuidString + (cutout ? ".png" : ".jpg"))
    }

    private func deleteFiles(of photo: Photo) {
        try? FileManager.default.removeItem(at: url(of: photo, cutout: false))
        try? FileManager.default.removeItem(at: url(of: photo, cutout: true))
        invalidate(photo)
    }

    private func invalidate(_ photo: Photo) {
        for cutout in [true, false] {
            for thumb in [true, false] {
                cache.removeObject(forKey: "\(photo.id.uuidString)-\(cutout)-\(thumb)" as NSString)
            }
        }
    }

    /// A small copy of the picture in a file, decoded straight at that size: the grids scroll
    /// without opening every photo in full.
    static func thumbnail(at url: URL, side: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return UIImage(contentsOfFile: url.path).map { thumbnail($0, side: side) } }
        return UIImage(cgImage: small)
    }

    static func thumbnail(_ image: UIImage, side: CGFloat) -> UIImage {
        let scale = min(1, side / max(image.size.width, image.size.height, 1))
        guard scale < 1 else { return image }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

extension Date {
    /// Whole milliseconds since 1970: what a date keeps on its way to the server and back, and the
    /// precision the copies of a record are compared at.
    var ms: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }

    init(ms: Int64) {
        self.init(timeIntervalSince1970: TimeInterval(ms) / 1000)
    }
}
