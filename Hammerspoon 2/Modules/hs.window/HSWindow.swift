//
//  WindowObject.swift
//  Hammerspoon 2
//
//  Created by Claude Code
//

import Foundation
import JavaScriptCore
import AppKit
import AXSwift
import ScreenCaptureKit

// Expose some private API, per https://github.com/saagarjha/Ensemble/blob/27f3fd77c261660c1f469a246858d23d06aa8c1f/macOS/SPI.swift#L21
nonisolated let _AXUIElementGetWindow = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow"), to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)?.self)

/// Captures the current on-screen contents of the window with the given ID.
///
/// Shared by `HSWindow.snapshot()` and `HSWindowModule.snapshotForID()`.
func captureWindowSnapshot(windowID: CGWindowID, keepTransparency: Bool) -> JSPromise? {
    return JSEngine.shared.createPromise { holder in
        Task.detached {
            do {
                let content = try await SCShareableContent.current
                guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
                    await holder.rejectWithMessage("hs.window.snapshot: could not locate window \(windowID)")
                    return
                }

                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let config = SCStreamConfiguration()
                config.width = Int(filter.contentRect.width * Double(filter.pointPixelScale))
                config.height = Int(filter.contentRect.height * Double(filter.pointPixelScale))
                config.showsCursor = false
                if !keepTransparency {
                    unsafe config.backgroundColor = CGColor.black
                }

                let cgImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                await holder.resolveWith(HSImage(image: NSImage(cgImage: cgImage, size: filter.contentRect.size)))
            } catch {
                await holder.rejectWithMessage("hs.window.snapshot: \(error.localizedDescription)")
            }
        }
    }
}

/// Object representing a window. You should not instantiate these directly, but rather, use the methods in hs.window to create them for you.
/// Note that this type uses private macOS APIs
@objc protocol HSWindowAPI: HSTypeAPI, JSExport {
    // MARK: - Basic Properties

