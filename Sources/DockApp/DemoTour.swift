import AppKit
import SwiftUI

/// Visite guidée du mode démo (`--demo-tour [dossier]`) : enchaîne quelques modifications à l'écran.
/// Avec un dossier, la fenêtre est capturée après chaque étape (frame-00.png, frame-01.png…)
/// puis l'app se ferme : c'est ce qui sert à produire la démonstration du README.
enum DemoTour {
    private static let startDelay = 2.0
    private static let stepInterval = 0.9
    /// Délai entre une étape et sa capture, le temps que l'animation se termine.
    private static let settleDelay = 0.6

    private static let steps: [(DockModel) -> Void] = [
        { select("Mail", in: $0) },
        { $0.addSpacer(.spacer) },
        { select("FaceTime", in: $0) },
        { $0.addSpacer(.spacer) },
        { select("Music", in: $0) },
        { $0.addSpacer(.smallSpacer) },
        { select("Photos", in: $0) },
        { $0.moveSelection(by: -1) },
        { $0.selection = nil },
    ]

    static func play(on model: DockModel, framesDirectory: URL?) {
        var frame = 0
        func capture() {
            guard let framesDirectory else { return }
            snapshot(to: framesDirectory.appendingPathComponent(String(format: "frame-%02d.png", frame)))
            frame += 1
        }

        after(startDelay - settleDelay) { capture() }
        for (index, step) in steps.enumerated() {
            let time = startDelay + Double(index) * stepInterval
            after(time) { withAnimation(.easeInOut(duration: 0.2)) { step(model) } }
            after(time + settleDelay) { capture() }
        }
        if framesDirectory != nil {
            after(startDelay + Double(steps.count) * stepInterval + settleDelay) { NSApp.terminate(nil) }
        }
    }

    private static func after(_ delay: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
    }

    private static func select(_ label: String, in model: DockModel) {
        model.selection = model.apps.first { $0.label == label }?.id
    }

    /// Capture la fenêtre depuis l'app elle-même, sans autorisation d'enregistrement d'écran.
    private static func snapshot(to url: URL) {
        guard let window = NSApp.windows.first(where: \.isVisible),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
