import PDFKit
import UIKit
import XCTest
@testable import ScanApp

@MainActor
final class StorageTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() async throws {
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func makeStore() -> ScanStore {
        ScanStore(root: tempRoot.appendingPathComponent("Scans"), exportRoot: tempRoot.appendingPathComponent("Docs"))
    }

    private func smallJPEG(_ shade: CGFloat = 0.5) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 84))
        return renderer.jpegData(withCompressionQuality: 0.5) { ctx in
            UIColor(white: shade, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 84))
        }
    }

    func testCreateAppendRenameDelete() throws {
        let store = makeStore()
        let doc = store.createDocument(now: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(doc.name.hasPrefix("Scan "))
        XCTAssertEqual(try store.appendPage(jpeg: smallJPEG(), to: doc.id), 1)
        XCTAssertEqual(try store.appendPage(jpeg: smallJPEG(), to: doc.id), 2)

        // Opnieuw inladen vanaf schijf.
        let reloaded = makeStore()
        XCTAssertEqual(reloaded.document(doc.id)?.pages.count, 2)

        store.rename(doc.id, to: "Factuur / december")
        XCTAssertEqual(store.document(doc.id)?.name, "Factuur / december")
        XCTAssertEqual(store.pdfURL(doc.id)?.lastPathComponent, "Factuur - december.pdf")

        store.deletePages(at: IndexSet(integer: 0), of: doc.id)
        XCTAssertEqual(store.document(doc.id)?.pages.count, 1)

        store.delete(doc.id)
        XCTAssertNil(store.document(doc.id))
    }

    func testNamesAreUnique() {
        let store = makeStore()
        let date = Date(timeIntervalSince1970: 1_000_000)
        let a = store.createDocument(now: date)
        let b = store.createDocument(now: date)
        XCTAssertNotEqual(a.name, b.name)
        XCTAssertTrue(b.name.hasSuffix("(2)"))
    }

    func testEmptyDocumentIsRemoved() {
        let store = makeStore()
        let doc = store.createDocument()
        store.removeIfEmpty(doc.id)
        XCTAssertNil(store.document(doc.id))
    }

    func testSharingImagesHasReadableNames() throws {
        let store = makeStore()
        let doc = store.createDocument()
        try store.appendPage(jpeg: smallJPEG(), to: doc.id)
        try store.appendPage(jpeg: smallJPEG(), to: doc.id)
        let urls = store.prepareImagesForSharing(doc.id)
        XCTAssertEqual(urls.count, 2)
        XCTAssertTrue(urls[0].lastPathComponent.hasSuffix("pagina 001.jpg"))
    }

    /// Geen paginalimiet: 1000 pagina's moeten zonder problemen in één pdf passen.
    func testThousandPagePDF() throws {
        let folder = tempRoot.appendingPathComponent("pages")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let jpeg = smallJPEG(0.3)
        var urls: [URL] = []
        for i in 0..<1000 {
            let url = folder.appendingPathComponent("p\(i).jpg")
            try jpeg.write(to: url)
            urls.append(url)
        }
        let pdf = tempRoot.appendingPathComponent("groot.pdf")
        try PDFExporter.write(pages: urls, to: pdf, title: "Test")
        XCTAssertEqual(PDFDocument(url: pdf)?.pageCount, 1000)
    }

    func testPDFIsBuiltThroughStore() async throws {
        let store = makeStore()
        let doc = store.createDocument()
        try store.appendPage(jpeg: smallJPEG(), to: doc.id)
        let url: URL? = await withCheckedContinuation { cont in
            store.ensurePDF(doc.id) { cont.resume(returning: $0) }
        }
        XCTAssertNotNil(url)
        if let url { XCTAssertEqual(PDFDocument(url: url)?.pageCount, 1) }
    }
}