    /// The window's title
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.title)
    /// ```
    @objc var title: String? { get }

    /// The application that owns this window
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.application.name)
    /// ```
    @objc var application: HSApplication? { get }

    /// The process ID of the application that owns this window
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.pid)
    /// ```
    @objc var pid: Int { get }

    /// The window's underlying ID.
    /// A value of 0 or -1 likely means no window ID could be determined.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.id)
    /// ```
    @objc var id: Int { get }

    // MARK: - Window State

    /// Whether the window is minimized
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.isMinimized = true
    /// ```
    @objc var isMinimized: Bool { get set }

    /// Whether the window is visible (not minimized or hidden)
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.isVisible)
    /// ```
    @objc var isVisible: Bool { get }

    /// Whether the window is focused
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.isFocused)
    /// ```
    @objc var isFocused: Bool { get }

    /// Whether the window is fullscreen
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.isFullscreen = true
    /// ```
    @objc var isFullscreen: Bool { get set }

    /// Whether the window is an ordinary window (its subrole is `AXStandardWindow`), rather than
    /// e.g. a dialog or a floating panel.
    ///
    /// macOS reports minimized windows, and every window of a hidden application, as `AXDialog`
    /// (see `subrole`). While a window is minimized or hidden, this counts it as standard if it can
    /// be minimized, which dialogs can't. A standard window that can't be minimized either, such as
    /// TextEdit's Settings window, can't be told apart from a dialog while its application is hidden,
    /// so this is `false` for it until it's shown again. This reads macOS each time and doesn't
    /// remember what a window was while it was shown; `hs.windowfilter` does.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.isStandard)
    /// ```
    @objc var isStandard: Bool { get }

    /// The window's accessibility role, usually `"AXWindow"`, or null if it can't be read. GNU
    /// Emacs's windows report `"AXTextField"`, but are given `"AXWindow"` here.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.role)
    /// ```
    @objc var role: String? { get }

    /// The window's accessibility subrole, which says what kind of window it is: e.g.
    /// `"AXStandardWindow"` for an ordinary window, `"AXDialog"`, `"AXSystemDialog"` or
    /// `"AXFloatingWindow"`. Null if the window has no subrole, or it can't be read.
    ///
    /// This is what macOS says right now, which for a minimized window, or any window of a hidden
    /// application, is always `"AXDialog"`. `isStandard` allows for that, and so do the rules of
    /// `hs.windowfilter`.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// if (win.subrole === "AXDialog") console.log("A dialog has focus")
    /// ```
    @objc var subrole: String? { get }

    // MARK: - Geometry

    /// The window's position on screen, as an HSPoint
    ///
    /// While the window is animating to a new frame, this is the position it's animating to.
    /// Setting it ends the animation first.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.position = new HSPoint(100, 100)
    /// ```
    @objc var position: HSPoint? { get set }

    /// The window's size, as an HSSize
    ///
    /// While the window is animating to a new frame, this is the size it's animating to.
    /// Setting it ends the animation first.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.size = new HSSize(800, 600)
    /// ```
    @objc var size: HSSize? { get set }

    /// The window's frame, as an HSRect
    ///
    /// Setting `frame`, `position` or `size` briefly turns off the owning application's
    /// `AXEnhancedUserInterface`, and restores it afterwards. Some applications (Chromium and Electron
    /// ones in particular) otherwise animate the change, or end up at the wrong size.
    ///
    /// Setting `frame` animates the window to its new frame over `hs.window.animationDuration`
    /// seconds (`0.2` unless you change it, `0` for no animation). Use `moveAndResize()` to give a
    /// duration for one change. While the window is animating, `frame` is the frame it's animating
    /// to, not wherever it has got to.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.frame = new HSRect(0, 0, 1024, 768)
    /// win.frame = win.screen.frame
    /// ```
    @objc var frame: HSRect? { get set }

    /// Move and resize the window, reporting whether it succeeded
    ///
    /// The same as setting `frame`, except that the result tells you whether the window accepted
    /// the change, and you can say how long to animate it for.
    ///
    /// An animated change carries on after this returns. Changing the window's frame again while it
    /// animates takes over from wherever it has got to, and setting its `position` or `size`,
    /// minimizing it or making it fullscreen moves it straight to the frame it was animating to first.
    /// - Parameters:
    ///   - frame: The window's new frame
    ///   - duration?: {number} How many seconds to animate the change over. Leave it out to use
    ///     `hs.window.animationDuration`, or pass `0` to change the frame straight away
    /// - Returns: true if the window was moved and resized (or, for an animated change, started
    ///   moving), otherwise false
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// if (!win.moveAndResize(new HSRect(0, 0, 1024, 768))) {
    ///     console.log("The window refused to move")
    /// }
    /// // Glide the window to the top-left corner over half a second
    /// win.moveAndResize(new HSRect(0, 0, 800, 600), 0.5)
    /// ```
    @objc func moveAndResize(_ frame: HSRect, _ duration: Double) -> Bool

    /// The screen that contains the largest portion of this window.
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log(win.screen && win.screen.name)
    /// ```
    @objc var screen: HSScreen? { get }

    /// Move the window to another screen, keeping its place on the screen
    ///
    /// The window keeps its position relative to the usable area of the screen (`HSScreen.frame`),
    /// so a window filling the left half of one screen fills the left half of the other. Its size
    /// is scaled with the screen, unless `resize` is `false`, in which case it keeps its size and
    /// its centre keeps its relative position instead.
    ///
    /// The window moves from the screen holding most of it (`screen`). Moving it to that same
    /// screen leaves it where it is, unless `ensureInBounds` brings it on screen.
    /// - Parameters:
    ///   - screen: The screen to move the window to
    ///   - options?: How to move the window
    ///     - resize?: {boolean} `false` to keep the window's size, rather than scaling it with the screen. Defaults to `true`
    ///     - ensureInBounds?: {boolean} `true` to shrink and move the window so that all of it is inside the screen's usable area. Defaults to `false`
    ///     - duration?: {number} How many seconds to animate the move over. Defaults to `hs.window.animationDuration`; `0` moves it straight away
    /// - Returns: true if the window was moved (or, for an animated move, started moving), otherwise false
    /// - Example:
    /// ```js
    /// // Send the focused window to the next screen, keeping its size and all of it visible
    /// const win = hs.window.focusedWindow()
    /// win.moveToScreen(win.screen.next(), { resize: false, ensureInBounds: true })
    /// ```
    @objc func moveToScreen(_ screen: HSScreen, _ options: [String: Any]?) -> Bool

    // MARK: - Spaces

    /// The spaces this window is on. That's usually one, but windows set to appear on every
    /// space are on all of them. Empty if Spaces are unavailable (see
    /// `hs.screen.spacesAvailable()`).
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// console.log("The focused window is on space " + win.spaces[0].id)
    /// ```
    @objc var spaces: [HSSpace] { get }

    /// Moves this window to another space, without switching to it. This works for any app's
    /// windows, and doesn't use Mission Control.
    ///
    /// If the window is focused, focus passes to the frontmost other window on the space it
    /// leaves (or to no window at all, if there isn't one), as when you drag a window to another
    /// desktop in Mission Control. When you next switch to the space the window was moved to,
    /// its app is activated there with the window in front.
    ///
    /// Only windows on a desktop can be moved, and only to a desktop - not to or from a
    /// fullscreen space. Windows set to appear on every space can't be moved either.
    /// - Parameter space: The desktop to move the window to
    /// - Returns: {Promise<void>} A Promise that resolves once the window is on that space, or
    ///   rejects with the reason it couldn't be moved
    /// - Example:
    /// ```js
    /// const desktops = hs.screen.main().spaces.filter(s => s.type === "desktop")
    /// hs.window.focusedWindow().moveToSpace(desktops[desktops.length - 1])
    /// ```
    @objc func moveToSpace(_ space: HSSpace) -> JSPromise?

    // MARK: - Actions

    /// Focus this window
    ///
    /// The window becomes its application's main window, and the application is brought to the front
    /// with only this window raised. The application's other windows keep their place in the stacking order,
    /// including those on other displays.
    ///
    /// The application finishes coming to the front after this returns, and some applications then bring
    /// a different window forward, so this makes the window main again 0.3 seconds later. That is skipped
    /// if another of the application's windows has been chosen in the meantime, or if `focus()` is called again.
    /// - Returns: true if the window was made main and its application was brought to the front. The window
    ///   may not be the focused window yet; check `hs.window.focusedWindow()` after a short delay if it matters.
    /// - Example:
    /// ```js
    /// const wins = hs.window.allWindows()
    /// wins[0].focus()
    /// ```
    @objc func focus() -> Bool

    /// Make this window its application's main window
    ///
    /// This does not activate the application. If the application is already frontmost, the window comes to the front.
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.allWindows()[0]
    /// win.becomeMain()
    /// ```
    @objc func becomeMain() -> Bool

    /// Minimize this window
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.minimize()
    /// ```
    @objc func minimize() -> Bool

    /// Unminimize this window
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.allWindows()[0]
    /// win.unminimize()
    /// ```
    @objc func unminimize() -> Bool

    /// Raise this window to the front
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.allWindows()[0]
    /// win.raise()
    /// ```
    @objc func raise() -> Bool

    /// Toggle fullscreen mode
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.toggleFullscreen()
    /// ```
    @objc func toggleFullscreen() -> Bool

    /// Close this window
    /// - Returns: true if successful
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.close()
    /// ```
    @objc func close() -> Bool

    /// Center the window in a screen's usable area
    ///
    /// The window keeps its size. By default it is centered on the screen holding most of it (`screen`).
    /// - Parameters:
    ///   - screen?: The screen to center the window on. Defaults to the window's own screen
    ///   - options?: How to move the window
    ///     - ensureInBounds?: {boolean} `true` to shrink the window to fit inside the screen's usable area, if it is bigger. Defaults to `false`
    ///     - duration?: {number} How many seconds to animate the move over. Defaults to `hs.window.animationDuration`; `0` moves it straight away
    /// - Returns: true if the window was moved (or, for an animated move, started moving), otherwise false
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.centerOnScreen()
    /// // Or on the next screen, fitting inside it, without animating
    /// win.centerOnScreen(win.screen.next(), { ensureInBounds: true, duration: 0 })
    /// ```
    @objc func centerOnScreen(_ screen: HSScreen?, _ options: [String: Any]?) -> Bool

    // MARK: - Neighbouring windows

    /// The windows to the right of this one, nearest first
    ///
    /// Windows straight ahead are preferred to nearer windows off to the side.
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: {HSWindow[]} The windows to the right of this one, nearest first
    /// - Example:
    /// ```js
    /// const next = hs.window.focusedWindow()?.windowsToEast()[0]
    /// if (next) console.log("Next window east: " + next.title)
    /// ```
    @objc func windowsToEast(_ options: [String: Any]?) -> [HSWindow]

    /// Focuses the nearest window to the right of this one
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: `true` if a window was focused, `false` if there was none to focus
    /// - Example:
    /// ```js
    /// hs.hotkey.bind(["cmd", "ctrl"], "right", () => {
    ///     hs.window.focusedWindow()?.focusWindowEast({ frontmost: true })
    /// })
    /// ```
    @objc func focusWindowEast(_ options: [String: Any]?) -> Bool

    /// The windows to the left of this one, nearest first
    ///
    /// Windows straight ahead are preferred to nearer windows off to the side.
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: {HSWindow[]} The windows to the left of this one, nearest first
    /// - Example:
    /// ```js
    /// const next = hs.window.focusedWindow()?.windowsToWest()[0]
    /// if (next) console.log("Next window west: " + next.title)
    /// ```
    @objc func windowsToWest(_ options: [String: Any]?) -> [HSWindow]

    /// Focuses the nearest window to the left of this one
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: `true` if a window was focused, `false` if there was none to focus
    /// - Example:
    /// ```js
    /// hs.hotkey.bind(["cmd", "ctrl"], "left", () => {
    ///     hs.window.focusedWindow()?.focusWindowWest({ frontmost: true })
    /// })
    /// ```
    @objc func focusWindowWest(_ options: [String: Any]?) -> Bool

    /// The windows above this one, nearest first
    ///
    /// Windows straight ahead are preferred to nearer windows off to the side.
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: {HSWindow[]} The windows above this one, nearest first
    /// - Example:
    /// ```js
    /// const next = hs.window.focusedWindow()?.windowsToNorth()[0]
    /// if (next) console.log("Next window north: " + next.title)
    /// ```
    @objc func windowsToNorth(_ options: [String: Any]?) -> [HSWindow]

    /// Focuses the nearest window above this one
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: `true` if a window was focused, `false` if there was none to focus
    /// - Example:
    /// ```js
    /// hs.hotkey.bind(["cmd", "ctrl"], "up", () => {
    ///     hs.window.focusedWindow()?.focusWindowNorth({ frontmost: true })
    /// })
    /// ```
    @objc func focusWindowNorth(_ options: [String: Any]?) -> Bool

    /// The windows below this one, nearest first
    ///
    /// Windows straight ahead are preferred to nearer windows off to the side.
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: {HSWindow[]} The windows below this one, nearest first
    /// - Example:
    /// ```js
    /// const next = hs.window.focusedWindow()?.windowsToSouth()[0]
    /// if (next) console.log("Next window south: " + next.title)
    /// ```
    @objc func windowsToSouth(_ options: [String: Any]?) -> [HSWindow]

    /// Focuses the nearest window below this one
    /// - Parameter options?: How to choose the windows
    ///   - windows?: {HSWindow[]} The windows to choose from, e.g. those allowed by a window filter. Defaults to every window on screen. Windows that aren't on screen are always ignored
    ///   - frontmost?: {boolean} `true` to put windows that can be seen before windows hidden behind others
    ///   - strict?: {boolean} `true` to only consider windows within 45° of the direction, rather than anywhere on that side of this window
    /// - Returns: `true` if a window was focused, `false` if there was none to focus
    /// - Example:
    /// ```js
    /// hs.hotkey.bind(["cmd", "ctrl"], "down", () => {
    ///     hs.window.focusedWindow()?.focusWindowSouth({ frontmost: true })
    /// })
    /// ```
    @objc func focusWindowSouth(_ options: [String: Any]?) -> Bool

    // MARK: - Screenshot

    /// Capture the current on-screen contents of this window as an image.
    ///
    /// Requires **Screen Recording** permission.
    ///
    /// - Parameter keepTransparency?: Whether to preserve the window's alpha channel. If `false` (the default), transparent regions are filled with an opaque black background.
    /// - Returns: {Promise<HSImage>} Resolves with the captured image, or rejects if the capture fails (e.g. permission denied, or the window could no longer be located).
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// win.snapshot().then(img => img.saveToFile("/tmp/window.png"))
    /// ```
    @objc func snapshot(_ keepTransparency: Bool) -> JSPromise?

    // MARK: - Advanced

    /// Get the underlying AXElement
    /// - Returns: The accessibility element for this window
    /// - Example:
    /// ```js
    /// const win = hs.window.focusedWindow()
    /// const ax = win.axElement()
    /// ```
    @objc func axElement() -> HSAXElement

    /// Returns a plain object describing this window, for JSON serialisation
    ///
    /// `JSON.stringify()` calls this automatically, so you rarely need to call it yourself.
    /// - Returns: {{id: number, pid: number, title: string | null, application: string | null, frame: HSRect | null, isMinimized: boolean, isFullscreen: boolean, isStandard: boolean, role: string | null, subrole: string | null}} An object with the values of the window's properties of the same names, except `application`, which is the name of the window's application. Values that can't be read are `null`
    /// - Example:
    /// ```js
    /// console.log(JSON.stringify(hs.window.focusedWindow()))
    /// ```
    @objc func toJSON() -> [String: Any]
}

