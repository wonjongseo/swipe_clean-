// 기하 도형으로 SwipeClean 아이콘을 재생성한다.
import AppKit
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor(calibratedRed: 0.07, green: 0.29, blue: 0.25, alpha: 1).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: size, height: size)).fill()
NSColor(calibratedRed: 0.35, green: 0.72, blue: 0.61, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 190, y: 270, width: 520, height: 560), xRadius: 70, yRadius: 70).fill()
NSColor(calibratedRed: 0.95, green: 0.99, blue: 0.96, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 300, y: 190, width: 520, height: 560), xRadius: 70, yRadius: 70).fill()
NSColor(calibratedRed: 0.07, green: 0.40, blue: 0.32, alpha: 1).setStroke()
let check = NSBezierPath()
check.lineWidth = 62; check.lineCapStyle = .round; check.lineJoinStyle = .round
check.move(to: NSPoint(x: 420, y: 460)); check.line(to: NSPoint(x: 520, y: 360)); check.line(to: NSPoint(x: 710, y: 580)); check.stroke()
NSGraphicsContext.restoreGraphicsState()
let output = CommandLine.arguments[1]
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
