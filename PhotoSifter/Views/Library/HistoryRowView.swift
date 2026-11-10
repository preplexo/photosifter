import SwiftUI

/// Compact one-row representation of a completed batch where there are no
/// kept photos left to thumbnail (every photo was deleted, or the batch is
/// from before kept-asset tracking existed). Shows the metadata the user
/// asked for: date, # deleted, MB saved. No thumbnail = no black tiles.
struct HistoryRowView: View {
    let batch: CompletedBatch

    private static let photoSymbol = "checkmark.circle.fill"
    private static let videoSymbol = "video.fill"

    private var compressedCount: Int { batch.compressedCount ?? 0 }
    private var videoKeptCount: Int {
        batch.isVideoBatch ? max(0, batch.photoCount - batch.deletedCount - compressedCount) : 0
    }

    private static let dateFormat: Date.FormatStyle =
        .dateTime.month(.abbreviated).day().year()

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: batch.isVideoBatch ? Self.videoSymbol : Self.photoSymbol)
                .scaledFont(size: 18)
                .foregroundStyle(.appKeep.opacity(0.7))

            VStack(alignment: .leading, spacing: 2) {
                if batch.isVideoBatch {
                    HStack(spacing: 6) {
                        Text("Videos")
                            .foregroundStyle(.appForeground)
                        Text(batch.completedAt, format: Self.dateFormat)
                            .foregroundStyle(.appTextSecondary)
                    }
                    .scaledFont(size: 14, weight: .semibold, design: .rounded)
                } else if let date = batch.captureDate {
                    Text(date, format: Self.dateFormat)
                        .scaledFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.appForeground)
                } else {
                    Text("Batch")
                        .scaledFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.appForeground)
                }

                HStack(spacing: 6) {
                    if compressedCount > 0 {
                        Text("\(compressedCount) compressed")
                            .foregroundStyle(.appAccent)
                        if batch.deletedCount > 0 || batch.savedBytes > 0 {
                            Text("·").foregroundStyle(.appTextSecondary)
                        }
                    }
                    if batch.deletedCount > 0 {
                        Text("\(batch.deletedCount) deleted")
                            .foregroundStyle(.appDelete)
                    }
                    if batch.deletedCount > 0 && batch.savedBytes > 0 {
                        Text("·").foregroundStyle(.appTextSecondary)
                    }
                    if batch.savedBytes > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: batch.savedBytes, countStyle: .file))
                            .foregroundStyle(.appAccent)
                    }
                    if videoKeptCount > 0 {
                        if compressedCount > 0 || batch.deletedCount > 0 || batch.savedBytes > 0 {
                            Text("·").foregroundStyle(.appTextSecondary)
                        }
                        Text("\(videoKeptCount) kept")
                            .foregroundStyle(.appKeep)
                    }
                    if batch.deletedCount == 0 && batch.savedBytes == 0 && compressedCount == 0 && videoKeptCount == 0 {
                        Text("Reviewed — nothing deleted")
                            .foregroundStyle(.appTextSecondary)
                    }
                }
                .font(.system(.caption, design: .rounded, weight: .medium))
                .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.appCard.opacity(0.3), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.appForeground.opacity(0.05), lineWidth: 1)
        )
    }
}
