import Photos

@Observable
@MainActor
final class DuplicateGroupSifterViewModel {
    let groups: [PhotoGroup]
    private(set) var currentIndex: Int = 0
    private(set) var mergedGroupIDs: Set<UUID> = []
    private(set) var isCommitting: Bool = false
    private(set) var deletedCount: Int = 0
    private(set) var deletedBytes: Int64 = 0
    private(set) var commitOutcome: DeletionOutcome?

    var currentGroup: PhotoGroup? {
        currentIndex < groups.count ? groups[currentIndex] : nil
    }

    var isComplete: Bool { currentIndex >= groups.count }

    var progress: Double {
        groups.isEmpty ? 1.0 : Double(currentIndex) / Double(groups.count)
    }

    var mergedCount: Int { mergedGroupIDs.count }

    init(groups: [PhotoGroup]) {
        self.groups = groups
    }

    func swipeMerge() {
        guard let g = currentGroup else { return }
        mergedGroupIDs.insert(g.id)
        currentIndex += 1
    }

    func swipeKeepAll() {
        guard let g = currentGroup else { return }
        mergedGroupIDs.remove(g.id)
        currentIndex += 1
    }

    var nextGroup: PhotoGroup? {
        currentIndex + 1 < groups.count ? groups[currentIndex + 1] : nil
    }

    var needsRetry: Bool {
        switch commitOutcome {
        case .cancelledByUser, .failed: true
        default: false
        }
    }

    /// One iOS delete prompt for every merged group, not one per group.
    func commitDecisions() async {
        isCommitting = true
        defer { isCommitting = false }
        let toDelete = groups
            .filter { mergedGroupIDs.contains($0.id) }
            .flatMap(assetsToDelete(in:))
        guard !toDelete.isEmpty else {
            deletedCount = 0
            deletedBytes = 0
            commitOutcome = .nothingToDelete
            return
        }
        let bytes = toDelete.reduce(Int64(0)) { $0 + (fileSize(for: $1) ?? 0) }
        do {
            try await PhotoLibraryService.shared.deleteAssets(toDelete)
            deletedCount = toDelete.count
            deletedBytes = bytes
            commitOutcome = .committed
        } catch {
            let ns = error as NSError
            if (error as? PHPhotosError)?.code == .userCancelled || ns.code == NSUserCancelledError {
                commitOutcome = .cancelledByUser
            } else {
                commitOutcome = .failed(error.localizedDescription)
            }
        }
    }

    /// Back to the first group with the choices kept, after a cancelled or
    /// failed delete.
    func reviewAgain() {
        commitOutcome = nil
        currentIndex = 0
    }

    func assetsToDelete(in group: PhotoGroup) -> [PHAsset] {
        guard let best = bestAsset(in: group) else { return [] }
        return group.assets.filter { $0.localIdentifier != best.localIdentifier }
    }

    private func bestAsset(in group: PhotoGroup) -> PHAsset? {
        group.assets.max(by: {
            let sA = fileSize(for: $0) ?? 0
            let sB = fileSize(for: $1) ?? 0
            if sA != sB { return sA < sB }
            return ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast)
        })
    }

    private func fileSize(for asset: PHAsset) -> Int64? {
        let types: Set<PHAssetResourceType> = [.photo, .fullSizePhoto, .alternatePhoto, .adjustmentBasePhoto]
        return PHAssetResource.assetResources(for: asset)
            .first(where: { types.contains($0.type) })?
            .value(forKey: "fileSize") as? Int64
    }
}
