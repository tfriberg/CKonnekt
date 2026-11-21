import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
        } detail: {
            page
        }
        .sheet(isPresented: $model.isFindPhonePresented) {
            FindPhoneSheet()
                .environment(model)
        }
        .sheet(isPresented: $model.isComposePresented) {
            ComposeSheet(
                model: model,
                preset: model.composePreset,
                textPreset: model.composeTextPreset
            ) { address, text in
                model.sendComposedMessage(address: address, text: text)
            } onCancel: {
                model.endCompose()
            }
        }
        .onAppear {
            // The menu bar icon is an AppKit status item, so it asks this
            // action to bring the window forward.
            MenuState.shared.openWindow = {
                openWindow(id: "main")
                NSApp.activate()
            }
        }
        .background {
            // A file dropped on the window goes to the phone, the same way
            // a file dropped on the menu bar icon does.
            FileDropTarget { urls in model.sendFiles(urls) }
                .accessibilityHidden(true)
        }
        .task {
            model.start()
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(SidebarItem.allCases, selection: $model.sidebar) { page in
            Label(page.title, systemImage: page.symbol)
                .badge(page == .messages ? model.unreadTotal : 0)
                .tag(page)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 212)
    }

    /// The page the sidebar has on it.
    @ViewBuilder
    private var page: some View {
        switch model.sidebar ?? .dashboard {
        case .dashboard:
            DashboardView()
        case .messages:
            MessagesView()
        case .calls:
            CallsView()
        case .notifications:
            NotificationsView()
        case .clipboard:
            ClipboardView()
        case .files:
            FilesView()
        case .phoneFiles:
            PhoneFilesView()
        case .contacts:
            ContactsView()
        }
    }
}

/// A page that has no data to show yet.
struct PlaceholderPage: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        }
        .navigationTitle(title)
    }
}
