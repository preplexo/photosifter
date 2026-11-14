import SwiftUI
import UIKit

/// Every page `HomeView` can push. The stack is driven by an array of these,
/// so the side menu can swap the whole stack for another page in one step.
enum HomeRoute: Hashable {
    case memories
    case group(PhotoGroup)
    case videos
    case history
    case settings
    case screenshots(QuickWin)
    case duplicates(DuplicateSession)
}

/// One row in the side menu.
enum MenuDestination: String, CaseIterable {
    case flick
    case memories
    case videos
    case history
    case screenshots
    case duplicates
    case settings

    var title: String {
        switch self {
        case .flick: return String(localized: "Flick")
        case .memories: return String(localized: "Memories")
        case .videos: return String(localized: "Videos")
        case .history: return String(localized: "History")
        case .screenshots: return QuickWinCategory.screenshots.label
        case .duplicates: return QuickWinCategory.duplicates.label
        case .settings: return String(localized: "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .flick: return "rectangle.stack"
        case .memories: return "square.grid.2x2"
        case .videos: return "video"
        case .history: return "clock.arrow.circlepath"
        case .screenshots: return QuickWinCategory.screenshots.systemImage
        case .duplicates: return QuickWinCategory.duplicates.systemImage
        case .settings: return "gearshape"
        }
    }

    var accessibilityID: String { SideMenuID.itemPrefix + rawValue }

    init(route: HomeRoute?) {
        switch route {
        case nil: self = .flick
        case .memories, .group: self = .memories
        case .videos: self = .videos
        case .history: self = .history
        case .settings: self = .settings
        case .screenshots: self = .screenshots
        case .duplicates: self = .duplicates
        }
    }
}

enum SideMenuID {
    static let button = "menuButton"
    static let drawer = "sideMenu"
    static let itemPrefix = "menuItem_"
    static let order = itemPrefix + "order"
}

/// Navigation state shared by every page: the stack path and the side menu.
@Observable
@MainActor
final class AppNavigator {
    var path: [HomeRoute] = []
    var isMenuOpen = false
    /// Finger travel of a drawer drag in progress, in points. Positive opens,
    /// negative closes. `nil` when no drag is running.
    var menuDrag: CGFloat?
    private var menuLocks: Set<UUID> = []

    /// A page in the middle of something that must not be left (applying
    /// deletes, compressing videos) locks the menu until it is done.
    var isMenuLocked: Bool { !menuLocks.isEmpty }

    var currentDestination: MenuDestination {
        MenuDestination(route: path.first)
    }

    func push(_ route: HomeRoute) {
        path.append(route)
    }

    func setMenuLock(_ token: UUID, locked: Bool) {
        if locked {
            menuLocks.insert(token)
        } else {
            menuLocks.remove(token)
        }
    }
}

private enum SideMenuMetrics {
    static let maxWidth: CGFloat = 320
    static let widthFraction: CGFloat = 0.82
    static let cornerRadius: CGFloat = 28
    static let scrimOpacity: Double = 0.4
    /// How far the drawer must travel, as a share of its width, before a
    /// released drag commits to opening or closing.
    static let commitFraction: CGFloat = 0.35
    /// Fling speed (points per second) that commits regardless of distance.
    static let flingVelocity: CGFloat = 500
    /// Touches that start further in than this never reach the edge swipe, so
    /// they are not held up waiting for it. Matches the strip that
    /// `SwipeCardView` keeps free of card drags.
    static let edgeWidth: CGFloat = 24
}

// MARK: - Burger button

extension View {
    /// The burger in the top-leading spot that opens the side menu. Every page
    /// uses it instead of a back button; the menu is how the user moves around.
    /// `locked` disables the menu while the page must not be left.
    func sideMenuToolbar(locked: Bool = false) -> some View {
        modifier(SideMenuToolbar(locked: locked))
    }
}

private struct SideMenuToolbar: ViewModifier {
    let locked: Bool
    @Environment(AppNavigator.self) private var navigator
    @State private var lockToken = UUID()

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SideMenuButton() }
            }
            .onAppear { navigator.setMenuLock(lockToken, locked: locked) }
            .onChange(of: locked) { _, now in navigator.setMenuLock(lockToken, locked: now) }
            .onDisappear { navigator.setMenuLock(lockToken, locked: false) }
    }
}

private struct SideMenuButton: View {
    @Environment(AppNavigator.self) private var navigator
    @Environment(LibraryViewModel.self) private var library

    var body: some View {
        Button {
            HapticManager.shared.playNavigate()
            navigator.isMenuOpen = true
        } label: {
            label
        }
        .disabled(navigator.isMenuLocked)
        .accessibilityLabel("Menu")
        .accessibilityIdentifier(SideMenuID.button)
    }

