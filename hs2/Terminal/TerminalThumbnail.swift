//
//  TerminalThumbnail.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Thumbnails of images, drawn in the terminal with whichever image protocol it speaks, or with
//  coloured half-block characters where it speaks none.
//

import CoreGraphics
import Foundation
import ImageIO

/// How the terminal can show images.
nonisolated enum TerminalGraphics: Equatable, Sendable {
    /// Kitty's graphics protocol (kitty, Ghostty)
    case kitty
    /// iTerm2's inline images protocol (iTerm2, WezTerm)
    case iTerm2
    /// None, so images are drawn with "▀" characters in two colours, two pixels to a cell
    case halfBlocks

    /// Works out how the terminal hs2 is running in can show images, from its environment.
    /// - Parameter environment: The process's environment variables
    static func detect(environment: [String: String]) -> TerminalGraphics {
        // Multiplexers don't pass image escape sequences through without being configured to.
        if environment["TMUX"] != nil || environment["STY"] != nil {
            return .halfBlocks
        }
        let term = environment["TERM"] ?? ""
        let program = environment["TERM_PROGRAM"] ?? ""
        if term == "xterm-kitty" || term == "xterm-ghostty" || program == "ghostty" || environment["KITTY_WINDOW_ID"] != nil {
            return .kitty
        }
        if program == "iTerm.app" || program == "WezTerm" {
            return .iTerm2
        }
        return .halfBlocks
    }
}

/// How many colours the terminal can show.
nonisolated enum TerminalColorDepth: Equatable, Sendable {
    /// Any 24-bit colour
    case trueColor
    /// The 256-colour palette
    case palette256

    /// Works out how many colours the terminal hs2 is running in can show, from its environment.
    /// - Parameter environment: The process's environment variables
    static func detect(environment: [String: String]) -> TerminalColorDepth {
        let colorTerm = environment["COLORTERM"]?.lowercased() ?? ""
        if colorTerm == "truecolor" || colorTerm == "24bit" {
            return .trueColor
        }
        switch environment["TERM_PROGRAM"] {
        case "iTerm.app", "WezTerm", "ghostty", "vscode":
            return .trueColor
        default:
            return environment["TERM"] == "xterm-kitty" ? .trueColor : .palette256
        }
    }

    /// The colour to draw a pixel's colour with.
    func color(red: UInt8, green: UInt8, blue: UInt8) -> TerminalColor {
        switch self {
        case .trueColor:
            return .rgb(red, green, blue)
        case .palette256:
            return .palette(Self.nearestPaletteIndex(red: red, green: green, blue: blue))
        }
    }

    /// The 256-colour palette entry closest to a colour: from its 6x6x6 colour cube or its greys.
    static func nearestPaletteIndex(red: UInt8, green: UInt8, blue: UInt8) -> UInt8 {
        /// The cube's levels for each component
        let levels = [0, 95, 135, 175, 215, 255]
        func nearestLevel(_ value: UInt8) -> Int {
            let value = Int(value)
            return levels.indices.min { abs(levels[$0] - value) < abs(levels[$1] - value) } ?? 0
        }
        func distance(_ color: (Int, Int, Int)) -> Int {
            let red = color.0 - Int(red), green = color.1 - Int(green), blue = color.2 - Int(blue)
            return red * red + green * green + blue * blue
        }

        let cube = (nearestLevel(red), nearestLevel(green), nearestLevel(blue))
        let cubeColor = (levels[cube.0], levels[cube.1], levels[cube.2])
        let cubeIndex = 16 + 36 * cube.0 + 6 * cube.1 + cube.2

        // The 24 greys run from 8 to 238 in steps of 10.
        let average = (Int(red) + Int(green) + Int(blue)) / 3
        let greyStep = min(max((average - 8 + 5) / 10, 0), 23)
        let greyLevel = 8 + 10 * greyStep

        let isGreyCloser = distance((greyLevel, greyLevel, greyLevel)) < distance(cubeColor)
        return UInt8(isGreyCloser ? 232 + greyStep : cubeIndex)
    }
}

