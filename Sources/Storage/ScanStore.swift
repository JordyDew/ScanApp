import Foundation

struct ScanDocument: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var created: Date
    /// Bestandsnamen van de pagina's, in volgorde.
    var pages: [String]
}

/// Bewaart scans. Elke pagina gaat meteen als JPEG naar de schijf; er is dus geen paginalimiet.
/// Pagina's staan in Application Support (onzichtbaar). De pdf's staan in Documenten,
/// zichtbaar in de app Bestanden onder "Op mijn iPhone > ScanApp".
@MainActor
final class ScanStore: ObservableObject {
    @Published private(set) var documents: [ScanDocument] = []
    @Published private(set) var buildingPDF: Set<UUID> = []

    nonisolated let root: URL
    nonisolated let exportRoot: URL
    private let pdfQueue = DispatchQueue(label: "scanapp.pdf")
    private var pdfWaiters: [UUID: [(URL?) -> Void]] = [:]
    private var pdfDirty: Set<UUID> = []

    init(root: URL? = nil, exportRoot: URL? = nil) {
        let fm = FileManager.default
        self.root = root ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Scans", isDirectory: true)
        self.exportRoot = exportRoot ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? fm.createDirectory(at: self.root, withIntermediateDirectories: true)
        try? fm.createDirectory(at: self.exportRoot, withIntermediateDirectories: true)
        load()
    }

    // MARK: Lezen

    func load() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        documents = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")) else { return nil }
            return try? decoder.decode(ScanDocument.self, from: data)
        }.sorted { $0.created > $1.created }
    }

    func document(_ id: UUID) -> ScanDocument? {
        documents.first { $0.id == id }
    }

    nonisolated func folder(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func pageURLs(_ id: UUID) -> [URL] {
        guard let doc = document(id) else { return [] }
        let folder = folder(for: id)
        return doc.pages.map { folder.appendingPathComponent($0) }
    }

    func pdfURL(_ id: UUID) -> URL? {
        guard let doc = document(id) else { return nil }
        return exportRoot.appendingPathComponent(Self.fileName(for: doc.name) + ".pdf")
    }

    // MARK: Schrijven

    func createDocument(now: Date = Date()) -> ScanDocument {
        let doc = ScanDocument(id: UUID(), name: uniqueName(Self.defaultName(for: now)), created: now, pages: [])
        try? FileManager.default.createDirectory(at: folder(for: doc.id), withIntermediateDirectories: true)
        documents.insert(doc, at: 0)
        save(doc)
        return doc
    }

    /// Voegt een pagina toe. Geeft het nieuwe aantal pagina's terug.
    @discardableResult
    func appendPage(jpeg: Data, to id: UUID) throws -> Int {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return 0 }
        let fileName = "page-\(UUID().uuidString).jpg"
        try jpeg.write(to: folder(for: id).appendingPathComponent(fileName), options: .atomic)
        documents[index].pages.append(fileName)
        save(documents[index])
        pdfDirty.insert(id)
        return documents[index].pages.count
    }

    func deletePages(at offsets: IndexSet, of id: UUID) {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        let folder = folder(for: id)
        for i in offsets.sorted(by: >) where i < documents[index].pages.count {
            let name = documents[index].pages.remove(at: i)
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        save(documents[index])
        rebuildPDF(id)
    }

    func rename(_ id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = documents.firstIndex(where: { $0.id == id }),
              documents[index].name != trimmed else { return }
        let oldPDF = pdfURL(id)
        documents[index].name = uniqueName(trimmed, excluding: id)
        save(documents[index])
        if let oldPDF, let newPDF = pdfURL(id), FileManager.default.fileExists(atPath: oldPDF.path) {
            try? FileManager.default.moveItem(at: oldPDF, to: newPDF)
        }
    }

    func delete(_ id: UUID) {
        if let pdf = pdfURL(id) { try? FileManager.default.removeItem(at: pdf) }
        try? FileManager.default.removeItem(at: folder(for: id))
        documents.removeAll { $0.id == id }
    }

    /// Verwijdert een scan zonder pagina's (bijvoorbeeld als je meteen op Klaar tikt).
    func removeIfEmpty(_ id: UUID) {
        if let doc = document(id), doc.pages.isEmpty { delete(id) }
    }

    // MARK: Pdf

    /// Maakt de pdf (opnieuw) op de achtergrond. `completion` krijgt de URL, of nil bij een fout.
    func rebuildPDF(_ id: UUID, completion: ((URL?) -> Void)? = nil) {
        if let completion { pdfWaiters[id, default: []].append(completion) }
        guard let doc = document(id), !doc.pages.isEmpty, let destination = pdfURL(id) else {
            if let pdf = pdfURL(id) { try? FileManager.default.removeItem(at: pdf) }
            finishPDF(id, url: nil)
            return
        }
        pdfDirty.remove(id)
        buildingPDF.insert(id)
        let pages = pageURLs(id)
        let title = doc.name
        pdfQueue.async {
            let ok = (try? PDFExporter.write(pages: pages, to: destination, title: title)) != nil
            Task { @MainActor in
                self.finishPDF(id, url: ok ? destination : nil)
            }
        }
    }

    /// Geeft de pdf terug; maakt hem eerst als hij ontbreekt of verouderd is.
    func ensurePDF(_ id: UUID, completion: @escaping (URL?) -> Void) {
        if let url = pdfURL(id), !pdfDirty.contains(id), !buildingPDF.contains(id),
           FileManager.default.fileExists(atPath: url.path) {
            completion(url)
        } else if buildingPDF.contains(id) {
            pdfWaiters[id, default: []].append(completion)
        } else {
            rebuildPDF(id, completion: completion)
        }
    }

    private func finishPDF(_ id: UUID, url: URL?) {
        buildingPDF.remove(id)
        let waiters = pdfWaiters.removeValue(forKey: id) ?? []
        waiters.forEach { $0(url) }
    }

    // MARK: Afbeeldingen delen

    /// Zet de pagina's klaar als losse JPEG's met een leesbare naam, in een tijdelijke map.
    /// Gebruikt harde koppelingen, zodat er geen extra opslagruimte nodig is.
    func prepareImagesForSharing(_ id: UUID) -> [URL] {
        guard let doc = document(id) else { return [] }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("Delen-\(id.uuidString)", isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = Self.fileName(for: doc.name)
        let digits = max(3, String(doc.pages.count).count)
        return pageURLs(id).enumerated().compactMap { i, src in
            let number = String(format: "%0\(digits)d", i + 1)
            let dst = dir.appendingPathComponent("\(base) - pagina \(number).jpg")
            if (try? fm.linkItem(at: src, to: dst)) == nil {
                guard (try? fm.copyItem(at: src, to: dst)) != nil else { return nil }
            }
            return dst
        }
    }

    // MARK: Hulpfuncties

    private func save(_ doc: ScanDocument) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(doc) else { return }
        try? data.write(to: folder(for: doc.id).appendingPathComponent("manifest.json"), options: .atomic)
    }

    private func uniqueName(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(documents.filter { $0.id != id }.map { Self.fileName(for: $0.name).lowercased() })
        var candidate = base
        var n = 2
        while taken.contains(Self.fileName(for: candidate).lowercased()) {
            candidate = "\(base) (\(n))"
            n += 1
        }
        return candidate
    }

    nonisolated static func defaultName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_BE")
        f.dateFormat = "yyyy-MM-dd HH'u'mm"
        return "Scan \(f.string(from: date))"
    }

    /// Maakt een naam veilig als bestandsnaam.
    nonisolated static func fileName(for name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Scan" : cleaned
    }
}
