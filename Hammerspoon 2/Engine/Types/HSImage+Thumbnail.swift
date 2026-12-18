//
//  HSImage+Thumbnail.swift
//  Hammerspoon 2
//

import AppKit

extension HSImage {
    /// How many pixels thumbnails have per point of the image, unless that would make them too big
    static let thumbnailPixelsPerPoint: CGFloat = 2

    /// Draws a small copy of the image, for previews of it such as in the Console and hs2.
    ///
    /// Returned as PNG rather than an `NSImage`, so it can be stored and sent between processes,
    /// and so a preview doesn't keep the (possibly much larger) original alive.
    /// - Parameter maxPixelSize: The most pixels the thumbnail may be across or down. Images that
    ///   fit at 2 pixels per point are drawn at that, so they're sharp on Retina displays.
    /// - Returns: The thumbnail as PNG, or nil if the image is empty or couldn't be drawn
    func thumbnailPNGData(maxPixelSize: Int) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0, maxPixelSize > 0 else { return nil }
        let scale = min(Self.thumbnailPixelsPerPoint, CGFloat(maxPixelSize) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))

        guard let bitmap = unsafe NSBitmapImageRep(bitmapDataPlanes: nil,
                                                   pixelsWide: width,
                                                   pixelsHigh: height,
                                                   bitsPerSample: 8,
                                                   samplesPerPixel: 4,
                                                   hasAlpha: true,
                                                   isPlanar: false,
                                                   colorSpaceName: .deviceRGB,
                                                   bytesPerRow: 0,
                                                   bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height),
                   from: .zero,
                   operation: .copy,
                   fraction: 1)
        context.flushGraphics()
        return bitmap.representation(using: .png, properties: [:])
    }
}
