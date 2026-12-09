import BridgyCore
import XCTest

final class HistoryStoreTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bridgy-history-\(UUID().uuidString)")
            .appendingPathComponent("history.jsonl")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    private func entry(_ seconds: TimeInterval, result: String = "ok") -> HistoryEntry {
        HistoryEntry(date: Date(timeIntervalSince1970: seconds), kind: .sign, origin: "https://demo.easyinvoice.vn",
                     certificateSerial: "AB01", certificateSubject: "Cong ty A", digests: ["00ff"], result: result,
                     message: nil)
    }

    func testEmptyWhenNothingRecorded() {
        XCTAssertEqual(HistoryStore(fileURL: url).entries(), [])
    }

    func testEntriesComeBackNewestFirstAcrossInstances() {
        let store = HistoryStore(fileURL: url)
        store.record(entry(100))
        store.record(entry(200, result: "user_cancelled"))
        XCTAssertEqual(HistoryStore(fileURL: url).entries(), [entry(200, result: "user_cancelled"), entry(100)])
    }

    func testCorruptLinesAreSkipped() throws {
        let store = HistoryStore(fileURL: url)
        store.record(entry(100))
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
        handle.write(Data("{ this is not json\n".utf8))
        handle.closeFile()
        store.record(entry(300))
        XCTAssertEqual(store.entries(), [entry(300), entry(100)])
    }

    func testFileIsReadableByOwnerOnly() throws {
        HistoryStore(fileURL: url).record(entry(100))
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }

    func testRecordingAnnouncesTheChange() {
        let store = HistoryStore(fileURL: url)
        let announced = expectation(forNotification: HistoryStore.didChange, object: store)
        store.record(entry(100))
        wait(for: [announced], timeout: 2)
    }
}
