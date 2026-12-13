import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Single model, shared by every window and checked before quitting.
    let model = DockModel(
        demo: CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--demo-tour")
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when the binary runs outside a bundle (swift run).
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
        alert.messageText = "Quit without applying?"
        alert.informativeText = "Changes not applied to the Dock will be lost."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

/// Edit menu: everything done with the mouse in the preview can also be done from the keyboard.
struct DockCommands: Commands {
    @ObservedObject var model: DockModel

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)
            Button("Redo") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Add Spacer") { model.addSpacer(.spacer) }
            Button("Add Small Spacer") { model.addSpacer(.smallSpacer) }
            Divider()
            Button("Move Left") { model.moveSelection(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(model.selection == nil)
            Button("Move Right") { model.moveSelection(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.selection == nil)
            Button("Remove from Dock") { model.removeSelection() }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(model.selection == nil)
        }
    }
}

@main
struct SpaceDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("SpaceDock") {
            ContentView(model: appDelegate.model)
        }
        .windowResizability(.contentMinSize)
        .commands {
            DockCommands(model: appDelegate.model)
        }
    }
}