    @ViewBuilder
    private var label: some View {
        let icon = Image(systemName: "line.3.horizontal")
            .font(.system(.body, weight: .semibold))
            .foregroundStyle(.appForeground)
            .overlay(alignment: .topTrailing) {
                if !library.quickWins.isEmpty {
                    Circle()
                        .fill(.appKeep)
                        .frame(width: 7, height: 7)
                        .offset(x: 5, y: -4)
                }
            }
        if #available(iOS 26.0, *) {
            icon
        } else {
            icon
                .frame(width: 36, height: 36)
                .appGlass(in: Circle(), interactive: false)
        }
    }
}

// MARK: - Drawer container

/// Hosts the app and the side menu drawer that slides in from the left.
/// Opens from the burger or a swipe from the left screen edge; closes on a
/// tap outside the drawer or a swipe to the left.
struct SideMenuContainer<Content: View, Drawer: View>: View {
    let navigator: AppNavigator
    @ViewBuilder let content: Content
    @ViewBuilder let menu: Drawer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var containerWidth: CGFloat = 390

    private var width: CGFloat {
        max(1, min(SideMenuMetrics.maxWidth, containerWidth * SideMenuMetrics.widthFraction))
    }

    var body: some View {
        let offset = panelOffset(width: width)
        let progress = Double(1 + offset / width)
        ZStack(alignment: .leading) {
            content
                .accessibilityHidden(navigator.isMenuOpen)

            Color.black
                .opacity(SideMenuMetrics.scrimOpacity * progress)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { settle(open: false) }
                .allowsHitTesting(navigator.isMenuOpen)
                .accessibilityElement()
                .accessibilityLabel("Close menu")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { settle(open: false) }
                .accessibilityHidden(!navigator.isMenuOpen)
                .animation(settleAnimation, value: navigator.isMenuOpen)

            panel(width: width)
                .offset(x: offset)
                .shadow(color: .black.opacity(0.25 * progress), radius: 24, x: 8)
                .allowsHitTesting(navigator.isMenuOpen)
                .accessibilityHidden(!navigator.isMenuOpen)
                .animation(settleAnimation, value: navigator.isMenuOpen)
        }
        .simultaneousGesture(closeDrag(width: width), including: navigator.isMenuOpen ? .all : .subviews)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .background {
            ScreenEdgePanInstaller(
                shouldBegin: { !navigator.isMenuOpen && !navigator.isMenuLocked },
                onChanged: { navigator.menuDrag = max(0, $0) },
                onEnded: { translation, velocity in
                    let open = translation > width * SideMenuMetrics.commitFraction
                        || velocity > SideMenuMetrics.flingVelocity
                    if open { HapticManager.shared.playNavigate() }
                    settle(open: open)
                }
            )
            .frame(width: 0, height: 0)
        }
    }

    private func panel(width: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(
            bottomTrailingRadius: SideMenuMetrics.cornerRadius,
            topTrailingRadius: SideMenuMetrics.cornerRadius,
            style: .continuous
        )
        return menu
            .frame(width: width)
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                Color.clear
                    .appGlass(in: shape, interactive: false)
                    .ignoresSafeArea()
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier(SideMenuID.drawer)
            .accessibilityAction(.escape) { settle(open: false) }
    }

    private func panelOffset(width: CGFloat) -> CGFloat {
        let base: CGFloat = navigator.isMenuOpen ? 0 : -width
        guard let drag = navigator.menuDrag else { return base }
        return min(0, max(-width, base + drag))
    }

    private func closeDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard navigator.isMenuOpen else { return }
                let dx = value.translation.width
                guard navigator.menuDrag != nil || abs(dx) > abs(value.translation.height) else { return }
                navigator.menuDrag = min(0, dx)
            }
            .onEnded { value in
                guard navigator.isMenuOpen, navigator.menuDrag != nil else { return }
                let close = -value.translation.width > width * SideMenuMetrics.commitFraction
                    || -value.predictedEndTranslation.width > width
                settle(open: !close)
            }
    }

    private var settleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.86)
    }

    private func settle(open: Bool) {
        withAnimation(settleAnimation) {
            navigator.isMenuOpen = open
            navigator.menuDrag = nil
        }
    }
}

// MARK: - Left screen edge swipe