@_documentation(visibility: private)
@objc class HSWindow: NSObject, HSWindowAPI {
    @objc var typeName = "HSWindow"

    @objc func toString() -> String {
        return "<\(typeName): \(title ?? "untitled")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    @objc func toJSON() -> [String: Any] {
        [
            "id": id,
            "pid": pid,
            "title": title.orNSNull,
            "application": (application?.name).orNSNull,
            "frame": frame.orNSNull,
            "isMinimized": isMinimized,
            "isFullscreen": isFullscreen,
            "isStandard": isStandard,
            "role": role.orNSNull,
            "subrole": subrole.orNSNull,
        ]
    }

    /// The window's accessibility element. Some apps (e.g. Qt ones, like Zoom) replace a window's
    /// element while the window lives on, so `AXObjectCache` hands a window the newest one it finds
    private(set) var element: UIElement
    let app: NSRunningApplication
    var id: Int = -1

    init(element: UIElement, app: NSRunningApplication) {
        self.element = element
        self.app = app

        self.id = Int(element.windowID)

        super.init()
    }

    /// For a window whose ID is already known, which also keeps working for a window that has
    /// gone, whose ID can no longer be read from its element
    init(element: UIElement, app: NSRunningApplication, id: Int) {
        self.element = element
        self.app = app
        self.id = id
        super.init()
    }

