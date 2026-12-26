import Photos
import SwiftUI
import UIKit

enum LimitedAccessID {
    static let indicator = "limitedAccessIndicator"
    static let selectMore = "limitedAccessSelectMore"
    static let openSettings = "limitedAccessOpenSettings"
}

extension View {
    /// Adds the limited-access indicator to the trailing toolbar while the user
    /// has given FlickPic only a selection of their photos.
    func limitedAccessIndicator() -> some View {
        modifier(LimitedAccessIndicator())
    }
}

private struct LimitedAccessIndicator: ViewModifier {
    @Environment(LibraryViewModel.self) private var library
    @State private var isPickerPresented = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if library.authStatus == .limited {
                    ToolbarItem(placement: .topBarTrailing) { menu }
                }
            }
            .background(LimitedLibraryPickerPresenter(isPresented: $isPickerPresented))
    }

    private var menu: some View {
        Menu {
            Section("FlickPic can see only the photos you selected.") {
                Button("Select More Photos…", systemImage: "plus.circle") {
                    isPickerPresented = true
                }
                .accessibilityIdentifier(LimitedAccessID.selectMore)
                Button("Allow Full Access", systemImage: "gear") {
                    openAppSettings()
                }
                .accessibilityIdentifier(LimitedAccessID.openSettings)
            }
        } label: {
            Label("Limited Access", systemImage: "photo.badge.exclamationmark")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier(LimitedAccessID.indicator)
        .accessibilityHint("FlickPic can see only the photos you selected")
    }
}

/// "Select More Photos…" as a plain row, for Settings.
struct LimitedAccessManageButton: View {
    @State private var isPickerPresented = false

    var body: some View {
        Button("Select More Photos…") { isPickerPresented = true }
            .accessibilityIdentifier(LimitedAccessID.selectMore)
            .background(LimitedLibraryPickerPresenter(isPresented: $isPickerPresented))
        Button("Allow Full Access") { openAppSettings() }
            .accessibilityIdentifier(LimitedAccessID.openSettings)
    }
}

@MainActor
func openAppSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}

/// Presents the system limited-library picker from the view controller that
/// hosts this view. Photos the user adds reach the app through
/// `LibraryInsertionObserver`, which scans them like any new photo.
private struct LimitedLibraryPickerPresenter: UIViewControllerRepresentable {
    @Binding var isPresented: Bool

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        guard isPresented, controller.presentedViewController == nil else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller) { _ in
            Task { @MainActor in isPresented = false }
        }
    }
}
