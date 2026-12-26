import SwiftUI
import PostHog

struct HistoryView: View {
    @Environment(LibraryViewModel.self) private var vm
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        @Bindable var vm = vm
        ZStack {
            GlassBackdrop()

            if vm.completedBatches.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        statsSection

                        if !vm.revisitableBatches.isEmpty {
                            revisitSection
                        }
                        if !vm.historyOnlyBatches.isEmpty {
                            historySection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.large)
        .sideMenuToolbar()
        .navigationDestination(item: $vm.selectedRestoreSession) { session in
            SifterView(group: session.group)
        }
    }

    // MARK: - Stats section

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(
                repeating: GridItem(.flexible(), spacing: 10),
                count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
            ), spacing: 10) {
                statTile(
                    value: vm.totalKeptCount.formatted(),
                    label: "Kept",
                    color: .appKeep
                )
                statTile(
                    value: vm.totalDeletedCount.formatted(),
                    label: "Deleted",
                    color: .appDelete
                )
                statTile(
                    value: vm.unflickedBytes.formatted(.byteCount(style: .file)),
                    label: "To Review",
                    color: .appForeground
                )
                statTile(
                    value: vm.totalSavedBytes.formatted(.byteCount(style: .file)),
                    label: "Saved",
                    color: .appAccent
                )
            }

            if vm.totalCompressedCount > 0 {
                statTile(
                    value: vm.totalCompressedCount.formatted(),
                    label: "Videos compressed",
                    color: .appAccent
                )
                .accessibilityIdentifier("historyCompressedTile")
            }

            CoverageBarView(
                keptCount: vm.totalKeptCount,
                deletedCount: vm.totalDeletedCount,
                unflickedCount: vm.unflickedCount
            )
        }
        .padding(16)
        .appGlassPanel(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func statTile(value: String, label: String, color: Color, isLoading: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .scaledFont(size: 26, weight: .bold, design: .rounded)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.appTextSecondary)
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.55)
                        .tint(.appTextSecondary)
                        .frame(width: 12, height: 12)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.appForeground.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Revisit section

    private var revisitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Revisit", subtitle: "Tap to re-flick kept photos")
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                ForEach(vm.revisitableBatches) { batch in
                    CompletedBatchCardView(batch: batch)
                        .cardButton(hint: String(localized: "Re-flicks the kept photos")) {
                            Task {
                                if await vm.restoreBatch(batch) != nil {
                                    PostHogSDK.shared.capture("revisit_started", properties: [
                                        "reopened_photo_count": batch.keptAssetIdentifiers?.count ?? 0,
                                        "previously_deleted_photo_count": batch.deletedCount
                                    ])
                                }
                            }
                        }
                        .accessibilityIdentifier("revisitCard_\(batch.id)")
                }
            }
        }
    }

    // MARK: - History section

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Completed", subtitle: nil)
            VStack(spacing: 8) {
                ForEach(vm.historyOnlyBatches) { batch in
                    HistoryRowView(batch: batch)
                }
            }
        }
    }

    private func sectionHeader(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(.appForeground)
            if let subtitle {
                Text(subtitle)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.appTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Empty

    private var emptyState: some View {
        ContentUnavailableView(
            "No History Yet",
            systemImage: "clock.arrow.circlepath",
            description: Text("Groups you finish flicking show up here.")
        )
        .fontDesign(.rounded)
    }
}
