import SwiftUI
import Photos
import PostHog

struct DuplicateGroupSifterView: View {
    @Environment(LibraryViewModel.self) private var libraryVM
    @Environment(AppNavigator.self) private var navigator
    @State private var vm: DuplicateGroupSifterViewModel
    @State private var isDone = false
    @State private var currentAssetIndex = 0
    @State private var dragProgress: Double = 0
    @State private var imageCache = ImagePreloadCache()

    private enum BadgeText {
        static let merge = String(localized: "MERGE")
        static let keepAll = String(localized: "KEEP ALL")
    }

    init(groups: [PhotoGroup]) {
        _vm = State(initialValue: DuplicateGroupSifterViewModel(groups: groups))
    }

    var body: some View {
        ZStack {
            AmbientBackdrop(asset: currentAsset)
            if isDone {
                summaryContent
            } else if vm.isCommitting {
                committingContent
            } else if vm.needsRetry {
                retryContent
            } else if !vm.isComplete {
                mainContent
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sideMenuToolbar(locked: vm.isCommitting)
        .onChange(of: vm.isComplete) { _, complete in
            guard complete else { return }
            Task { await commit() }
        }
        .onChange(of: vm.currentIndex) { _, _ in
            currentAssetIndex = 0
            dragProgress = 0
            preloadImages()
        }
        .task { preloadImages() }
    }

    private var navigationTitle: String {
        guard !vm.isComplete else { return String(localized: "Exact Duplicates") }
        return String(localized: "\(vm.currentIndex + 1) of \(vm.groups.count)")
    }

    private var currentAsset: PHAsset? {
        guard let group = vm.currentGroup, currentAssetIndex < group.assets.count else { return nil }
        return group.assets[currentAssetIndex]
    }

    private func commit() async {
        await vm.commitDecisions()
        switch vm.commitOutcome {
        case .committed, .nothingToDelete:
            PostHogSDK.shared.capture("duplicate_session_completed", properties: [
                "group_count": vm.groups.count,
                "merged_group_count": vm.mergedCount,
                "deleted_photo_count": vm.deletedCount,
                "freed_bytes": vm.deletedBytes
            ])
            libraryVM.removeQuickWins(ofCategory: .duplicates)
            HapticManager.shared.playBatchComplete()
            SoundManager.shared.playSuccess()
            withAnimation(.smooth) { isDone = true }
        default:
            SoundManager.shared.playFailure()
        }
    }

    // MARK: - Main content

    private var mainContent: some View {
        FlickCardArea(
            currentAsset: currentAsset,
            nextAsset: vm.nextGroup?.assets.first,
            imageCache: imageCache,
            groupID: vm.currentGroup?.id,
            onSwipeRight: {
                dragProgress = 0
                vm.swipeKeepAll()
            },
            onSwipeLeft: {
                dragProgress = 0
                vm.swipeMerge()
            },
            onSkip: nil,
            onProgressChange: { dragProgress = $0 },
            dragProgress: dragProgress,
            leftBadgeLabel: BadgeText.merge,
            rightBadgeLabel: BadgeText.keepAll,
            strip: {
                if let group = vm.currentGroup {
                    BatchStripView(
                        group: group,
                        currentAssetID: currentAsset?.localIdentifier,
                        onTap: { asset in
                            guard let index = group.assets.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) else { return }
                            currentAssetIndex = index
                        }
                    )
                    .id(group.id)
                    .padding(.top, 8)
                }
            },
            primaryActions: { EmptyView() },
            bottomBar: { bottomBar }
        )
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            ProgressView(value: vm.progress)
                .tint(.appAccent)
                .animation(.smooth, value: vm.progress)
                .accessibilityLabel("Progress")

            HStack {
                Label("Merge", systemImage: "arrow.left")
                    .foregroundStyle(.appDelete)
                Spacer()
                Label("Keep All", systemImage: "arrow.right")
                    .foregroundStyle(.appKeep)
            }
            .font(.system(.footnote, design: .rounded, weight: .medium))
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    // MARK: - States

    private var committingContent: some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
                .tint(.appAccent)
            Text("Merging Duplicates…")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(.appForeground)
        }
    }

    private var retryContent: some View {
        ContentUnavailableView {
            Label(retryTitle, systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
        } description: {
            Text(retryMessage)
        } actions: {
            Button("Try Again") { Task { await commit() } }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.appOnKeep)
                .fontWeight(.semibold)
            Button("Review Again") { vm.reviewAgain() }
        }
        .fontDesign(.rounded)
    }

    private var retryTitle: String {
        if case .cancelledByUser = vm.commitOutcome { return String(localized: "Nothing Was Deleted") }
        return String(localized: "Couldn’t Delete Photos")
    }

    private var retryMessage: String {
        if case .failed(let reason) = vm.commitOutcome { return reason }
        return String(localized: "Your choices are saved. Try again when you’re ready.")
    }

    private var summaryContent: some View {
        VStack(spacing: 28) {
            Spacer()

            Text("Duplicates Cleared")
                .font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(.appForeground)
                .multilineTextAlignment(.center)

            HStack(spacing: 0) {
                stat(
                    value: Text(vm.mergedCount, format: .number),
                    caption: Text(vm.mergedCount == 1 ? "group merged" : "groups merged"),
                    tint: .appDelete
                )

                Rectangle()
                    .fill(Color.appForeground.opacity(0.1))
                    .frame(width: 1, height: 56)
                    .padding(.horizontal, 20)

                stat(
                    value: Text(vm.deletedBytes.formatted(.byteCount(style: .file))),
                    caption: Text("space saved"),
                    tint: .appAccent
                )
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button { navigator.path = [] } label: {
                Text("Done")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.appOnKeep)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [.appKeepFill, .appKeepDeep],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
            }
            .buttonStyle(PressScaleButtonStyle(pressedScale: PressScale.card))
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
    }

    private func stat(value: Text, caption: Text, tint: Color) -> some View {
        VStack(spacing: 6) {
            value
                .font(.system(.largeTitle, design: .rounded, weight: .black))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            caption
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(.appTextSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Preloading

    private func preloadImages() {
        let assets = (vm.currentGroup?.assets ?? []) + (vm.nextGroup?.assets.prefix(1) ?? [])
        Task(priority: .utility) {
            for asset in assets {
                _ = await imageCache.load(asset)
            }
        }
    }
}
