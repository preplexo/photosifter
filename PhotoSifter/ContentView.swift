import SwiftUI
import Photos

struct ContentView: View {
    @Environment(LibraryViewModel.self) private var vm

    private var isForcedDenied: Bool {
        ProcessInfo.processInfo.arguments.contains("FORCE_DENIED")
    }

    var body: some View {
        if isForcedDenied {
            DeniedView()
        } else {
            switch vm.authStatus {
            case .authorized, .limited:
                HomeView()
                    .tint(.appKeep)
            case .denied:
                DeniedView()
            case .restricted:
                RestrictedView()
            default:
                PermissionView {
                    await vm.checkAuthorization()
                }
            }
        }
    }
}

private struct DeniedView: View {
    var body: some View {
        ZStack {
            GlassBackdrop()
            ContentUnavailableView {
                Label("Photo Access Is Off", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("Allow FlickPic to access your photos in Settings to find similar shots.")
            } actions: {
                Button("Open Settings") { openAppSettings() }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(.appOnKeep)
                    .fontWeight(.semibold)
            }
            .fontDesign(.rounded)
        }
    }
}

private struct RestrictedView: View {
    var body: some View {
        ZStack {
            GlassBackdrop()
            ContentUnavailableView(
                "Photo Access Is Restricted",
                systemImage: "lock",
                description: Text("Photo access is limited on this iPhone, for example by Screen Time. Ask the person who manages it to allow access.")
            )
            .fontDesign(.rounded)
        }
    }
}
