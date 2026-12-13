import AppKit

/// Open panel of Add Apps or Folders: apps, folders and files, several at once.
@MainActor
enum AddFilesPanel {
    static func show(adding model: DockModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = String(localized: "Add")
        // Cleared by the handler, which AppKit calls whether the panel is confirmed, cancelled or fails to show.
        model.dialogs.addingFiles = true
        let add = { (response: NSApplication.ModalResponse) in
            model.dialogs.addingFiles = false
            if response == .OK { model.add(panel.urls) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: add)
        } else {
            panel.begin(completionHandler: add)
        }
    }
}