/// Installs a left screen edge pan on the window. It replaces the system back
/// swipe: pages hide the back button, which turns that swipe off. A touch
/// that starts in the edge strip goes to this pan first; other touches never
/// reach it, so a card flick away from the edge is not delayed. Off while a
/// sheet, alert or the full-screen video player is up.
private struct ScreenEdgePanInstaller: UIViewRepresentable {
    let shouldBegin: () -> Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        view.shouldBegin = shouldBegin
        view.onChanged = onChanged
        view.onEnded = onEnded
    }

    static func dismantleUIView(_ view: InstallerView, coordinator: ()) {
        view.uninstall()
    }

    final class InstallerView: UIView {
        var shouldBegin: () -> Bool {
            get { gate.shouldBegin }
            set { gate.shouldBegin = newValue }
        }
        var onChanged: (CGFloat) -> Void = { _ in }
        var onEnded: (CGFloat, CGFloat) -> Void = { _, _ in }

        private let gate = EdgePanGate()

        private lazy var recognizer: UIScreenEdgePanGestureRecognizer = {
            let recognizer = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            recognizer.edges = .left
            recognizer.delegate = gate
            return recognizer
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            uninstall()
            window?.addGestureRecognizer(recognizer)
        }

        func uninstall() {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }

        @objc private func handlePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            let translation = recognizer.translation(in: recognizer.view).x
            switch recognizer.state {
            case .began, .changed:
                onChanged(translation)
            case .ended:
                onEnded(translation, recognizer.velocity(in: recognizer.view).x)
            case .cancelled, .failed:
                onEnded(0, 0)
            default:
                break
            }
        }
    }

    final class EdgePanGate: NSObject, UIGestureRecognizerDelegate {
        var shouldBegin: () -> Bool = { false }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard shouldBegin(), let window = gestureRecognizer.view as? UIWindow else { return false }
            return window.rootViewController?.presentedViewController == nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            touch.location(in: gestureRecognizer.view).x <= SideMenuMetrics.edgeWidth
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

// MARK: - Drawer content

/// The list inside the drawer: the pages, the Quick Wins that have photos,
/// the Flick order and Settings.
struct SideMenuView: View {
    let current: MenuDestination
    let sortOrder: Binding<GroupSortOrder>
    let isSortLocked: Bool
    let onSelect: (MenuDestination) -> Void

    @Environment(LibraryViewModel.self) private var library

    private var quickWinRows: [MenuDestination] {
        QuickWinCategory.allCases
            .filter { library.quickWinPhotoCount($0) > 0 }
            .map { $0 == .screenshots ? .screenshots : .duplicates }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("FlickPic")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(.appForeground)
                    .padding(.horizontal, 10)
                    .accessibilityAddTraits(.isHeader)

                rows([.flick, .memories, .videos, .history])

                if !quickWinRows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quick Wins")
                            .font(.system(.footnote, design: .rounded, weight: .semibold))
                            .foregroundStyle(.appTextSecondary)
                            .padding(.horizontal, 10)
                            .accessibilityAddTraits(.isHeader)
                        rows(quickWinRows)
                    }
                }

                VStack(spacing: 4) {
                    orderRow
                    row(.settings)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func rows(_ destinations: [MenuDestination]) -> some View {
        VStack(spacing: 4) {
            ForEach(destinations, id: \.self) { row($0) }
        }
    }

    private func row(_ destination: MenuDestination) -> some View {
        let isCurrent = destination == current
        return Button { onSelect(destination) } label: {
            SideMenuRowLabel(
                systemImage: destination.systemImage,
                title: destination.title,
                detail: detail(for: destination),
                isCurrent: isCurrent
            )
        }
        .buttonStyle(PressScaleButtonStyle(pressedScale: PressScale.card))
        .accessibilityIdentifier(destination.accessibilityID)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var orderRow: some View {
        Menu {
            Picker("Order", selection: sortOrder) {
                ForEach(GroupSortOrder.allCases, id: \.self) { order in
                    Text(order.label).tag(order)
                }
            }
        } label: {
            SideMenuRowLabel(
                systemImage: "arrow.up.arrow.down",
                title: String(localized: "Order"),
                detail: isSortLocked ? String(localized: "Apply first to reorder") : sortOrder.wrappedValue.label,
                isCurrent: false
            )
        }
        .disabled(isSortLocked)
        .accessibilityIdentifier(SideMenuID.order)
    }

    private func detail(for destination: MenuDestination) -> String? {
        switch destination {
        case .memories:
            return library.groups.isEmpty ? nil : String(localized: "\(library.groups.count) groups")
        case .screenshots:
            return String(localized: "\(library.quickWinPhotoCount(.screenshots)) photos")
        case .duplicates:
            return String(localized: "\(library.quickWinPhotoCount(.duplicates)) photos")
        case .flick, .videos, .history, .settings:
            return nil
        }
    }
}

private struct SideMenuRowLabel: View {
    let systemImage: String
    let title: String
    let detail: String?
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(isCurrent ? .appOnKeep : .appForeground)
                .frame(width: 36, height: 36)
                .background(
                    isCurrent ? Color.appKeepFill : Color.appForeground.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
            Text(title)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.appForeground)
                .lineLimit(2)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.appTextSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.appKeep.opacity(0.14))
            }
        }
        .contentShape(Rectangle())
    }
}