/// A thumbnail of an image, to show in the interactive console's output.
///
/// It's sized in terminal cells, which are about twice as tall as they're wide, to keep the
/// image's shape.
nonisolated final class TerminalThumbnail {
    /// The most terminal cells a thumbnail takes up across
    static let maxColumns = 16
    /// The most terminal cells a thumbnail takes up down
    static let maxRows = 8

    /// Identifies the image to the terminal, for kitty's protocol
    let id: UInt32
    /// The thumbnail as PNG, as Hammerspoon 2 sent it
    let png: [UInt8]
    /// How many terminal cells it takes up across
    let columns: Int
    /// How many terminal cells it takes up down
    let rows: Int

    private let image: CGImage
    private var halfBlockRows: [TerminalColorDepth: [StyledText]] = [:]
    private var croppedPNGs: [Range<Int>: [UInt8]] = [:]

    /// Creates a thumbnail from a PNG.
    /// - Parameters:
    ///   - png: The image, as PNG
    ///   - id: Identifies the image to the terminal; unique among thumbnails
    /// - Returns: The thumbnail, or nil if the PNG can't be read
    init?(png: [UInt8], id: UInt32) {
        guard let source = CGImageSourceCreateWithData(Data(png) as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0 else { return nil }
        self.id = id
        self.png = png
        self.image = image
        (columns, rows) = Self.cellSize(pixelWidth: image.width, pixelHeight: image.height)
    }

    /// The most cells an image this size fits in, keeping its shape.
    static func cellSize(pixelWidth: Int, pixelHeight: Int) -> (columns: Int, rows: Int) {
        // A cell is twice as tall as it's wide, so each row covers twice a column's pixels.
        let aspect = Double(pixelHeight) / Double(pixelWidth)
        var columns = maxColumns
        var rows = Int((Double(columns) * aspect / 2).rounded())
        if rows > maxRows {
            rows = maxRows
            columns = Int((Double(rows) * 2 / aspect).rounded())
        }
        return (max(columns, 1), max(rows, 1))
    }

    // MARK: Half blocks

    /// The image drawn with "▀" and "▄" characters, a row of text for each row of cells.
    /// - Parameter colorDepth: How many colours the terminal can show
    func halfBlocks(colorDepth: TerminalColorDepth) -> [StyledText] {
        if let rows = halfBlockRows[colorDepth] { return rows }
        let rows = drawHalfBlocks(colorDepth: colorDepth)
        halfBlockRows[colorDepth] = rows
        return rows
    }

    private func drawHalfBlocks(colorDepth: TerminalColorDepth) -> [StyledText] {
        let width = columns
        let height = rows * 2
        guard let pixels = Self.rgbaPixels(of: image, width: width, height: height) else {
            return Array(repeating: StyledText(), count: rows)
        }

        func pixel(_ x: Int, _ y: Int) -> TerminalColor? {
            let offset = (y * width + x) * 4
            let alpha = pixels[offset + 3]
            // Mostly transparent pixels show the terminal's background.
            guard alpha >= 96 else { return nil }
            // The context's pixels have their alpha multiplied in.
            func component(_ value: UInt8) -> UInt8 {
                UInt8(min(Int(value) * 255 / Int(alpha), 255))
            }
            return colorDepth.color(red: component(pixels[offset]),
                                    green: component(pixels[offset + 1]),
                                    blue: component(pixels[offset + 2]))
        }

        return (0..<rows).map { row in
            var text = StyledText()
            for column in 0..<width {
                let top = pixel(column, row * 2)
                let bottom = pixel(column, row * 2 + 1)
                switch (top, bottom) {
                case (nil, nil):
                    text.append(" ")
                case (let top?, nil):
                    text.append("▀", style: TextStyle(foreground: top))
                case (nil, let bottom?):
                    text.append("▄", style: TextStyle(foreground: bottom))
                case (let top?, let bottom?):
                    text.append("▀", style: TextStyle(foreground: top, background: bottom))
                }
            }
            return text
        }
    }

    /// Draws an image at a size, and returns its pixels: red, green, blue and alpha, with alpha
    /// multiplied in, a row at a time from the top.
    private static func rgbaPixels(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = unsafe CGContext(data: buffer.baseAddress,
                                                 width: width,
                                                 height: height,
                                                 bitsPerComponent: 8,
                                                 bytesPerRow: width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    // MARK: Image protocols

    /// The escape sequences that send the image to a terminal speaking kitty's protocol, without
    /// showing it.
    var kittyTransmission: String {
        let encoded = Data(png).base64EncodedString()
        let chunkSize = 4096
        var output = ""
        var start = encoded.startIndex
        var isFirst = true
        while start < encoded.endIndex {
            let end = encoded.index(start, offsetBy: chunkSize, limitedBy: encoded.endIndex) ?? encoded.endIndex
            let more = end < encoded.endIndex ? 1 : 0
            let control = isFirst ? "a=t,f=100,i=\(id),q=2,m=\(more)" : "m=\(more),q=2"
            output += "\u{1B}_G\(control);\(encoded[start..<end])\u{1B}\\"
            start = end
            isFirst = false
        }
        return output
    }

    /// The escape sequence that shows some of the image's rows at the cursor, in a terminal
    /// speaking kitty's protocol, once it's been sent. Showing it again moves it.
    /// - Parameter visibleRows: Which of its rows of cells to show
    func kittyPlacement(visibleRows: Range<Int>) -> String {
        var control = "a=p,i=\(id),p=1,c=\(columns),r=\(visibleRows.count),C=1,q=2"
        if visibleRows.count < rows {
            // Show only the pixels behind the visible rows.
            let top = image.height * visibleRows.lowerBound / rows
            let bottom = image.height * visibleRows.upperBound / rows
            control += ",x=0,y=\(top),w=\(image.width),h=\(max(bottom - top, 1))"
        }
        return "\u{1B}_G\(control)\u{1B}\\"
    }

    /// The escape sequence that stops showing the image, in a terminal speaking kitty's protocol.
    var kittyRemoval: String {
        "\u{1B}_Ga=d,d=i,i=\(id),p=1,q=2\u{1B}\\"
    }

    /// The escape sequence that shows some of the image's rows at the cursor, in a terminal
    /// speaking iTerm2's protocol.
    /// - Parameter visibleRows: Which of its rows of cells to show
    func iTermImage(visibleRows: Range<Int>) -> String {
        let data = visibleRows.count < rows ? croppedPNG(rows: visibleRows) : png
        let encoded = Data(data).base64EncodedString()
        return "\u{1B}]1337;File=inline=1;size=\(data.count);width=\(columns);height=\(visibleRows.count);preserveAspectRatio=0:\(encoded)\u{07}"
    }

    /// The part of the image behind some of its rows of cells, as PNG.
    private func croppedPNG(rows visibleRows: Range<Int>) -> [UInt8] {
        if let png = croppedPNGs[visibleRows] { return png }
        let top = image.height * visibleRows.lowerBound / rows
        let bottom = image.height * visibleRows.upperBound / rows
        let rect = CGRect(x: 0, y: top, width: image.width, height: max(bottom - top, 1))
        let data = NSMutableData()
        guard let cropped = image.cropping(to: rect),
              let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else {
            return png
        }
        CGImageDestinationAddImage(destination, cropped, nil)
        guard CGImageDestinationFinalize(destination) else { return png }
        let croppedPNG = [UInt8](data as Data)
        croppedPNGs[visibleRows] = croppedPNG
        return croppedPNG
    }
}
