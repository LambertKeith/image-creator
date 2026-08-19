import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let size = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

let outer = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 225, yRadius: 225)
NSGradient(colors: [NSColor(calibratedRed: 0.73, green: 0.95, blue: 0.43, alpha: 1), NSColor(calibratedRed: 0.60, green: 0.40, blue: 1, alpha: 1), NSColor(calibratedRed: 0.98, green: 0.55, blue: 0.76, alpha: 1)])?.draw(in: outer, angle: -35)

let inner = NSBezierPath(roundedRect: NSRect(x: 275, y: 275, width: 474, height: 474), xRadius: 124, yRadius: 124)
NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1).setFill()
inner.fill()
image.unlockFocus()

guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output), options: .atomic)