    isolated deinit {
        // Nothing here may ask the window's application anything: the window has usually gone
        // by now, and an application that's slow to answer would hold up the main thread
        AKGarbage("deinit of HSWindow: window \(id) of \(app.localizedName ?? "unknown")")
    }

    /// Switches to a newer element found for this window, if it's a different one. A newer
    /// element that no longer reports a window ID (e.g. one held since before the app replaced
    /// it) doesn't replace one that still does.
    func adoptElement(_ newElement: UIElement) {
        guard !CFEqual(newElement.element, element.element) else { return }
        if newElement.windowID == 0, element.windowID != 0 {
            return
        }
        AKDebug("HSWindow: window \(id) of \(app.localizedName ?? "unknown") has a new accessibility element")
        element = newElement
    }

    // MARK: - Basic Properties

    @objc var title: String? {
        do {
            return try element.attribute(.title)
        } catch {
            AKDebug("HSWindow: couldn't read the title of window \(id) of \(app.localizedName ?? "unknown"): \(error)")
            return nil
        }
    }

    @objc var application: HSApplication? {
        return AXObjectCache.shared.application(for: app)
    }

    @objc var pid: Int {
        let pid = try? Int(element.pid())
        return pid ?? -1
    }

    // MARK: - Window State

    @objc var isMinimized: Bool {
        get {
            let minimized: Bool? = try? element.attribute(.minimized)
            return minimized ?? false
        }
        set {
            WindowAnimator.shared.finish(windowID: id, snap: true)
            do {
                try element.setAttribute(.minimized, value: newValue)
            } catch {
                AKError("Failed to set minimized: \(error.localizedDescription)")
            }
        }
    }

