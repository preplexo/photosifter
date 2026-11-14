import XCTest
import Photos
@testable import PhotoSifter

/// Forever (Sweep) must take in groups the scan finds after the session started.
@MainActor
final class SweepSifterViewModelTests: XCTestCase {

    private func twoGroups() throws -> (PhotoGroup, PhotoGroup) {
        let assets = try requirePhotoAssets(minimum: 4)
        return (
            PhotoGroup(id: UUID(), assets: Array(assets[0..<2])),
            PhotoGroup(id: UUID(), assets: Array(assets[2..<4]))
        )
    }

    func testAppendGroups_addsNewGroupToTheEndOfTheQueue() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])

        vm.appendGroups([first, second])

        XCTAssertEqual(vm.queue.map(\.localIdentifier), (first.assets + second.assets).map(\.localIdentifier))
        XCTAssertEqual(vm.groupID(for: second.assets[0]), second.id)
        XCTAssertEqual(vm.currentIndex, 0, "Appending must not move the cursor mid-queue")
    }

    func testAppendGroups_ignoresGroupsAlreadySeen() throws {
        let (first, _) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])

        vm.appendGroups([first])
        vm.appendGroups([first])

        XCTAssertEqual(vm.queue.count, first.assets.count)
    }

    func testAppendGroups_afterQueueRanOut_resumesOnFirstNewPhoto() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])
        vm.swipeRight()
        vm.swipeLeft()
        XCTAssertTrue(vm.isQueueExhausted)

        vm.appendGroups([second])

        XCTAssertFalse(vm.isQueueExhausted)
        XCTAssertEqual(vm.currentAsset?.localIdentifier, second.assets[0].localIdentifier)
        XCTAssertEqual(vm.pendingDeleteCount, 1, "Earlier decisions stay pending")
    }

    func testAppendGroups_skipsPhotosAlreadyInTheQueue() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])
        let overlapping = PhotoGroup(id: UUID(), assets: [first.assets[0]] + second.assets)

        vm.appendGroups([overlapping])

        XCTAssertEqual(vm.queue.count, 4)
        XCTAssertEqual(vm.groupID(for: first.assets[0]), first.id)
    }

    func testDropAssets_removesGroupFlickedElsewhereAndKeepsCursorOnSamePhoto() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first, second])
        vm.swipeRight()
        vm.swipeLeft()
        XCTAssertEqual(vm.currentAsset?.localIdentifier, second.assets[0].localIdentifier)

        vm.dropAssets(notIn: Set(second.assets.map(\.localIdentifier)))

        XCTAssertEqual(vm.queue.map(\.localIdentifier), second.assets.map(\.localIdentifier))
        XCTAssertEqual(vm.currentAsset?.localIdentifier, second.assets[0].localIdentifier)
        XCTAssertFalse(vm.hasPendingDecisions, "Decisions on dropped photos must not be applied")
    }

    func testDropAssets_currentPhotoGone_movesToNextRemainingPhoto() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first, second])

        vm.dropAssets(notIn: Set(second.assets.map(\.localIdentifier)))

        XCTAssertEqual(vm.currentIndex, 0)
        XCTAssertEqual(vm.currentAsset?.localIdentifier, second.assets[0].localIdentifier)
    }

    func testRestoreDecisions_appliesToQueueAndMovesCursorPastDecided() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first, second])

        vm.restoreDecisions([
            first.assets[0].localIdentifier: .delete,
            first.assets[1].localIdentifier: .keep,
        ])

        XCTAssertEqual(vm.pendingDeleteCount, 1)
        XCTAssertEqual(vm.pendingKeepCount, 1)
        XCTAssertEqual(vm.currentAsset?.localIdentifier, second.assets[0].localIdentifier)
    }

    func testRestoreDecisions_waitsForPhotosThatJoinLater() throws {
        let (first, second) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [])
        let laterID = second.assets[1].localIdentifier

        vm.restoreDecisions([laterID: .delete])
        XCTAssertFalse(vm.hasPendingDecisions, "Not in the queue yet, so nothing to apply")
        XCTAssertEqual(vm.unappliedDecisions, [laterID: .delete], "Still saved while waiting")

        vm.appendGroups([first])
        XCTAssertEqual(vm.unappliedDecisions, [laterID: .delete])

        vm.appendGroups([second])
        XCTAssertEqual(vm.decisions, [laterID: .delete])
        XCTAssertEqual(vm.currentAsset?.localIdentifier, first.assets[0].localIdentifier)
    }

    func testRestoreDecisions_runsOnlyOnce() throws {
        let (first, _) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])
        let id = first.assets[0].localIdentifier

        vm.restoreDecisions([id: .delete])
        vm.jumpTo(asset: first.assets[0])
        vm.restoreDecisions([id: .delete])

        XCTAssertNil(vm.decisions[id], "A second restore must not undo the user's change")
    }

    func testUnappliedDecisions_followsSwipesAndUndo() throws {
        let (first, _) = try twoGroups()
        let vm = SweepSifterViewModel(groups: [first])

        vm.swipeLeft()
        XCTAssertEqual(vm.unappliedDecisions, [first.assets[0].localIdentifier: .delete])

        vm.undo()
        XCTAssertTrue(vm.unappliedDecisions.isEmpty)
    }
}
