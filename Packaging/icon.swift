import AppKit
// Draws the app icon: the W of the Worklight logo on dark glass, with a little of the logo's light behind it.
let logo = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8), out = CommandLine.arguments[2]
let w = logo.range(of: #"d="M27\.0149[^"]+""#, options: .regularExpression).map { String(logo[$0]) }!
let svg = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs>
<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b2030"/><stop offset="1" stop-color="#05060a"/></linearGradient>
<radialGradient id="a" cx="0.16" cy="0.9" r="0.62"><stop offset="0" stop-color="#a34fb8" stop-opacity="0.55"/><stop offset="1" stop-color="#7a63d6" stop-opacity="0"/></radialGradient>
<radialGradient id="b" cx="0.92" cy="0.12" r="0.62"><stop offset="0" stop-color="#3fa9c4" stop-opacity="0.5"/><stop offset="1" stop-color="#4a80cc" stop-opacity="0"/></radialGradient>
<linearGradient id="e" x1="0.3" y1="0" x2="0.6" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.6"/><stop offset="0.35" stop-color="#fff" stop-opacity="0.12"/><stop offset="1" stop-color="#fff" stop-opacity="0.32"/></linearGradient>
<linearGradient id="l" x1="0" y1="32" x2="27" y2="6" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#FF5AF7"/><stop offset="0.3" stop-color="#C26BFF"/><stop offset="0.55" stop-color="#7C73FF"/><stop offset="0.8" stop-color="#42B4FF"/><stop offset="1" stop-color="#67F0FF"/></linearGradient></defs>
<rect x="100" y="100" width="824" height="824" rx="186" fill="url(#g)"/><rect x="100" y="100" width="824" height="824" rx="186" fill="url(#a)"/><rect x="100" y="100" width="824" height="824" rx="186" fill="url(#b)"/>
<rect x="103" y="103" width="818" height="818" rx="183" fill="none" stroke="url(#e)" stroke-width="6"/>
<g transform="translate(236 128) scale(20.2)"><path \(w) fill="url(#l)"/></g></svg>
"""
let image = NSImage(data: Data(svg.utf8))!
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px)); NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/icon_\(name).png"))
}
