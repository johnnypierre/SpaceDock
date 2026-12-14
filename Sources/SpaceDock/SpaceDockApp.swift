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
        UpdateChecker.checkAutomatically(demo: model.demo)
        if let flag = CommandLine.arguments.firstIndex(of: "--demo-tour") {
            let directory = CommandLine.arguments.dropFirst(flag + 1).first
            DemoTour.play(on: model, framesDirectory: directory.map { URL(fileURLWithPath: $0, isDirectory: true) })
        }
    }

    /// The Settings window's preferences.
    let settings = AppSettings()
    /// True while a relaunch waits on the quit: `applicationWillTerminate` then starts the new instance.
    private var relaunching = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.dirty, !model.demo else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Quit without applying?")
        alert.informativeText = String(localized: "Changes not applied to the Dock will be lost.")
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    /// Quits by the usual path, which asks about unapplied changes, then opens the app again.
    /// `terminate` returns only if the quit was cancelled, and no new instance is started then.
    func relaunch() {
        relaunching = true
        NSApp.terminate(nil)
        relaunching = false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if relaunching { Relaunch.start(opening: Bundle.main.bundlePath) }
    }
}

/// Edit menu: everything done with the mouse in the preview can also be done from the keyboard.
/// While the app asks the user something, every command here is off and keyless (see `DockModel.isAskingUser`):
/// ⌫ or an arrow typed in a dialog would otherwise edit the Dock behind it.
struct DockCommands: Commands {
    @ObservedObject var model: DockModel

    var body: some Commands {
        let asking = model.isAskingUser
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { model.undo() }
                .keyboardShortcut(shortcut("z", .command))
                .disabled(asking || !model.canUndo)
            Button("Redo") { model.redo() }
                .keyboardShortcut(shortcut("z", [.command, .shift]))
                .disabled(asking || !model.canRedo)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Add Apps or Folders…") { AddFilesPanel.show(adding: model) }
                .disabled(asking)
            ForEach(TileKind.spacers, id: \.self) { kind in
                Button(kind.addTitle) { model.addSpacer(kind) }
                    .disabled(asking)
            }
            Button("Remove All Spacers") { model.removeAllSpacers() }
                .disabled(asking || !model.hasSpacers)
            Divider()
            // The arrows follow the Dock: up and down when it sits on the left or right.
            let vertical = model.edge.isVertical
            Button(vertical ? "Move Up" : "Move Left" as LocalizedStringKey) { model.moveSelection(by: -1) }
                .keyboardShortcut(shortcut(vertical ? .upArrow : .leftArrow, []))
                .disabled(asking || model.selection.isEmpty)
            Button(vertical ? "Move Down" : "Move Right" as LocalizedStringKey) { model.moveSelection(by: 1) }
                .keyboardShortcut(shortcut(vertical ? .downArrow : .rightArrow, []))
                .disabled(asking || model.selection.isEmpty)
            Button("Remove from Dock") { model.removeSelection() }
                .keyboardShortcut(shortcut(.delete, []))
                .disabled(asking || model.selection.isEmpty)
        }
    }

    /// No shortcut while the app asks the user something: disabling the item is not enough, as AppKit
    /// lets a disabled item swallow its key, which then never reaches the dialog's text field or panel.
    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> KeyboardShortcut? {
        model.isAskingUser ? nil : KeyboardShortcut(key, modifiers: modifiers)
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
            UpdateCommands(demo: appDelegate.model.demo)
        }
        Settings {
            SettingsView(settings: appDelegate.settings, demo: appDelegate.model.demo, relaunch: appDelegate.relaunch)
        }
    }
}
