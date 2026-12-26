// The pictures for the App Store page: 2880 × 1800, no transparency. Real
// Mooring windows with made-up Macs, drawn off screen, so nobody's computer
// appears in them. scripts/appstore.sh pictures appends this file to
// app/Mooring.swift, whose main window is private to that file.
//
//   listing-pictures REMOTE.png OUTPUT-DIRECTORY
//
// REMOTE.png is the picture shown as the other Mac's screen.

private func cText<T>(_ text: String, _ field: inout T) {
    withUnsafeMutableBytes(of: &field) { bytes in
        let data = Array(text.utf8.prefix(bytes.count - 1))
        bytes.copyBytes(from: data); bytes[data.count] = 0
    }
}
private func madeUpPeer(_ index: Int, _ name: String, _ address: String, _ others: String) -> NativePeer {
    var raw = MLPeer()
    cText(String(repeating: String(index), count: 64), &raw.id); cText(name, &raw.name)
    cText(address, &raw.address); cText(others, &raw.alternates)
    return NativePeer(raw)
}

private func madeUpDevice(_ index: Int, _ name: String, daysAgo: Double) -> NativeDevice {
    var raw = MLDevice()
    cText(String(repeating: String(index), count: 64), &raw.id); cText(name, &raw.name)
    raw.paired = UInt64(Date().timeIntervalSince1970 - daysAgo * 86_400); raw.last_seen = UInt64(Date().timeIntervalSince1970 - 3_600)
    return NativeDevice(raw)
}

private extension AppDelegate {
    /// The main window as it opens with paired Macs. Nothing is started.
    func pictureOfMainWindow() -> NSWindow {
        buildWindow()
        // Documentation addresses (RFC 5737), never a real network's.
        native.peers = [madeUpPeer(1, "Studio", "studio.local", "192.0.2.20"),
                        madeUpPeer(2, "Kitchen iMac", "kitchen-imac.local", "192.0.2.31"),
                        madeUpPeer(3, "Travel MacBook", "travel-macbook.local", "192.0.2.44")]
        rebuildRows()
        detailsExpanded = true; renderDetails()
        window.setContentSize(NSSize(width: 940, height: 640)); window.layoutIfNeeded()
        // A cached drawing paints the sidebar's blurred selection black; use
        // the plain color macOS gives a selection in an inactive window.
        table.selectionHighlightStyle = .none
        if let row = table.rowView(atRow: table.selectedRow, makeIfNecessary: true) {
            let box = NSBox(frame: row.bounds.insetBy(dx: 10, dy: 0))
            box.boxType = .custom; box.borderWidth = 0; box.cornerRadius = 7
            box.fillColor = .unemphasizedSelectedContentBackgroundColor
            row.addSubview(box, positioned: .below, relativeTo: row.subviews.first)
        }
        return window
    }
}

private enum ListingPictures {
    static let page = NSSize(width: 1440, height: 900)

    static func subviews(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(subviews) }

