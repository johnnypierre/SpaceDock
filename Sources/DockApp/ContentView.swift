import AppKit
import SwiftUI
import UniformTypeIdentifiers

private let tileSize: CGFloat = 56

struct ContentView: View {
    @ObservedObject var model: DockModel
    @State private var confirmApply = false
    @State private var confirmRestore = false
    @State private var confirmReload = false
    @State private var showOutlines = true

    var body: some View {
        VStack(spacing: 0) {
            preview
            Divider()
            controls
        }
        .frame(minWidth: 900, minHeight: 340)
        .confirmationDialog("Appliquer au Dock ?", isPresented: $confirmApply) {
            Button("Appliquer et relancer le Dock") { model.apply() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le Dock va redémarrer. Une sauvegarde de l'état actuel est enregistrée avant l'écriture.")
        }
        .confirmationDialog("Restaurer la dernière sauvegarde ?", isPresented: $confirmRestore) {
            Button("Restaurer et relancer le Dock") { model.restoreLastBackup() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le Dock reviendra à l'état précédant la dernière application. L'état actuel du Dock est sauvegardé : restaurer à nouveau y revient."
                 + (model.dirty ? " Les modifications non appliquées seront perdues." : ""))
        }
        .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmReload) {
            Button("Recharger", role: .destructive) { model.reload() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les modifications non appliquées seront perdues.")
        }
        .confirmationDialog("Le Dock a changé entre-temps", isPresented: $model.conflict) {
            Button("Écraser quand même", role: .destructive) { model.apply(force: true) }
            Button("Recharger le Dock actuel") { model.reload() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le Dock a été modifié depuis son chargement dans DockApp. Appliquer effacerait ces changements ; recharger abandonne les modifications faites ici.")
        }
        .alert("Erreur", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Aperçu

    private var preview: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 2) {
                    ForEach(model.apps) { tile in
                        tileView(tile)
                    }
                    if !model.others.isEmpty {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.white.opacity(0.4))
                            .frame(width: 1, height: tileSize - 8)
                            .padding(.horizontal, 6)
                        ForEach(model.others) { tile in
                            tileView(tile)
                        }
                    }
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color.white.opacity(0.18))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(Color.white.opacity(0.3), lineWidth: 1)
                )
                .padding(24)
                .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.45, green: 0.25, blue: 0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .contentShape(Rectangle())
        .onTapGesture { model.selection = nil }
    }

    private func tileView(_ tile: DockTile) -> some View {
        TileView(tile: tile, selected: model.selection == tile.id, showOutlines: showOutlines)
            .onTapGesture { model.selection = tile.id }
            .onDrag {
                model.dragged = tile.id
                model.selection = tile.id
                return NSItemProvider(object: tile.id.uuidString as NSString)
            }
            .onDrop(of: [UTType.text], delegate: TileDropDelegate(target: tile.id, model: model))
    }

    // MARK: - Commandes

    private var controls: some View {
        HStack(spacing: 10) {
            Button {
                model.addSpacer(.spacer)
            } label: {
                Label("Espace vide", systemImage: "plus.square.dashed")
            }
            Button {
                model.addSpacer(.smallSpacer)
            } label: {
                Label("Demi-espace", systemImage: "plus.rectangle.portrait")
            }

            Divider().frame(height: 18)

            Button {
                model.moveSelection(by: -1)
            } label: {
                Image(systemName: "arrow.left")
            }
            .disabled(model.selection == nil)
            .help("Déplacer vers la gauche")
            Button {
                model.moveSelection(by: 1)
            } label: {
                Image(systemName: "arrow.right")
            }
            .disabled(model.selection == nil)
            .help("Déplacer vers la droite")
            Button(role: .destructive) {
                model.removeSelection()
            } label: {
                Label("Retirer", systemImage: "trash")
            }
            .disabled(model.selection == nil)
            .keyboardShortcut(.delete, modifiers: [])

            Toggle("Contours des espaces", isOn: $showOutlines)
                .toggleStyle(.checkbox)

            Spacer()

            if model.hasBackup {
                Button("Restaurer…") { confirmRestore = true }
                    .help("Revenir à l'état précédant la dernière application")
            }
            Button(model.dirty ? "Recharger…" : "Recharger") {
                if model.dirty { confirmReload = true } else { model.reload() }
            }
            .help("Relire le Dock actuel (annule les modifications non appliquées)")
            Button("Appliquer…") {
                if model.dockChangedSinceLoad() { model.conflict = true } else { confirmApply = true }
            }
                .buttonStyle(.borderedProminent)
                .disabled(!model.dirty)
        }
        .padding(12)
    }
}

// MARK: - Tuile

private struct TileView: View {
    let tile: DockTile
    let selected: Bool
    let showOutlines: Bool

    var body: some View {
        content
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(selected ? Color.accentColor.opacity(0.45) : Color.clear)
            )
            .contentShape(Rectangle())
            .help(tile.label)
    }

    @ViewBuilder
    private var content: some View {
        switch tile.kind {
        case .spacer:
            spacer(width: tileSize)
        case .smallSpacer:
            spacer(width: tileSize / 2)
        case .item:
            if let icon = tile.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: tileSize, height: tileSize)
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.25))
                    .frame(width: tileSize, height: tileSize)
                    .overlay(Image(systemName: "questionmark").foregroundColor(.white))
            }
        }
    }

    private func spacer(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .foregroundColor(Color.white.opacity(showOutlines ? 0.55 : 0))
            .frame(width: width, height: tileSize)
    }
}

// MARK: - Glisser-déposer

private struct TileDropDelegate: DropDelegate {
    let target: UUID
    let model: DockModel

    /// Tuile en cours de glissement, sauf si le glisser en cours vient d'ailleurs.
    /// Un glisser annulé laisse `model.dragged` renseigné : un texte glissé depuis une autre
    /// app se reconnaît alors à son contenu, différent de l'identifiant de la tuile.
    private var ownDragged: UUID? {
        guard let dragged = model.dragged else { return nil }
        if let text = NSPasteboard(name: .drag).string(forType: .string), text != dragged.uuidString {
            return nil
        }
        return dragged
    }

    func dropEntered(info: DropInfo) {
        guard let dragged = ownDragged else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            model.move(dragged, onto: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: ownDragged == nil ? .forbidden : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let own = ownDragged != nil
        model.dragged = nil
        return own
    }
}
