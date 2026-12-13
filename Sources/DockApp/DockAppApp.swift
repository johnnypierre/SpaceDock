import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Modèle unique, partagé par toutes les fenêtres et consulté avant de quitter.
    let model = DockModel(
        demo: CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--demo-tour")
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Nécessaire quand le binaire est lancé hors bundle (swift run).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let flag = CommandLine.arguments.firstIndex(of: "--demo-tour") {
            let directory = CommandLine.arguments.dropFirst(flag + 1).first
            DemoTour.play(on: model, framesDirectory: directory.map { URL(fileURLWithPath: $0, isDirectory: true) })
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.dirty, !model.demo else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Quitter sans appliquer ?"
        alert.informativeText = "Les modifications non appliquées au Dock seront perdues."
        alert.addButton(withTitle: "Quitter")
        alert.addButton(withTitle: "Annuler")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct DockAppApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("DockApp") {
            ContentView(model: appDelegate.model)
        }
        .windowResizability(.contentMinSize)
    }
}
