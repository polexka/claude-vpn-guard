import AppKit

enum MenuBarIconState {
    case off
    case active
    case blocked
    case idle
}

enum MenuBarIcon {
    private static let canvas = NSSize(width: 22, height: 22)

    static func image(for state: MenuBarIconState) -> NSImage {
        if let custom = bundledImage(for: state) {
            return custom
        }
        return drawnIcon(for: state)
    }

    private static func bundledImage(for state: MenuBarIconState) -> NSImage? {
        guard let url = Bundle.main.url(forResource: "menubar-36", withExtension: "png"),
              let source = NSImage(contentsOf: url) else {
            return nil
        }

        let image = NSImage(size: canvas)
        image.lockFocus()

        let iconRect = NSRect(x: 1, y: 4, width: 18, height: 18)
        source.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1)

        drawStatusDot(for: state, in: NSRect(x: 0, y: 0, width: canvas.width, height: canvas.height))

        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    private static func drawnIcon(for state: MenuBarIconState) -> NSImage {
        let image = NSImage(size: canvas)
        image.lockFocus()

        let shield = NSBezierPath()
        shield.move(to: NSPoint(x: 11, y: 19))
        shield.line(to: NSPoint(x: 3.5, y: 15.5))
        shield.line(to: NSPoint(x: 3.5, y: 9.5))
        shield.curve(to: NSPoint(x: 11, y: 3), controlPoint1: NSPoint(x: 3.5, y: 6), controlPoint2: NSPoint(x: 6.5, y: 3))
        shield.curve(to: NSPoint(x: 18.5, y: 9.5), controlPoint1: NSPoint(x: 15.5, y: 3), controlPoint2: NSPoint(x: 18.5, y: 6))
        shield.line(to: NSPoint(x: 18.5, y: 15.5))
        shield.close()

        NSColor.white.withAlphaComponent(0.95).setFill()
        shield.fill()

        NSColor.black.withAlphaComponent(0.85).setStroke()
        shield.lineWidth = 1.2
        shield.stroke()

        if state == .off {
            let slash = NSBezierPath()
            slash.move(to: NSPoint(x: 5, y: 5))
            slash.line(to: NSPoint(x: 17, y: 17))
            slash.lineWidth = 1.8
            NSColor.systemRed.setStroke()
            slash.stroke()
        } else {
            let lock = NSBezierPath(roundedRect: NSRect(x: 8.5, y: 8, width: 5, height: 4.5), xRadius: 0.8, yRadius: 0.8)
            NSColor.black.withAlphaComponent(0.8).setFill()
            lock.fill()
            let shackle = NSBezierPath()
            shackle.move(to: NSPoint(x: 9.2, y: 10.5))
            shackle.curve(to: NSPoint(x: 13.3, y: 10.5), controlPoint1: NSPoint(x: 9.2, y: 13), controlPoint2: NSPoint(x: 13.3, y: 13))
            shackle.lineWidth = 1.2
            NSColor.black.withAlphaComponent(0.8).setStroke()
            shackle.stroke()
        }

        drawStatusDot(for: state, in: NSRect(x: 0, y: 0, width: canvas.width, height: canvas.height))

        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    private static func drawStatusDot(for state: MenuBarIconState, in bounds: NSRect) {
        let color: NSColor
        switch state {
        case .off: color = .systemGray
        case .active: color = .systemGreen
        case .blocked: color = .systemRed
        case .idle: color = .systemYellow
        }

        let dot = NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 7, y: bounds.minY, width: 6.5, height: 6.5))
        color.setFill()
        dot.fill()

        NSColor.black.withAlphaComponent(0.35).setStroke()
        dot.lineWidth = 0.6
        dot.stroke()
    }
}
