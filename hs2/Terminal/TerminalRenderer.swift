//
//  TerminalRenderer.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Turns the console's frames into the escape sequences that draw them, redrawing only what changed.
//

import Foundation

/// Works out what to send the terminal to draw each frame, given what it drew last.
nonisolated final class TerminalRenderer {
    /// The most thumbnails a terminal speaking kitty's protocol is left storing, so scrolling back
    /// to recent ones doesn't send them again
    static let maxStoredImages = 32

    let graphics: TerminalGraphics

    /// What each screen row was last drawn as
    private var drawnRows: [String] = []
    /// The thumbnails last drawn over the rows
    private var drawnImages: [ImagePlacement] = []
    /// The IDs of thumbnails a terminal speaking kitty's protocol is storing, the most recently
    /// shown last
    private var storedImages: [UInt32] = []
    /// The screen size last drawn at
    private var drawnSize = (width: 0, height: 0)
    /// Where the cursor was last put
    private var drawnCursor = (row: -1, column: -1)

    init(graphics: TerminalGraphics) {
        self.graphics = graphics
    }

    /// Forgets what's on screen, so the next frame is drawn in full, e.g. after the terminal was
    /// used by something else.
    func invalidate() {
        drawnRows = []
        drawnImages = []
        drawnSize = (0, 0)
        drawnCursor = (-1, -1)
    }

    /// The escape sequences that draw a frame over the last one.
    /// - Parameters:
    ///   - frame: What to draw
    ///   - width: The screen's width, in cells
    ///   - height: The screen's height, in cells
    /// - Returns: The escape sequences, or an empty string if the frame is the same as the last one,
    ///   since even hiding and moving the cursor makes some terminals flicker
    func render(_ frame: ConsoleFrame, width: Int, height: Int) -> String {
        let rows = (0..<height).map { index in
            index < frame.rows.count ? frame.rows[index].rendered : ""
        }
        if drawnSize == (width, height), drawnCursor == frame.cursor,
           drawnImages == frame.images, drawnRows == rows {
            return ""
        }
        // Synchronized output stops the terminal showing a half-drawn frame, and the cursor's hidden
        // while it moves around.
        var output = "\u{1B}[?2026h\u{1B}[?25l"

        if drawnSize != (width, height) {
            output += "\u{1B}[0m\u{1B}[2J"
            if graphics == .kitty {
                output += Self.kittyRemoveAll(freeingData: false)
            }
            drawnRows = Array(repeating: "", count: height)
            drawnImages = []
            // Clearing the screen, or switching to the alternate one, can make the terminal forget them.
            storedImages = []
            drawnSize = (width, height)
        }

        var changedRows = Set((0..<height).filter { rows[$0] != drawnRows[$0] })

        // iTerm2 draws images into the cells they cover, so a moved or removed one is cleared by
        // redrawing those rows, and a redrawn row needs its image drawn again.
        if graphics == .iTerm2 {
            for image in drawnImages where !frame.images.contains(image) {
                changedRows.formUnion(image.screenRows.clamped(to: 0..<height))
            }
        }

        for index in changedRows.sorted() {
            output += "\u{1B}[\(index + 1);1H" + rows[index]
            // Clear what's left of the row from last time. A row filling the screen's width has
            // nothing left, and erasing would take its last character: the cursor stays on the
            // last column after writing there.
            let rowWidth = index < frame.rows.count ? frame.rows[index].width : 0
            if rowWidth < width {
                output += "\u{1B}[K"
            }
        }
        drawnRows = rows

        switch graphics {
        case .kitty:
            // Kitty draws images on a layer of their own, so they're placed and moved by ID.
            for image in drawnImages where !frame.images.contains(where: { $0.thumbnail === image.thumbnail }) {
                output += image.thumbnail.kittyRemoval
            }
            for image in frame.images where !drawnImages.contains(image) {
                if !storedImages.contains(image.thumbnail.id) {
                    output += image.thumbnail.kittyTransmission
                }
                output += "\u{1B}[\(image.screenRow + 1);1H" + image.thumbnail.kittyPlacement(visibleRows: image.visibleRows)
            }
            output += freeOldImages(keeping: frame.images.map(\.thumbnail.id))
        case .iTerm2:
            for image in frame.images
            where !drawnImages.contains(image) || !changedRows.isDisjoint(with: image.screenRows) {
                output += "\u{1B}[\(image.screenRow + 1);1H" + image.thumbnail.iTermImage(visibleRows: image.visibleRows)
            }
        case .halfBlocks:
            break
        }
        drawnImages = frame.images
        drawnCursor = frame.cursor

        output += "\u{1B}[\(frame.cursor.row + 1);\(frame.cursor.column + 1)H"
        output += "\u{1B}[?25h\u{1B}[?2026l"
        return output
    }

    /// Records which thumbnails are on screen, and has the terminal forget those shown longest ago
    /// when it's storing too many. They're sent again if they're scrolled back to.
    /// - Parameter visibleImages: The IDs of the thumbnails on screen, which are always kept
    /// - Returns: The escape sequences that free the others
    private func freeOldImages(keeping visibleImages: [UInt32]) -> String {
        let hiddenImages = storedImages.filter { !visibleImages.contains($0) }
        let excess = hiddenImages.count + visibleImages.count - Self.maxStoredImages
        let freedImages = hiddenImages.prefix(max(excess, 0))
        storedImages = hiddenImages.dropFirst(freedImages.count) + visibleImages
        return freedImages.map(Self.kittyFree).joined()
    }

    /// The escape sequence that makes a terminal speaking kitty's protocol forget an image.
    /// - Parameter id: The image's ID
    static func kittyFree(id: UInt32) -> String {
        "\u{1B}_Ga=d,d=I,i=\(id),q=2\u{1B}\\"
    }

    /// The escape sequence that stops showing every image, in a terminal speaking kitty's protocol.
    /// - Parameter freeingData: Whether the terminal should forget the images too
    static func kittyRemoveAll(freeingData: Bool) -> String {
        "\u{1B}_Ga=d,d=\(freeingData ? "A" : "a"),q=2\u{1B}\\"
    }
}
