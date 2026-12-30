import AppKit
import SwiftUI

@main
struct NetworkUtilityApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Network Utility", id: "main") {
            ContentView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 896, height: 540)
        .commands {
            TextEditingCommands()
            CommandGroup(before: .toolbar) {
                ForEach(Array(AppTab.all.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { model.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
                Divider()
                Button(model.tab == .info ? "Refresh" : "Run") { model.refresh() }
                    .keyboardShortcut("r")
                Button("Stop") { model.runningSession?.stop() }
                    .keyboardShortcut(".")
                    .disabled(model.runningSession == nil)
                Divider()
            }
            CommandGroup(replacing: .help) {
                Button("Acknowledgments") {
                    if let licenses = Bundle.main.resourceURL?.appendingPathComponent("Licenses") {
                        NSWorkspace.shared.open(licenses)
                    }
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
