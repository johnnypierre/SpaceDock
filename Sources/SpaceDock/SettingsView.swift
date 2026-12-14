import SwiftUI

/// The contents of the Settings window. In demo mode the controls are off: nothing is written outside the demo's
/// temporary directory.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let demo: Bool
    /// Quits and opens the app again.
    let relaunch: () -> Void

    var body: some View {
        Form {
            Section {
                Picker("Language", selection: $settings.languageChoice) {
                    Text("System").tag(LanguageChoice.system)
                    ForEach(settings.languageOptions, id: \.code) { option in
                        Text(verbatim: option.name).tag(LanguageChoice.language(option.code))
                    }
                }
                .disabled(!settings.canChooseLanguage)
                if settings.needsRelaunch {
                    HStack {
                        Text("SpaceDock will not use the new language until relaunched.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Relaunch Now", action: relaunch)
                    }
                }
            }
            Section {
                Toggle("Automatically Check for Updates", isOn: $settings.automaticUpdateChecks)
            }
            Section {
                LabeledContent("Backups to keep") {
                    HStack {
                        Text(settings.backupLimit, format: .number)
                        Stepper("Backups to keep", value: $settings.backupLimit, in: BackupRetention.range)
                            .labelsHidden()
                    }
                }
            } footer: {
                Text("Older backups beyond this number are deleted at the next backup.")
            }
        }
        .formStyle(.grouped)
        .disabled(demo)
        .frame(width: 480)
    }
}