    @objc var isVisible: Bool {
        return !isMinimized && !app.isHidden
    }

    @objc var isFocused: Bool {
        guard keyboardFocusedApplication()?.resolvedPID == app.resolvedPID,
              let axApp = Application(resolving: app),
              let focused: UIElement = try? axApp.attribute(.focusedWindow) else {
            return false
        }
        return focused == element
    }

    @objc var isFullscreen: Bool {
        get {
            let fullscreen: Bool? = try? element.attribute(.fullScreen)
            return fullscreen ?? false
        }
        set {
            WindowAnimator.shared.finish(windowID: id, snap: true)
            do {
                try element.setAttribute(.fullScreen, value: newValue)
            } catch {
                AKError("Failed to set fullscreen: \(error.localizedDescription)")
            }
        }
    }

    @objc var isStandard: Bool {
        let isMinimized: Bool = (try? element.attribute(.minimized)) ?? false
        return Self.likelySubrole(of: element, isMinimized: isMinimized, isAppHidden: app.isHidden) == UIElement.Role.Subrole.standardWindow.rawValue
    }

    /// A window's subrole, allowing for macOS reporting every minimized or hidden window as an
    /// `AXDialog`: such a window that can still be minimized is taken to be a standard window, as
    /// dialogs can't be minimized (their minimize button is disabled, or they have none). One
    /// that can't be minimized either can't be told apart from a dialog until it's shown again.
    /// - Parameters:
    ///   - element: The window's accessibility element
    ///   - isMinimized: Whether the window is minimized
    ///   - isAppHidden: Whether its application is hidden
    nonisolated static func likelySubrole(of element: UIElement, isMinimized: Bool, isAppHidden: Bool) -> String? {
        let subrole: String? = try? element.attribute(.subrole)
        guard subrole == UIElement.Role.Subrole.dialog.rawValue, isMinimized || isAppHidden,
              let minimizeButton: UIElement = try? element.attribute(.minimizeButton),
              (try? minimizeButton.attribute(.enabled) as Bool?) == true else {
            return subrole
        }
        return UIElement.Role.Subrole.standardWindow.rawValue
    }

    @objc var role: String? {
        WindowRole.role(of: element)
    }

    @objc var subrole: String? {
        try? element.attribute(.subrole)
    }

    // MARK: - Geometry

    @objc var position: HSPoint? {
        get {
            if let target = WindowAnimator.shared.targetFrame(forWindowID: id) {
                return target.origin.toBridge()
            }
            guard let pos: CGPoint = try? element.attribute(.position) else {
                return nil
            }
            return pos.toBridge()
        }
        set {
            guard let newValue = newValue else {
                return
            }

            WindowAnimator.shared.finish(windowID: id, snap: true)
            do {
                try withEnhancedUserInterfaceDisabled {
                    try element.setAttribute(.position, value: newValue.point)
                }
            } catch {
                AKError("Failed to set position: \(error.localizedDescription)")
            }
        }
    }

    @objc var size: HSSize? {
        get {
            if let target = WindowAnimator.shared.targetFrame(forWindowID: id) {
                return target.size.toBridge()
            }
            guard let sz: CGSize = try? element.attribute(.size) else {
                return nil
            }
            return sz.toBridge()
        }
        set {
            guard let newValue = newValue else {
                return
            }

            WindowAnimator.shared.finish(windowID: id, snap: true)
            do {
                try withEnhancedUserInterfaceDisabled {
                    try element.setAttribute(.size, value: newValue.size)
                }
            } catch {
                AKError("Failed to set size: \(error.localizedDescription)")
            }
        }
    }

    @objc var frame: HSRect? {
        get {
            return currentFrame?.toBridge()
        }
        set {
            guard let newValue = newValue else {
                return
            }

            _ = moveAndResize(newValue)
        }
    }

