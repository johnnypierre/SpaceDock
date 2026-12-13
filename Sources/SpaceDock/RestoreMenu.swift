import SwiftUI

/// Toolbar menu listing the backups. Picking one only hands it to `choose`, which asks for confirmation.
struct RestoreMenu: View {
    @ObservedObject var model: DockModel
    let choose: (DockBackup) -> Void

    var body: some View {
        Menu {
            ForEach(model.backups) { backup in
                Button(backup.menuTitle) { choose(backup) }
            }
            if let original = model.originalBackup {
                if !model.backups.isEmpty { Divider() }
                Button("Original Dock") { choose(original) }
            }
        } label: {
            Label("Restore Backup", systemImage: "clock.arrow.circlepath")
        }
        .disabled(!model.hasBackup)
        .help(model.hasBackup
              ? String(localized: "Restore the Dock as it was before one of the last changes")
              : String(localized: "No backup yet: one is saved each time you apply"))
    }
}

extension DockBackup {
    /// Relative when recent ("Today at 10:15:04 PM"), in the user's language and formats.
    /// Seconds tell apart two backups made in the same minute.
    private static let menuFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    var menuTitle: String {
        Self.menuFormatter.string(from: date)
    }

    var confirmationTitle: String {
        isOriginal
            ? String(localized: "Restore the original Dock?")
            : String(localized: "Restore the backup from \(date.formatted(date: .abbreviated, time: .standard))?")
    }

    /// Each message is one whole string per language: sentences joined in code would not suit every one.
    func confirmationMessage(unappliedChanges: Bool) -> String {
        let message = isOriginal
            ? String(localized: "The Dock will go back to how it was before SpaceDock first changed it. Its current state is backed up first, so this can be undone from the same menu.")
            : String(localized: "The Dock will go back to how it was just before that change. Its current state is backed up first, so this can be undone from the same menu.")
        return unappliedChanges ? String(localized: "\(message) Unapplied changes will be lost.") : message
    }
}