    /// A window with its title bar, drawn at 2x without showing it.
    static func draw(_ window: NSWindow, dark: Bool = false) -> NSImage {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.layoutIfNeeded()
        let frame = window.contentView!.superview!
        frame.layoutSubtreeIfNeeded()
        return draw(frame, background: window.backgroundColor)
    }
    static func draw(_ view: NSView, background: NSColor? = nil) -> NSImage {
        let size = view.bounds.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            if let background {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                background.setFill(); NSRect(origin: .zero, size: size).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        let image = NSImage(size: size); image.addRepresentation(rep)
        return image
    }

    /// The other Mac's screen: a plain wallpaper with one window on it.
    static func remoteScreen(_ content: NSImage, size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.46, blue: 0.47, alpha: 1), NSColor(srgbRed: 0.13, green: 0.20, blue: 0.42, alpha: 1)])!
            .draw(in: NSRect(origin: .zero, size: size), angle: -60)
        NSColor.white.withAlphaComponent(0.82).setFill()
        NSRect(x: 0, y: size.height - 24, width: size.width, height: 24).fill()
        func menu(_ text: String, x: CGFloat, bold: Bool = false) -> CGFloat {
            let string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: bold ? .bold : .regular), .foregroundColor: NSColor.black])
            string.draw(at: NSPoint(x: x, y: size.height - 20)); return x + string.size().width + 20
        }
        var x = menu("Ballast", x: 20, bold: true)
        for title in ["File", "Edit", "View", "Window", "Help"] { x = menu(title, x: x) }
        _ = menu("Mon 9:41", x: size.width - 78)
        let fit = min((size.width - 90) / content.size.width, (size.height - 24 - 60) / content.size.height)
        let box = NSSize(width: content.size.width * fit, height: content.size.height * fit)
        place(content, in: NSRect(x: (size.width - box.width) / 2, y: (size.height - 24 - box.height) / 2, width: box.width, height: box.height), radius: 11)
        image.unlockFocus()
        return image
    }
    static func place(_ image: NSImage, in rect: NSRect, radius: CGFloat = 12) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.34); shadow.shadowBlurRadius = 26; shadow.shadowOffset = NSSize(width: 0, height: -11)
        shadow.set(); NSColor.white.setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.2).setStroke()
        let edge = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius); edge.lineWidth = 0.5; edge.stroke()
    }

    static func write(_ name: String, _ title: String, _ line: String, to folder: URL, _ windows: [(NSImage, NSRect)]) throws {
        let context = CGContext(data: nil, width: Int(page.width * 2), height: Int(page.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGradient(colors: [NSColor(srgbRed: 1, green: 0.90, blue: 0.70, alpha: 1), NSColor(srgbRed: 1, green: 0.80, blue: 0.85, alpha: 1)])!
            .draw(in: NSRect(origin: .zero, size: page), angle: -35)
        let center = NSMutableParagraphStyle(); center.alignment = .center
        func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        NSAttributedString(string: title, attributes: [.font: font(40, .bold), .foregroundColor: MooringBrand.graphite, .paragraphStyle: center])
            .draw(in: NSRect(x: 0, y: page.height - 74, width: page.width, height: 52))
        NSAttributedString(string: line, attributes: [.font: font(19, .regular), .foregroundColor: MooringBrand.graphite.withAlphaComponent(0.85), .paragraphStyle: center])
            .draw(in: NSRect(x: 0, y: page.height - 106, width: page.width, height: 28))
        for (image, rect) in windows { place(image, in: rect) }
        NSGraphicsContext.current = nil
        let url = folder.appendingPathComponent(name + ".png")
        try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
        print("wrote \(url.path)")
    }
    /// The largest size that fits below the words, centered at `x`.
    static func fitted(_ image: NSImage, width: CGFloat, centeredAt x: CGFloat = page.width / 2, tallest: CGFloat = 740) -> (NSImage, NSRect) {
        let scale = min(width / image.size.width, tallest / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        return (image, NSRect(x: x - size.width / 2, y: (page.height - 120 - size.height) / 2 + 4, width: size.width, height: size.height))
    }

    static func viewer(_ remote: NSImage) -> NSImage {
        // Without its footer (View → Diagnostic Footer), so no made-up numbers.
        let controller = NativeViewerWindow(name: "Studio", peerID: String(repeating: "1", count: 64), showsDiagnosticBar: false)
        let window = controller.window!
        window.setContentSize(NSSize(width: 1180, height: 1180 * 10 / 16))
        let picture = draw(window), frame = window.contentView!.superview!
        // Metal frames aren't in a cached drawing, so put the same frame
        // exactly where the window shows it.
        let video = controller.video.convert(controller.video.bounds, to: frame)
        picture.lockFocus()
        remote.draw(in: video, from: .zero, operation: .sourceOver, fraction: 1)
        picture.unlockFocus()
        window.close()
        return picture
    }

    static func run(remote path: String, folder: URL) throws {
        guard let content = NSImage(contentsOfFile: path) else { throw NativeSessionError(message: "No picture at \(path)") }
        content.size = NSSize(width: CGFloat(content.representations[0].pixelsWide) / 2, height: CGFloat(content.representations[0].pixelsHigh) / 2)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let remote = remoteScreen(content, size: NSSize(width: 1440, height: 900))

        try write("1-connected", "Use your other Mac from this one", "See its screen, and control it with your own keyboard and mouse.", to: folder,
                  [fitted(viewer(remote), width: 1180)])

        let pin = NativePinWindow()
        pin.show(pin: "K7M4QX")
        var state = MLPinState(); state.active = 1; state.tries_left = UInt8(ML_PIN_TRIES); state.seconds_left = 584
        pin.update(state)
        let pair = NativePairWindow()
        pair.setNearby([NativeNearbyMac(name: "Studio", id: nil, addresses: ["studio.local"])], pairedIDs: [])
        guard let field = subviews(pair.window!.contentView!).compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "PIN" })
        else { throw NativeSessionError(message: "The pairing window has no PIN field") }
        field.stringValue = "K7M 4QX"
        pair.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        try write("2-pair", "Pair once with a PIN", "No account to make. The Macs remember each other.", to: folder,
                  [fitted(draw(pin.window!), width: 610, centeredAt: 385), fitted(draw(pair.window!), width: 640, centeredAt: 1050)])

        let main = AppDelegate()
        try write("3-macs", "Your Macs, one click away", "Choose one and connect.", to: folder, [fitted(draw(main.pictureOfMainWindow()), width: 1080)])

        let share = NativeShareWindow()
        share.toggle.title = "Stop sharing"; share.copy.isEnabled = true
        share.status.stringValue = "Connected · sharing this display"
        share.detail.stringValue = "Copy a code to your other Mac. Sharing stays on when this window closes."
        share.showControlPermission(true); share.clipboard.state = .on
        share.window!.setContentSize(NSSize(width: 560, height: 520))
        try write("4-share", "You decide when to share", "Start and stop at any time. Only Macs you paired can connect.", to: folder,
                  [fitted(draw(share.window!), width: 790)])

        let settings = MooringSettingsWindow()
        var options = MooringSettingsState()
        options.sharesAutomatically = true; options.sharesClipboard = true
        options.keyboardAndMouseAllowed = true
        options.devices = [madeUpDevice(4, "Laptop", daysAgo: 12), madeUpDevice(5, "Travel MacBook", daysAgo: 40)]
        settings.show(options)
        settings.window!.setContentSize(NSSize(width: 620, height: 480))
        try write("5-settings", "Set it up your way", "Remove a Mac at any time, and it can no longer connect.", to: folder,
                  [fitted(draw(settings.window!, dark: true), width: 900)])
    }
}

@main
private enum ListingPicturesMain {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        do {
            guard CommandLine.arguments.count == 3 else { throw NativeSessionError(message: "usage: listing-pictures REMOTE.png OUTPUT-DIRECTORY") }
            try ListingPictures.run(remote: CommandLine.arguments[1], folder: URL(fileURLWithPath: CommandLine.arguments[2]))
        } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
    }
}