    /// The window's frame, or the frame it's animating to
    private var currentFrame: CGRect? {
        if let target = WindowAnimator.shared.targetFrame(forWindowID: id) {
            return target
        }
        return try? element.attribute(.frame)
    }

    @objc func moveAndResize(_ frame: HSRect, _ duration: Double = .nan) -> Bool {
        // A left-out duration arrives from JavaScript as NaN.
        let duration = duration.isNaN ? WindowAnimator.shared.defaultDuration : duration
        if duration > 0, duration.isFinite, id > 0 {
            do {
                try WindowAnimator.shared.animate(element: element, pid: app.resolvedPID, windowID: id,
                                                  to: frame.rect, duration: duration)
                return true
            } catch {
                AKError("Failed to animate frame: \(error.localizedDescription)")
                return false
            }
        }

        // Leave the window where it is, as it's about to be moved anyway.
        WindowAnimator.shared.finish(windowID: id, snap: false)
        do {
            try withEnhancedUserInterfaceDisabled {
                try element.setFrameAcrossScreens(frame.rect)
            }
            return true
        } catch {
            AKError("Failed to set frame: \(error.localizedDescription)")
            return false
        }
    }

    /// Runs `body` with the owning application's `AXEnhancedUserInterface` turned off, then restores it.
    ///
    /// Applications turn this on when an assistive client (VoiceOver, some window managers, etc.) asks
    /// them to, and while it is on, many of them (Chromium and Electron ones in particular) animate
    /// frame changes, apply them slowly, or end up at the wrong size. Hammerspoon 1 used the same
    /// workaround: https://github.com/Hammerspoon/hammerspoon/issues/3224
    private func withEnhancedUserInterfaceDisabled(_ body: () throws -> Void) rethrows {
        let appElement = UIElement(AXUIElementCreateApplication(app.resolvedPID))
        let enhanced: Bool? = try? appElement.attribute(.enhancedUserInterface)
        let wasEnhanced = enhanced ?? false

        if wasEnhanced {
            try? appElement.setAttribute(.enhancedUserInterface, value: false)
        }
        defer {
            if wasEnhanced {
                do {
                    try appElement.setAttribute(.enhancedUserInterface, value: true)
                } catch {
                    AKError("Failed to restore AXEnhancedUserInterface for \(app.localizedName ?? "pid \(app.resolvedPID)"): \(error.localizedDescription)")
                }
            }
        }

        try body()
    }

    @objc var screen: HSScreen? {
        guard let windowAX = currentFrame else { return nil }
        return Self.screen(containing: windowAX).map { HSScreen(screen: $0) }
    }

    /// The screen holding most of a frame (top-left origin)
    static func screen(containing windowAX: CGRect) -> NSScreen? {
        // AX frames have top-left origin, y-down. NSScreen.frame has bottom-left origin, y-up.
        // Flip the window frame into macOS coordinates so it can be intersected with screen frames.
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        let primaryH = screens[0].frame.height
        let windowMac = CGRect(x: windowAX.origin.x,
                               y: primaryH - windowAX.origin.y - windowAX.height,
                               width: windowAX.width,
                               height: windowAX.height)

        return screens.max {
            let aInter = $0.frame.intersection(windowMac)
            let bInter = $1.frame.intersection(windowMac)
            let aArea = aInter.isNull ? 0 : aInter.width * aInter.height
            let bArea = bInter.isNull ? 0 : bInter.width * bInter.height
            return aArea < bArea
        }
    }

    @objc func moveToScreen(_ screen: HSScreen, _ options: [String: Any]?) -> Bool {
        guard let windowFrame = currentFrame,
              let sourceScreen = Self.screen(containing: windowFrame) else {
            AKError("HSWindow.moveToScreen(): couldn't find the window's frame or screen")
            return false
        }
        let resize = options?["resize"] as? Bool ?? true
        let ensureInBounds = options?["ensureInBounds"] as? Bool ?? false
        let duration = (options?["duration"] as? NSNumber)?.doubleValue ?? .nan

        let target = Self.frame(windowFrame,
                                movedFrom: HSScreen(screen: sourceScreen).frame.rect,
                                to: screen.frame.rect,
                                resize: resize,
                                ensureInBounds: ensureInBounds)
        return moveAndResize(target.toBridge(), duration)
    }

