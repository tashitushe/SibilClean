import SwiftUI

@main
struct SibilCleanApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1080, height: 740)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About SibilClean") { showAboutPanel() }
                Button("Support Me") { openSupportLink() }
                Button("Check for Updates…") {
                    if let url = URL(string: "https://github.com/tashitushe/SibilClean/releases/latest") {
                        NSWorkspace.shared.open(url)
                    }
                }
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
