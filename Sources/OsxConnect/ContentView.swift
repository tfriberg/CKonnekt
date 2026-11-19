import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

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
            PlaceholderPage(
                title: "Messages",
                symbol: "bubble.left.and.bubble.right",
                message: "Messages will appear here when received"
            )
        case .calls:
            PlaceholderPage(
                title: "Calls",
                symbol: "phone.down",
                message: "Call history will appear here"
            )
        case .notifications:
            PlaceholderPage(
                title: "Notifications",
                symbol: "bell",
                message: "Notifications will appear here when received"
            )
        case .clipboard:
            PlaceholderPage(
                title: "Clipboard",
                symbol: "doc.on.clipboard",
                message: "Clipboard history will appear here"
            )
        case .files:
            PlaceholderPage(
                title: "Files",
                symbol: "folder",
                message: "Transfers will appear here"
            )
        case .contacts:
            PlaceholderPage(
                title: "Contacts",
                symbol: "person.crop.circle",
                message: "Contacts will appear here"
            )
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
