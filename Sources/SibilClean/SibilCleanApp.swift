import SwiftUI

@main
struct SibilCleanApp: App {
    @State private var showUpdate = false
    var body: some Scene {
        WindowGroup {
            ContentView(showUpdate: $showUpdate)
        }
        .defaultSize(width: 1080, height: 740)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About SibilClean") { showAboutPanel() }
                Button("Check for Updates…") { showUpdate = true }
            }
        }
    }

    private func showAboutPanel() {
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "SibilClean",
            .applicationIcon: NSApplication.shared.applicationIconImage as Any,
        ])
    }

}
