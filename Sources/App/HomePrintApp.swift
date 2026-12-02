import SwiftUI

@main
struct HomePrintApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var inbox = Inbox.shared

    init() {
        HTTPCookieStorage.shared.cookieAcceptPolicy = .always
        SharedDefaults.migrateFromStandardIfNeeded()
        EndpointResolver.migrateLegacyIfNeeded()
        DispatchQueue.global(qos: .utility).async { SharedInbox.cleanupStale() }
        Task { await EndpointResolver.resolve() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(inbox)
        }
    }
}

/// 接收「用其他应用打开」传入的文件
final class Inbox: ObservableObject {
    static let shared = Inbox()
    @Published private(set) var pending: [URL] = []

    func add(_ urls: [URL]) {
        pending.append(contentsOf: urls)
    }

    func takeAll() -> [URL] {
        let items = pending
        pending = []
        return items
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        Inbox.shared.add([url])
        return true
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        true
    }
}

struct ContentView: View {
    @EnvironmentObject private var inbox: Inbox
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("打印", systemImage: "printer") }
                .tag(0)
            RecordsView()
                .tabItem { Label("记录", systemImage: "clock.arrow.circlepath") }
                .tag(1)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(2)
        }
        .onAppear { drainSharedInbox() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { drainSharedInbox() }
        }
        .onChange(of: inbox.pending.count) { _ in
            if inbox.pending.count > 0 { tab = 0 }
        }
    }

    /// 取出分享扩展放进 App Group 容器的文件
    private func drainSharedInbox() {
        let urls = SharedInbox.takeAll()
        if !urls.isEmpty { inbox.add(urls) }
    }
}
