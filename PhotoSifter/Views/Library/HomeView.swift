import SwiftUI

/// App root. Flick Forever fills the screen; every other page is pushed on top
/// of it from the side menu (`SideMenuContainer`), which slides in from the
/// left. No page has a back button: the menu is how the user moves around.
struct HomeView: View {
    @Environment(LibraryViewModel.self) private var vm
    @State private var sweepVM = SweepSifterViewModel(groups: [])
    @State private var videoVM = VideoSifterViewModel()
    @State private var navigator = AppNavigator()

    var body: some View {
        @Bindable var navigator = navigator
        SideMenuContainer(navigator: navigator) {
            NavigationStack(path: $navigator.path) {
                SweepSifterView(vm: sweepVM, onOpenHistory: { go(to: .history) })
                    .id(ObjectIdentifier(sweepVM))
                    .sideMenuToolbar()
                    .limitedAccessIndicator()
                    .navigationDestination(for: HomeRoute.self) { route in
                        destination(route)
                    }
            }
        } menu: {
            SideMenuView(
                current: navigator.currentDestination,
                sortOrder: sortOrderBinding,
                isSortLocked: sweepVM.hasPendingDecisions,
                onSelect: go(to:)
            )
        }
        .environment(navigator)
        .onChange(of: vm.selectedQuickWin) { _, win in
            guard let win else { return }
            vm.selectedQuickWin = nil
            show(.screenshots(win))
        }
        .onChange(of: vm.selectedDuplicateSession) { _, session in
            guard let session else { return }
            vm.selectedDuplicateSession = nil
            show(.duplicates(session))
        }
    }

    @ViewBuilder
    private func destination(_ route: HomeRoute) -> some View {
        switch route {
        case .memories:
            MemoriesView()
        case .group(let group):
            SifterView(group: group)
        case .videos:
            VideoSifterView(vm: videoVM)
        case .history:
            HistoryView()
        case .settings:
            SettingsView()
        case .screenshots(let win):
            SifterView(group: win.group, mode: .screenshots)
        case .duplicates(let session):
            DuplicateGroupSifterView(groups: session.groups)
        }
    }

    // MARK: - Navigation

    /// A drawer row was tapped. Tapping the page already on screen only closes
    /// the drawer; tapping it from a page pushed on top of it goes back to it.
    private func go(to destination: MenuDestination) {
        let isOnPageRoot = navigator.path.count <= 1 && vm.selectedRestoreSession == nil
        if destination == navigator.currentDestination && isOnPageRoot {
            navigator.isMenuOpen = false
            return
        }
        switch destination {
        case .flick: show(nil)
        case .memories: show(.memories)
        case .videos: show(.videos)
        case .history: show(.history)
        case .settings: show(.settings)
        case .screenshots:
            vm.openQuickWin(.screenshots)
            return
        case .duplicates:
            vm.openQuickWin(.duplicates)
            return
        }
    }

    /// Replaces the whole stack with one page (or the root for `nil`) and
    /// closes the drawer.
    private func show(_ route: HomeRoute?) {
        navigator.isMenuOpen = false
        navigator.menuDrag = nil
        vm.selectedRestoreSession = nil
        navigator.path = route.map { [$0] } ?? []
    }

    private var sortOrderBinding: Binding<GroupSortOrder> {
        Binding(
            get: { vm.sortOrder },
            set: { order in
                guard order != vm.sortOrder, !sweepVM.hasPendingDecisions else { return }
                vm.sortOrder = order
                vm.applySort()
                sweepVM = SweepSifterViewModel(groups: vm.groups)
            }
        )
    }
}
