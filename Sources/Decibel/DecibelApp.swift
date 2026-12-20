import AppKit
import SwiftUI
import DecibelCore

@main
@MainActor
final class DecibelApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let engine = MixerEngine()
    private let uiState = PopoverUIState()

    static func main() {
        let app = NSApplication.shared
        let delegate = DecibelApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupPopover()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stopAllTaps()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = makeMenuBarFaderIcon()
            image.isTemplate = true
            button.image = image
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.toolTip = "Decibel — Per-App Volume Mixer"
        }
        statusItem = item
    }

    /// Draws a crisp, pixel-aligned 18×18pt template icon with 3 vertical mixer faders.
    private func makeMenuBarFaderIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            let xPositions: [CGFloat] = [4.0, 9.0, 14.0]
            let knobYPositions: [CGFloat] = [11.5, 6.5, 13.0]
            let trackBottom: CGFloat = 2.5
            let trackTop: CGFloat = 15.5
            let knobWidth: CGFloat = 3.6
            let knobHeight: CGFloat = 2.6
            let gap: CGFloat = 1.4

            for (x, knobY) in zip(xPositions, knobYPositions) {
                // Lower stem
                let lowerEnd = knobY - knobHeight / 2 - gap
                if lowerEnd > trackBottom {
                    let lower = NSBezierPath()
                    lower.lineWidth = 1.5
                    lower.lineCapStyle = .round
                    lower.move(to: NSPoint(x: x, y: trackBottom))
                    lower.line(to: NSPoint(x: x, y: lowerEnd))
                    lower.stroke()
                }

                // Upper stem
                let upperStart = knobY + knobHeight / 2 + gap
                if trackTop > upperStart {
                    let upper = NSBezierPath()
                    upper.lineWidth = 1.5
                    upper.lineCapStyle = .round
                    upper.move(to: NSPoint(x: x, y: upperStart))
                    upper.line(to: NSPoint(x: x, y: trackTop))
                    upper.stroke()
                }

                // Rounded horizontal fader cap
                let knobRect = NSRect(
                    x: x - knobWidth / 2,
                    y: knobY - knobHeight / 2,
                    width: knobWidth,
                    height: knobHeight
                )
                let knob = NSBezierPath(roundedRect: knobRect, xRadius: 1.1, yRadius: 1.1)
                knob.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func setupPopover() {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self

        let hostingController = NSHostingController(
            rootView: MixerPopoverView(engine: engine, uiState: uiState)
        )
        hostingController.sizingOptions = [.preferredContentSize]
        pop.contentViewController = hostingController
        popover = pop
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover, let button = statusItem?.button else { return }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverWillShow(_ notification: Notification) {
        engine.isPopoverOpen = true
    }

    func popoverDidClose(_ notification: Notification) {
        engine.isPopoverOpen = false
    }
}
