import SwiftUI

@main
struct HomePrintApp: App {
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
            QueueView()
                .tabItem { Label("队列", systemImage: "list.bullet.rectangle") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}
