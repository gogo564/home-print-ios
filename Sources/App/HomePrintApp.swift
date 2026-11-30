import SwiftUI

@main
struct HomePrintApp: App {
    init() {
        HTTPCookieStorage.shared.cookieAcceptPolicy = .always
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            PrintView()
                .tabItem { Label("打印", systemImage: "printer") }
            RecordsView()
                .tabItem { Label("记录", systemImage: "clock.arrow.circlepath") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}
