// Run from the repository root with xcrun swift tool/ios_app_icon.swift.
import CoreImage
import ImageIO
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let renderer = CIContext()
let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
// On the 512 pt source the Wi-Fi crest and base sit at y=107 and 435.
// Place their midpoint at 256 without rescaling the mark. Core Image is y-up.
let offset = (107 + 435) / 2 - 256
for style in ["light", "dark"] {
  let input = root.appendingPathComponent("assets/images/mywrt_icon_\(style).png")
  guard let source = CIImage(contentsOf: input), source.extent.size == CGSize(width: 512, height: 512) else {
    fatalError("Expected 512 pt MyWRT artwork")
  }
  let icon = source.clampedToExtent()
    .transformed(by: CGAffineTransform(scaleX: 2, y: 2))
    .transformed(by: CGAffineTransform(translationX: 0, y: CGFloat(offset * 2)))
    .cropped(to: canvas)
  let file = root.appendingPathComponent("ios/Runner/Assets.xcassets/AppIcon.appiconset/\(style).png")
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  let opaque = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
    bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  opaque.draw(renderer.createCGImage(icon, from: canvas)!, in: canvas)
  let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(dst, opaque.makeImage()!, nil)
  precondition(CGImageDestinationFinalize(dst))
}
