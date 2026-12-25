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
                Button("Support Me") { openSupportLink() }
                Button("Check for Updates…") { showUpdate = true }
            }
        }
    }

    private func showAboutPanel() {
        let credits = NSMutableAttributedString(
            string: "https://farnoud.net",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .link: URL(string: "https://farnoud.net") as Any,
            ]
        )
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "SibilClean",
            .applicationIcon: NSApplication.shared.applicationIconImage as Any,
            .credits: credits,
        ])
    }

    private func openSupportLink() {
        if let url = URL(string: "https://buymeacoffee.com/farnoud") {
            NSWorkspace.shared.open(url)
        }
    }
}