    /// Where a window with `frame` on a screen whose usable area is `source` goes on a screen
    /// whose usable area is `destination` (all with a top-left origin), as `moveToScreen()` says
    nonisolated static func frame(_ frame: CGRect, movedFrom source: CGRect, to destination: CGRect,
                                  resize: Bool, ensureInBounds: Bool) -> CGRect {
        guard source.width > 0, source.height > 0 else { return frame }
        let scaleX = destination.width / source.width
        let scaleY = destination.height / source.height

        var result: CGRect
        if resize {
            result = CGRect(x: destination.minX + (frame.minX - source.minX) * scaleX,
                            y: destination.minY + (frame.minY - source.minY) * scaleY,
                            width: frame.width * scaleX,
                            height: frame.height * scaleY)
        } else {
            let centerX = destination.minX + (frame.midX - source.minX) * scaleX
            let centerY = destination.minY + (frame.midY - source.minY) * scaleY
            result = CGRect(x: centerX - frame.width / 2, y: centerY - frame.height / 2,
                            width: frame.width, height: frame.height)
        }

        if ensureInBounds {
            result.size.width = min(result.width, destination.width)
            result.size.height = min(result.height, destination.height)
            result.origin.x = min(max(result.minX, destination.minX), destination.maxX - result.width)
            result.origin.y = min(max(result.minY, destination.minY), destination.maxY - result.height)
        }

        return CGRect(x: result.minX.rounded(), y: result.minY.rounded(),
                      width: result.width.rounded(), height: result.height.rounded())
    }

    // MARK: - Spaces

    @objc var spaces: [HSSpace] {
        HSSpaces.shared.spaces(forWindowID: id)
    }

    @objc func moveToSpace(_ space: HSSpace) -> JSPromise? {
        WindowAnimator.shared.finish(windowID: id, snap: true)
        return HSSpaces.shared.moveWindow(id, toSpace: space, function: "HSWindow.moveToSpace()")
    }

    // MARK: - Actions

    /// Pending re-assertion of the window focused most recently. See `focus()`.
    private static var focusReassertion: Task<Void, Never>?

    /// Drops the pending re-assertion of the window focused most recently, for when focus has
    /// moved elsewhere by other means: moving that window to another space hands focus to another
    /// window, which the re-assertion could otherwise take back (#590).
    static func cancelFocusReassertion() {
        focusReassertion?.cancel()
        focusReassertion = nil
    }

    @objc func focus() -> Bool {
        let previousMainID = AXObjectCache.shared.application(for: app).mainWindow?.id

        let madeMain = becomeMain()
        let broughtToFront = bringToFront()

        // The application finishes coming to the front after this returns, and some then take main
        // status away from the window again: Finder gives it to the desktop
        // (https://github.com/Hammerspoon/hammerspoon/issues/581), and Google Chrome puts its
        // previous main window back (#356). So assert it again once that has settled. 0.3s comes
        // from Hammerspoon 1.
        Self.focusReassertion?.cancel()
        // Captures self strongly: callers typically don't keep the window object around.
        Self.focusReassertion = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            Self.focusReassertion = nil
            // A main window that is neither this one nor the one the application had before means
            // the user (or another script) has chosen another window since; don't undo that.
            // The desktop isn't an AX window, so Finder taking main status for it still gets here.
            if let current = AXObjectCache.shared.application(for: self.app).mainWindow,
               current.id > 0, current.id != self.id, current.id != previousMainID {
                return
            }
            _ = self.becomeMain()
            // Google Chrome ignores AXMain here and keeps its previous window key (#510), and
            // the key-window events bringToFront() posted can lose to the app's own activation
            // or to an earlier focus()'s events, so post them again. Not to a background app,
            // which the user has since left.
            if self.id > 0, self.app.isActive {
                _ = HSWindowMakeKey(self.app.resolvedPID, CGWindowID(self.id))
            }
        }
        _ = becomeMain()

