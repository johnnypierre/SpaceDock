import SwiftUI

/// Questions asked by the layouts menu. They are presented by the window, not by the menu:
/// see `layoutDialogs(model:prompts:)`.
struct LayoutPrompts {
    var naming = false
    var name = ""
    var confirmReplace = false
    var nameToReplace = ""
    var confirmDelete = false
    var layoutToDelete: SavedLayout?

    var isPresenting: Bool {
        naming || confirmReplace || confirmDelete
    }
}

/// Toolbar menu of the saved layouts: clicking one loads it into the editor, as an edit to apply.
struct LayoutsMenu: View {
    @ObservedObject var model: DockModel
    @Binding var prompts: LayoutPrompts

    var body: some View {
        Menu {
            ForEach(model.layouts) { layout in
                Button(layout.name) { model.loadLayout(layout) }
            }
            if !model.layouts.isEmpty { Divider() }
            Button("Save Current Layout As…") {
                prompts.name = ""
                prompts.naming = true
            }
            Menu("Delete Layout") {
                ForEach(model.layouts) { layout in
                    Button(layout.name) {
                        prompts.layoutToDelete = layout
                        prompts.confirmDelete = true
                    }
                }
            }
            .disabled(model.layouts.isEmpty)
        } label: {
            Label("Layouts", systemImage: "square.stack.3d.up")
        }
        .help("Load a saved layout, or save the current one")
    }
}

extension View {
    /// The name prompt and the confirmations of the layouts menu.
    func layoutDialogs(model: DockModel, prompts: Binding<LayoutPrompts>) -> some View {
        modifier(LayoutDialogs(model: model, prompts: prompts))
    }
}

private struct LayoutDialogs: ViewModifier {
    @ObservedObject var model: DockModel
    @Binding var prompts: LayoutPrompts

    func body(content: Content) -> some View {
        content
            .alert("Save Current Layout", isPresented: $prompts.naming) {
                TextField("Name", text: $prompts.name)
                Button("Save") { save() }
                    .disabled(DockArchive.layoutName(from: prompts.name) == nil)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The layout shown, including unapplied changes, is saved under this name.")
            }
            .confirmationDialog("Replace the layout “\(prompts.nameToReplace)”?", isPresented: $prompts.confirmReplace) {
                Button("Replace", role: .destructive) { model.saveLayout(named: prompts.nameToReplace) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A layout with this name already exists.")
            }
            .confirmationDialog(
                "Delete the layout “\(prompts.layoutToDelete?.name ?? "")”?",
                isPresented: $prompts.confirmDelete,
                presenting: prompts.layoutToDelete
            ) { layout in
                Button("Move to Trash", role: .destructive) { model.deleteLayout(layout) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The layout file is moved to the Trash.")
            }
    }

    private func save() {
        guard model.layoutExists(named: prompts.name), let name = DockArchive.layoutName(from: prompts.name) else {
            model.saveLayout(named: prompts.name)
            return
        }
        prompts.nameToReplace = name
        // Asked once the name prompt is gone, so that the two are never presented at the same time.
        DispatchQueue.main.async { prompts.confirmReplace = true }
    }
}
