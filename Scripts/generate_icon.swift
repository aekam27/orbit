import AppKit
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let cg = NSGraphicsContext.current!.cgContext
cg.setFillColor(NSColor(red: 0.925, green: 0.931, blue: 0.944, alpha: 1).cgColor)
cg.fill(CGRect(x: 0, y: 0, width: size, height: size))
let accent = NSColor(red: 0.16, green: 0.30, blue: 0.95, alpha: 1).cgColor
cg.setStrokeColor(accent)
cg.setLineWidth(22)
cg.strokeEllipse(in: CGRect(x: 205, y: 205, width: 614, height: 614))
cg.setStrokeColor(NSColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 0.28).cgColor)
cg.setLineWidth(8)
cg.strokeEllipse(in: CGRect(x: 302, y: 302, width: 420, height: 420))
cg.setFillColor(accent)
cg.fillEllipse(in: CGRect(x: 645, y: 713, width: 110, height: 110))
cg.fillEllipse(in: CGRect(x: 451, y: 451, width: 122, height: 122))
NSGraphicsContext.restoreGraphicsState()
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "work/generated/AppIcon.png"
try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