        return madeMain && broughtToFront
    }

    /// Makes the application frontmost with this window in front, and none of its other windows.
    private func bringToFront() -> Bool {
        // SkyLight activates the application through this window. SetFrontProcessWithOptions can't
        // be told which window to bring forward and picks the application's last used one, which
        // can be on another display (#488).
        if id > 0, HSWindowBringToFront(app.resolvedPID, CGWindowID(id)) {
            // Activating the app through the window doesn't make it key: Google Chrome keeps its
            // last used window key (#510), and making the window main through AX doesn't change
            // that. AltTab and yabai post these events too.
            if !HSWindowMakeKey(app.resolvedPID, CGWindowID(id)) {
                AKDebug("HSWindow.focus(): couldn't post the key-window events")
            }
            _ = raise()
            return true
        }
        // Mirrors Hammerspoon 1: the window must already be main, because only one window is raised.
        AKDebug("HSWindow.focus(): SkyLight activation unavailable, falling back to SetFrontProcessWithOptions")
        return app.setFrontmost(allWindows: false)
    }

    @objc func becomeMain() -> Bool {
        do {
            try element.setAttribute(.main, value: true)
            return true
        } catch {
            AKError("Failed to make window main: \(error.localizedDescription)")
            return false
        }
    }

    @objc func minimize() -> Bool {
        WindowAnimator.shared.finish(windowID: id, snap: true)
        do {
            try element.setAttribute(.minimized, value: true)
            return true
        } catch {
            AKError("Failed to minimize window: \(error.localizedDescription)")
            return false
        }
    }

    @objc func unminimize() -> Bool {
        do {
            try element.setAttribute(.minimized, value: false)
            return true
        } catch {
            AKError("Failed to unminimize window: \(error.localizedDescription)")
            return false
        }
    }

    @objc func raise() -> Bool {
        do {
            try element.performAction(.raise)
            return true
        } catch {
            AKError("Failed to raise window: \(error.localizedDescription)")
            return false
        }
    }

    @objc func toggleFullscreen() -> Bool {
        isFullscreen = !isFullscreen
        return true
    }

    @objc func close() -> Bool {
        WindowAnimator.shared.finish(windowID: id, snap: false)
        do {
            // First try the AXPress action on the close button
            if let closeButton: UIElement = try? element.attribute(.closeButton) {
                try closeButton.performAction(.press)
                return true
            }

            // Fallback: Try AXCancel action
            try element.performAction(.cancel)
            return true
        } catch {
            AKError("Failed to close window: \(error.localizedDescription)")
            return false
        }
    }

    @objc func centerOnScreen(_ screen: HSScreen?, _ options: [String: Any]?) -> Bool {
        guard let windowFrame = currentFrame else {
            AKError("HSWindow.centerOnScreen(): couldn't find the window's frame")
            return false
        }
        // The window's own screen, not the main one (#625). HSScreen.frame is the usable area in
        // the same top-left coordinates as the window's frame.
        guard let destination = screen?.frame.rect
                ?? Self.screen(containing: windowFrame).map({ HSScreen(screen: $0).frame.rect }) else {
            AKError("HSWindow.centerOnScreen(): couldn't find the window's screen")
            return false
        }
        let ensureInBounds = options?["ensureInBounds"] as? Bool ?? false
        let duration = (options?["duration"] as? NSNumber)?.doubleValue ?? .nan

        let target = Self.frame(windowFrame, centeredIn: destination, ensureInBounds: ensureInBounds)
        return moveAndResize(target.toBridge(), duration)
    }

    /// Where a window with `frame` goes when centered in a screen whose usable area is `destination`
    /// (both with a top-left origin), as `centerOnScreen()` says
    nonisolated static func frame(_ frame: CGRect, centeredIn destination: CGRect, ensureInBounds: Bool) -> CGRect {
        var size = frame.size
        if ensureInBounds {
            size.width = min(size.width, destination.width)
            size.height = min(size.height, destination.height)
        }
        return CGRect(x: (destination.minX + (destination.width - size.width) / 2).rounded(),
                      y: (destination.minY + (destination.height - size.height) / 2).rounded(),
                      width: size.width.rounded(),
                      height: size.height.rounded())
    }

    // MARK: - Screenshot

    @objc func snapshot(_ keepTransparency: Bool = false) -> JSPromise? {
        guard id > 0, let windowID = CGWindowID(exactly: id) else {
            return JSEngine.shared.createPromise { holder in
                Task.detached {
                    await holder.rejectWithMessage("hs.window.snapshot: window has no valid ID")
                }
            }
        }
        return captureWindowSnapshot(windowID: windowID, keepTransparency: keepTransparency)
    }

    // MARK: - Advanced

    // MARK: - Neighbouring windows

    @objc func windowsToEast(_ options: [String: Any]?) -> [HSWindow] {
        neighbours(.east, options)
    }

    @objc func focusWindowEast(_ options: [String: Any]?) -> Bool {
        focusFirst(neighbours(.east, options))
    }

    @objc func windowsToWest(_ options: [String: Any]?) -> [HSWindow] {
        neighbours(.west, options)
    }

    @objc func focusWindowWest(_ options: [String: Any]?) -> Bool {
        focusFirst(neighbours(.west, options))
    }

    @objc func windowsToNorth(_ options: [String: Any]?) -> [HSWindow] {
        neighbours(.north, options)
    }

    @objc func focusWindowNorth(_ options: [String: Any]?) -> Bool {
        focusFirst(neighbours(.north, options))
    }

    @objc func windowsToSouth(_ options: [String: Any]?) -> [HSWindow] {
        neighbours(.south, options)
    }

    @objc func focusWindowSouth(_ options: [String: Any]?) -> Bool {
        focusFirst(neighbours(.south, options))
    }

    /// The windows in `direction`, chosen as `options` (see `windowsToEast()`) says
    private func neighbours(_ direction: WindowNeighbours.Direction, _ options: [String: Any]?) -> [HSWindow] {
        let candidates = (options?["windows"] as? [Any])?.compactMap { $0 as? HSWindow }
        let frontmost = options?["frontmost"] as? Bool ?? false
        let strict = options?["strict"] as? Bool ?? false
        return WindowNeighbours.windows(from: self, in: direction, candidates: candidates, frontmost: frontmost, strict: strict)
    }

    /// Focuses the first of `windows` that can be focused
    private func focusFirst(_ windows: [HSWindow]) -> Bool {
        windows.contains { $0.focus() }
    }

    @objc func axElement() -> HSAXElement {
        return HSAXElement(element: element)
    }
}
