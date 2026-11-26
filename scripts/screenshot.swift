// Renders the menu UI to docs/menu.png for the README, without touching the display.
// Usage (from repo root):
//   swiftc -parse-as-library $(ls Sources/*.swift | grep -v RedNightApp.swift) scripts/screenshot.swift -o /tmp/rn-shot && /tmp/rn-shot
import AppKit
import SwiftUI

@main
struct Screenshot {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let model = FilterModel(live: false)
        model.strength = 1.0
        model.brightness = 0.8
        model.scheduleEnabled = true
        model.setOn(true)

        let dark = NSAppearance(named: .darkAqua)!
        let root = MenuView(model: model)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .padding(1)
            .environment(\.colorScheme, .dark)

        let host = NSHostingView(rootView: root)
        host.appearance = dark
        host.frame = NSRect(origin: .zero, size: host.fittingSize)

        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = dark
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        host.display()

        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/menu.png"))
        print("Wrote docs/menu.png (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    }
}
