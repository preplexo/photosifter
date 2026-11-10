import XCTest
@testable import PhotoSifter

final class CompletedBatchStoreTests: XCTestCase {
    private var tempURL: URL!
    private var store: CompletedBatchStore!

    override func setUp() async throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        store = CompletedBatchStore(fileURL: tempURL)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    func testLoadAll_emptyFileReturnsEmpty() async {
        let all = await store.loadAll()
        XCTAssertTrue(all.isEmpty)
    }

    func testAppend_persistsAndLoadsBack() async {
        let batch = makeBatch(deleted: 3, bytes: 1024)
        await store.append(batch)

        let fresh = CompletedBatchStore(fileURL: tempURL)
        let loaded = await fresh.loadAll()

        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, batch.id)
        XCTAssertEqual(loaded[0].deletedCount, 3)
        XCTAssertEqual(loaded[0].savedBytes, 1024)
    }

    func testAppend_prependsNewestFirst() async {
        let first  = makeBatch(deleted: 1, bytes: 100)
        let second = makeBatch(deleted: 2, bytes: 200)
        await store.append(first)
        await store.append(second)

        let loaded = await store.loadAll()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].id, second.id, "Most recently appended should be at index 0")
        XCTAssertEqual(loaded[1].id, first.id)
    }

    func testVideoBatchSurvivesReload() async {
        await store.append(.videos(compressed: 3, deleted: 2, kept: 4, savedBytes: 900))
        let fresh = CompletedBatchStore(fileURL: tempURL)
        let loaded = await fresh.loadAll()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.kind, .videos)
        XCTAssertEqual(loaded.first?.compressedCount, 3)
        XCTAssertEqual(loaded.first?.deletedCount, 2)
        XCTAssertEqual(loaded.first?.photoCount, 9)
        XCTAssertEqual(loaded.first?.savedBytes, 900)
        XCTAssertEqual(loaded.first?.isRevisitable, false)
    }

    func testBatchSavedBeforeVideosStillLoads() throws {
        let legacy = """
        [{"id":"\(UUID().uuidString)","photoCount":4,"deletedCount":2,"savedBytes":10,
          "completedAt":0,"previewAssetIdentifiers":[]}]
        """
        let loaded = try JSONDecoder().decode([CompletedBatch].self, from: Data(legacy.utf8))
        XCTAssertEqual(loaded.first?.deletedCount, 2)
        XCTAssertNil(loaded.first?.kind)
        XCTAssertEqual(loaded.first?.isVideoBatch, false)
    }

    // MARK: - Helpers

    private func makeBatch(deleted: Int, bytes: Int64) -> CompletedBatch {
        CompletedBatch(
            id: UUID(),
            photoCount: deleted + 2,
            deletedCount: deleted,
            savedBytes: bytes,
            completedAt: Date(),
            captureDate: nil,
            previewAssetIdentifiers: []
        )
    }
}
