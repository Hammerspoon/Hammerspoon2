//
//  HSUIWindow.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import JavaScriptCore
import AppKit
import SwiftUI

/// # HSUIWindow
///
/// **A custom window with declarative UI building**
///
/// `HSUIWindow` allows you to create custom windows with a SwiftUI-like
/// declarative syntax. Build interfaces using shapes, text, images, and layout containers.
///
/// ** Note: ** A shown window stays on screen, with its callbacks, until it's hidden or destroyed,
/// even if you don't keep a reference to it. Clicking the macOS close button only **hides** the
/// window (firing the `onHide()` callback, if you have one configured) — it does not destroy the
/// window while you hold a reference to it in JavaScript, so you can show it again. Call
/// `destroy()` explicitly (for example from within an `onHide()` handler) if you want to release
/// it sooner. See `onShow()`, `onHide()`, and `onDestroy()` below for the full set of lifecycle
/// callbacks.
///
/// ## Building UI Elements
///
/// - **Shapes**: `rectangle()`, `circle()`
/// - **Text**: `text(content)`
/// - **Buttons**: `button(label)` — uses SwiftUI's native Button for press-state feedback
/// - **Images**: `image(imageValue)`
/// - **Video**: `video(videoValue)`
/// - **Layout**: `vstack()`, `hstack()`, `zstack()`, `spacer()`
///
/// ## Modifying Elements
///
/// - **Shape modifiers**: `fill()`, `stroke()`, `strokeWidth()`, `cornerRadius()`
/// - **Text modifiers**: `font()`, `foregroundColor()`
/// - **Image modifiers**: `resizable()`, `aspectRatio(mode)`
/// - **Layout modifiers**: `frame()`, `opacity()`, `padding()`, `spacing()`
///
/// ## Examples
///
/// **Simple window with text and shapes:**
/// ```javascript
/// hs.ui.window({x: 100, y: 100, w: 300, h: 200})
///     .vstack()
///         .spacing(10)
///         .padding(20)
///         .text("Dashboard")
///             .font(HSFont.largeTitle())
///             .foregroundColor("#FFFFFF")
///         .rectangle()
///             .fill("#4A90E2")
///             .cornerRadius(10)
///             .frame({w: "90%", h: 80})
///     .end()
///     .backgroundColor("#2C3E50")
///     .show();
/// ```
///
/// **Window with image:**
/// ```javascript
/// const img = HSImage.fromPath("~/Pictures/photo.jpg")
/// hs.ui.window({x: 100, y: 100, w: 400, h: 300})
///     .vstack()
///         .padding(20)
///         .image(img)
///             .resizable()
///             .aspectRatio("fit")
///             .frame({w: 360, h: 240})
///     .end()
///     .show();
/// ```
@objc protocol HSUIWindowAPI: HSTypeAPI, JSExport {
    // MARK: Window Management

    /// Show the window, bringing it to the front and restoring it if it's minimized
    /// - Note: A shown window, and its callbacks, stay alive until it's hidden, closed or destroyed, even if you don't keep a reference to it
    /// - Returns: Self for chaining
    @objc func show() -> HSUIWindow

    /// Hide the window without destroying it
    /// - Note: The window and its contents are kept, so `show()` puts the same window back where it was. Call `destroy()` to release them.
    @objc func hide()

    /// Destroy the window
    @objc func destroy()

    /// Set a callback to fire after the window is shown
    /// - Parameter callback: {() => void} A JavaScript function called after the window becomes visible
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 300, h: 200})
    ///     .text("Hello")
    ///     .onShow(() => console.log("Window shown"))
    ///     .show()
    /// ```
    @objc func onShow(_ callback: JSFunction) -> HSUIWindow

    /// Set a callback to fire when the window is hidden
    ///
    /// Fires when `hide()` is called, **and** when the user clicks the macOS close
    /// button — clicking that button only hides the window from Hammerspoon's
    /// perspective (see the class-level note above), so this is the callback that reacts
    /// to it. Does not fire when the window is destroyed via `destroy()` — use
    /// `onDestroy()` for that.
    ///
    /// - Parameter callback: {() => void} A JavaScript function called after the window is hidden
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// const win = hs.ui.window({x: 100, y: 100, w: 300, h: 200})
    ///     .text("Hello")
    ///     .onHide(() => console.log("Window hidden (via hide() or the close button)"))
    ///     .show()
    /// ```
    @objc func onHide(_ callback: JSFunction) -> HSUIWindow

    /// Set a callback to fire after the window is destroyed via `destroy()`
    ///
    /// Only fires when `destroy()` is called explicitly — whether directly, or from
    /// within an `onHide()` handler. It does **not** fire when the user clicks the macOS
    /// close button by itself; that only hides the window, so use `onHide()` to react to
    /// the button click, and call `destroy()` from that handler if you also want to
    /// release the window.
    ///
    /// - Parameter callback: {() => void} A JavaScript function called after the window is destroyed
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// const win = hs.ui.window({x: 100, y: 100, w: 300, h: 200})
    ///     .text("Hello")
    ///     .onDestroy(() => console.log("Window destroyed"))
    ///     .show()
    /// win.destroy()
    /// ```
    @objc func onDestroy(_ callback: JSFunction) -> HSUIWindow

    /// Move and/or resize the window
    ///
    /// Works on borderless windows too, and needs no Accessibility permission. Can be called
    /// before or after `show()`.
    /// - Note: Elements given a percentage or `fill` in `frame()`, and those that fill by default
    ///   (shapes and web views without a `frame()`), follow the new size. Elements with a fixed
    ///   size keep it, and the window won't become smaller than its content needs: it stops at that
    ///   size instead. `getFrame()` gives the frame the window ended up with.
    /// - Parameter rect: {HSRect | {x?: number, y?: number, w?: number, h?: number}} An HSRect or a `{x, y, w, h}` dictionary for the whole window, title bar included, in the same screen coordinates as `hs.ui.window()` and `hs.screen`. Any keys left out of a dictionary keep their current value
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// const win = hs.ui.window({x: 100, y: 100, w: 300, h: 200}).titled(false).text("Hello").show()
    /// win.setFrame({h: 400})          // grow downwards
    /// win.setFrame({x: 20, y: 40})    // move without resizing
    /// ```
    @objc func setFrame(_ rect: JSValue) -> HSUIWindow

    /// Get the window's frame
    ///
    /// Once the window is shown, this is where it actually is, which can differ from what was asked
    /// for: it's never smaller than its content needs, and the user may have moved or resized it.
    /// Before the first `show()`, it's the frame the window will be shown with, as long as the
    /// content fits.
    /// - Returns: An HSRect for the whole window, title bar included, in the same screen coordinates as `hs.ui.window()` and `hs.screen`
    /// - Example:
    /// ```js
    /// const win = hs.ui.window({x: 100, y: 100, w: 300, h: 200})
    ///     .rectangle().fill("#ff0000").frame({w: 300, h: 200})
    ///     .show()
    /// win.setFrame({w: 100, h: 100})
    /// console.log(win.getFrame().w)   // 300: the rectangle needs it
    /// ```
    @objc func getFrame() -> HSRect

    // MARK: Window Styling

    /// Show or hide the window's title bar
    ///
    /// By default windows have a title bar. Pass `false` to create a borderless window.
    /// `.closable()`, `.miniaturizable()`, and `.allowResize()` only take visual effect
    /// when the window is titled.
    ///
    /// - Parameter show: Pass `false` to make the window borderless
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// // Borderless floating overlay
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 300})
    ///     .titled(false)
    ///     .level("floating")
    ///     .show()
    /// ```
    @objc func titled(_ show: Bool) -> HSUIWindow

    /// Allow or prevent the window from taking keyboard focus
    ///
    /// By default a titled window can take keyboard focus and a borderless one (`.titled(false)`)
    /// cannot, so text fields and web views in a borderless window don't receive typing.
    /// Pass `true` to let a borderless window take focus, or `false` to keep a titled
    /// window from taking it. Can be called before or after `show()`; it changes whether
    /// the window can take focus, not whether it has it right now.
    ///
    /// Keystrokes only reach the window while Hammerspoon is the active application.
    /// Clicking the window activates Hammerspoon.
    ///
    /// - Parameter enable: Pass `true` to let the window take keyboard focus, `false` to prevent it
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// // Borderless window with a text field that accepts typing
    /// const webview = hs.ui.webview().loadHTML('<input type="text" autofocus>')
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 100})
    ///     .titled(false)
    ///     .allowKeyboardFocus(true)
    ///     .webview(webview)
    ///     .show()
    /// ```
    @objc func allowKeyboardFocus(_ enable: Bool) -> HSUIWindow

    /// Show or hide the close button on the window
    ///
    /// Requires `.titled(true)` to be visible. Enabled by default.
    ///
    /// - Parameter show: Pass `false` to hide the close button
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 800, h: 600})
    ///     .closable(false).show()
    /// ```
    @objc func closable(_ show: Bool) -> HSUIWindow

    /// Show or hide the miniaturize (yellow) button on the window
    ///
    /// Requires `.titled(true)` to be visible. Enabled by default.
    ///
    /// - Parameter show: Pass `false` to hide the miniaturize button
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 800, h: 600})
    ///     .miniaturizable(false).show()
    /// ```
    @objc func miniaturizable(_ show: Bool) -> HSUIWindow

    /// Allow or prevent the user from resizing the window
    ///
    /// Enabled by default. Only has a visual effect when `.titled(true)` is also set.
    ///
    /// - Parameter enable: Pass `false` to prevent the user from resizing the window
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 800, h: 600})
    ///     .allowResize(false).show()
    /// ```
    @objc func allowResize(_ enable: Bool) -> HSUIWindow

    /// Make the first click on the window act on its content
    ///
    /// Normally a click on a web view in a window that isn't focused, or while Hammerspoon isn't
    /// the active app, only focuses the window, and a second click is needed to press a button
    /// or follow a link on the page. With this enabled, that first click focuses the window and
    /// also reaches the page, which is what a floating panel or overlay usually wants. Elements
    /// such as `.button()` already take the first click either way. Off by default.
    ///
    /// - Parameter enable: Pass `true` to make the first click reach the window's content
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 300})
    ///     .titled(false)
    ///     .level("floating")
    ///     .acceptFirstClick(true)
    ///     .webview(hs.ui.webview().loadHTML("<button onclick='...'>Go</button>"))
    ///     .show()
    /// ```
    @objc func acceptFirstClick(_ enable: Bool) -> HSUIWindow

    /// Set the text shown in the window's title bar
    ///
    /// Only visible when `.titled(true)` is set (the default). Can be called before or after `show()`.
    ///
    /// - Parameter text: The title bar text
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 800, h: 600})
    ///     .windowTitle("My Browser").show()
    /// ```
    @objc func windowTitle(_ text: String) -> HSUIWindow

    /// Set the window stacking level
    ///
    /// Controls where this window sits in the macOS window hierarchy.
    /// Supported values:
    /// - `"normal"` — regular app window, sits with other app windows (default)
    /// - `"floating"` — floats above all normal windows
    /// - `"screenSaver"` — above the screen saver layer
    /// - `"dock"` — same level as the Dock
    /// - `"status"` — status bar level
    /// - `"popUpMenu"` — pop-up menu level
    ///
    /// Can be called before or after `show()`.
    ///
    /// - Parameter name: {"normal" | "floating" | "screenSaver" | "dock" | "status" | "popUpMenu"} The level name
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 800, h: 600})
    ///     .level("floating").show()
    /// ```
    @objc func level(_ name: String) -> HSUIWindow

    /// Set how the window behaves with Spaces, fullscreen apps and window cycling, from a single behavior name
    ///
    /// The names (which map to `NSWindow.CollectionBehavior`) are:
    /// - `"default"` — the system default
    /// - `"canJoinAllSpaces"` — appears on every Space
    /// - `"moveToActiveSpace"` — moves to the active Space when shown
    /// - `"managed"` — participates in Spaces and Exposé (the default for normal windows)
    /// - `"transient"` — floats in Spaces and is hidden by Exposé
    /// - `"stationary"` — unaffected by Exposé
    /// - `"participatesInCycle"` / `"ignoresCycle"` — whether ⌘` cycles to the window
    /// - `"fullScreenPrimary"` / `"fullScreenAuxiliary"` / `"fullScreenNone"` — how the window relates to fullscreen apps;
    ///   `"fullScreenAuxiliary"` lets it appear over another app's fullscreen Space
    /// - `"fullScreenAllowsTiling"` / `"fullScreenDisallowsTiling"` — whether it can be tiled in fullscreen
    ///
    /// Use `behaviorList()` to combine several. An unknown name is logged and leaves the behavior unchanged.
    /// Can be called before or after `show()`.
    ///
    /// - Parameter name: {"default" | "canJoinAllSpaces" | "moveToActiveSpace" | "managed" | "transient" | "stationary" | "participatesInCycle" | "ignoresCycle" | "fullScreenPrimary" | "fullScreenAuxiliary" | "fullScreenNone" | "fullScreenAllowsTiling" | "fullScreenDisallowsTiling"} The behavior name
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 200})
    ///     .behavior("canJoinAllSpaces")
    ///     .text("On every Space")
    ///     .show()
    /// ```
    @objc func behavior(_ name: String) -> HSUIWindow

    /// Set how the window behaves with Spaces, fullscreen apps and window cycling, from a combination of behavior names
    ///
    /// See `behavior()` for the names. Some can't be combined, because AppKit treats them as mutually exclusive:
    /// `"canJoinAllSpaces"` with `"moveToActiveSpace"`; any two of `"managed"`, `"transient"` and `"stationary"`;
    /// `"participatesInCycle"` with `"ignoresCycle"`; any two of the `"fullScreen…"` Primary/Auxiliary/None names;
    /// and `"fullScreenAllowsTiling"` with `"fullScreenDisallowsTiling"`. Combining them throws, leaving the
    /// behavior unchanged. Unknown names are logged and ignored. Can be called before or after `show()`.
    ///
    /// - Parameter names: {string[]} The behavior names to combine, or an empty array for the system default
    /// - Returns: Self for chaining
    /// - Throws: true
    /// - Example:
    /// ```js
    /// // An alert that appears above everything, including fullscreen apps, on every Space
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 200})
    ///     .level("screenSaver")
    ///     .behaviorList(["canJoinAllSpaces", "fullScreenAuxiliary"])
    ///     .text("Meeting starts now")
    ///     .show()
    /// ```
    @objc func behaviorList(_ names: JSArray<String>) -> HSUIWindow

    /// Set the window's background color
    ///
    /// By default the window has the standard macOS window background, which follows the system's
    /// light or dark appearance, as does text with no `foregroundColor()`. Pass `"clear"` for a
    /// transparent window, e.g. for an overlay. When you set a fixed color, also set the text
    /// colors, or text may be unreadable in one of the appearances.
    ///
    /// - Parameter colorValue: {string | HSColor} A hex color string (e.g. "#FF0000"), `"clear"` for a transparent background, or an HSColor object
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// // A transparent overlay: only the text is drawn
    /// hs.ui.window({x: 100, y: 100, w: 300, h: 80})
    ///     .titled(false)
    ///     .backgroundColor("clear")
    ///     .text("Recording").font(HSFont.largeTitle()).foregroundColor("#FF3B30")
    ///     .show()
    /// ```
    @objc func backgroundColor(_ colorValue: JSValue) -> HSUIWindow

    /// Give the window a Liquid Glass background
    ///
    /// The window's content sits on the same frosted, light-bending glass as the system's own
    /// panels, in a rounded rectangle that also clips the content to its corners, with the
    /// window's shadow following that shape. It adapts to light and dark mode, and to the
    /// Increase Contrast and Reduce Transparency accessibility settings, on its own.
    ///
    /// It's for borderless windows (`.titled(false)`), such as a floating panel or HUD: a window
    /// with a title bar logs a warning and keeps its usual background. To put a web view on the
    /// glass, turn off the web view's own background with `contentBackground(false)`, and leave
    /// the page's background transparent.
    ///
    /// This replaces any `backgroundColor()`, and `backgroundColor()` replaces the glass: the
    /// last one called wins. Call it before the window is first shown.
    ///
    /// - Parameter options?: How the glass looks
    ///   - cornerRadius?: {number} The radius of the glass's corners, in points. Defaults to 16
    ///   - style?: {"regular" | "clear"} `"regular"` (the default) frosts what's behind the window, for content that needs to stay legible over anything. `"clear"` is more transparent, for content over media
    ///   - tint?: {string | HSColor} A hex color string or HSColor object to tint the glass with. Use a translucent color, such as `"#0A84FF40"`, to keep the glass see-through
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// // A Spotlight-like panel: a web page on Liquid Glass
    /// const page = hs.ui.webview()
    ///     .contentBackground(false)
    ///     .loadHTML("<input placeholder='Search' autofocus style='font-size: 24px; width: 100%; background: transparent; border: none; outline: none'>")
    ///
    /// hs.ui.window({x: 400, y: 200, w: 600, h: 60})
    ///     .titled(false)
    ///     .level("floating")
    ///     .allowKeyboardFocus(true)
    ///     .acceptFirstClick(true)
    ///     .backgroundGlass({cornerRadius: 20})
    ///     .webview(page)
    ///     .show()
    /// ```
    @objc func backgroundGlass(_ options: JSValue) -> HSUIWindow

    // MARK: Shape Elements

    /// Add a rectangle shape
    /// - Returns: Self for chaining (apply modifiers like `fill()`, `frame()`)
    @objc func rectangle() -> HSUIWindow

    /// Add a circle shape
    /// - Returns: Self for chaining (apply modifiers like `fill()`, `frame()`)
    @objc func circle() -> HSUIWindow

    /// Add a text element
    /// - Parameter content: {string | HSString} The text to display — a plain JS string for static text,
    ///   or an `HSString` object (from `hs.ui.string()`) for reactive text
    /// - Returns: Self for chaining (apply modifiers like `font()`, `foregroundColor()`)
    @objc func text(_ content: JSValue) -> HSUIWindow

    /// Add an image element
    /// - Parameter imageValue: Image as HSImage object
    /// - Returns: Self for chaining (apply modifiers like `resizable()`, `aspectRatio()`, `frame()`)
    @objc func image(_ imageValue: HSImage) -> HSUIWindow

    /// Add a video element
    ///
    /// Renders a SwiftUI `VideoPlayer` for the given `HSVideo`. Keep a reference to the
    /// `HSVideo` object to control playback (`play()`, `pause()`, `seek()`, `volume`) after
    /// the window is shown.
    ///
    /// - Parameter videoValue: Video as an HSVideo object
    /// - Returns: Self for chaining (apply modifiers like `frame()`, `opacity()`)
    /// - Example:
    /// ```js
    /// const clip = HSVideo.fromURLs(["~/Movies/clip.mp4"])
    /// hs.ui.window({x: 100, y: 100, w: 640, h: 360})
    ///     .video(clip)
    ///         .frame({w: 640, h: 360})
    ///     .show()
    ///
    /// clip.play()
    /// ```
    @objc func video(_ videoValue: HSVideo) -> HSUIWindow

    /// Add a button element
    /// - Parameter label: {string | HSString} The button label — a plain JS string for static text,
    ///   or an `HSString` object (from `hs.ui.string()`) for reactive text
    /// - Returns: Self for chaining (apply `.fill()`, `.cornerRadius()`, `.font()`,
    ///   `.foregroundColor()`, `.frame()`, `.onClick()` etc.)
    @objc func button(_ label: JSValue) -> HSUIWindow

    // MARK: Layout Containers

    /// Begin a vertical stack (elements arranged top to bottom)
    ///
    /// There are two ways to fill a container. Either add its children after this call and close it
    /// with `end()`, or pass a function that adds them: it's called straight away with this window,
    /// and the container is closed automatically when it returns (or throws). Containers can be nested
    /// to any depth either way, and the two styles can be mixed. After a content function, the
    /// container itself is the current element, so modifiers chained after the call (`padding()`,
    /// `spacing()`) apply to it.
    ///
    /// - Parameter content?: {(window: HSUIWindow) => void} Adds the container's children; omit it to use `end()` instead
    /// - Returns: Self for chaining (call `end()` when done, unless `content` was given)
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 300, h: 200})
    ///     .vstack(w => w
    ///         .text("Dashboard")
    ///             .font(HSFont.largeTitle())
    ///         .hstack(w => w
    ///             .circle().fill("#E74C3C").frame({w: 20, h: 20})
    ///             .text("Offline")
    ///         )
    ///             .spacing(4)
    ///     )
    ///         .spacing(10)
    ///         .padding(20)
    ///     .show()
    /// ```
    @objc func vstack(_ content: JSFunction) -> HSUIWindow

    /// Begin a horizontal stack (elements arranged left to right)
    ///
    /// There are two ways to fill a container. Either add its children after this call and close it
    /// with `end()`, or pass a function that adds them: it's called straight away with this window,
    /// and the container is closed automatically when it returns (or throws). Containers can be nested
    /// to any depth either way, and the two styles can be mixed. After a content function, the
    /// container itself is the current element, so modifiers chained after the call (`padding()`,
    /// `spacing()`) apply to it.
    ///
    /// - Parameter content?: {(window: HSUIWindow) => void} Adds the container's children; omit it to use `end()` instead
    /// - Returns: Self for chaining (call `end()` when done, unless `content` was given)
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 300, h: 60})
    ///     .hstack(w => w
    ///         .text("Left")
    ///         .spacer()
    ///         .text("Right")
    ///     )
    ///         .padding(10)
    ///     .show()
    /// ```
    @objc func hstack(_ content: JSFunction) -> HSUIWindow

    /// Begin a z-stack (overlapping elements)
    ///
    /// There are two ways to fill a container. Either add its children after this call and close it
    /// with `end()`, or pass a function that adds them: it's called straight away with this window,
    /// and the container is closed automatically when it returns (or throws). Containers can be nested
    /// to any depth either way, and the two styles can be mixed. After a content function, the
    /// container itself is the current element, so modifiers chained after the call (`padding()`,
    /// `spacing()`) apply to it.
    ///
    /// - Parameter content?: {(window: HSUIWindow) => void} Adds the container's children; omit it to use `end()` instead
    /// - Returns: Self for chaining (call `end()` when done, unless `content` was given)
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 120, h: 120})
    ///     .zstack(w => w
    ///         .circle().fill("#4A90E2").frame({w: 100, h: 100})
    ///         .text("42").font(HSFont.largeTitle())
    ///     )
    ///     .show()
    /// ```
    @objc func zstack(_ content: JSFunction) -> HSUIWindow

    /// Add flexible spacing that expands to fill available space
    /// - Returns: Self for chaining
    @objc func spacer() -> HSUIWindow

    /// Embed a web browser element created with `hs.ui.webview()` (macOS 26+)
    ///
    /// The element fills the available space in the window layout.
    /// Keep a reference to the element to call navigation methods after the window is shown.
    ///
    /// - Parameter element: A `UIWebView` created via `hs.ui.webview()`
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// const wv = hs.ui.webview()
    ///     .toolbar(["back", "forward", "reload", "url"])
    ///     .loadURL("https://apple.com")
    ///
    /// hs.ui.window({x: 100, y: 100, w: 1024, h: 768})
    ///     .webview(wv)
    ///     .show()
    /// ```
    @available(macOS 26.0, *)
    @objc func webview(_ element: UIWebView) -> HSUIWindow

    /// End the current layout container
    /// - Returns: Self for chaining
    @objc func end() -> HSUIWindow

    // MARK: Shape Modifiers

    /// Fill a shape with a color
    /// - Parameter colorValue: {string | HSColor} A hex color string (e.g. "#FF0000") or an HSColor object
    /// - Returns: Self for chaining
    @objc func fill(_ colorValue: JSValue) -> HSUIWindow

    /// Add a stroke (border) to a shape
    /// - Parameter colorValue: {string | HSColor} A hex color string (e.g. "#FF0000") or an HSColor object
    /// - Returns: Self for chaining
    @objc func stroke(_ colorValue: JSValue) -> HSUIWindow

    /// Set the stroke width
    /// - Parameter width: Width in points
    /// - Returns: Self for chaining
    @objc func strokeWidth(_ width: Double) -> HSUIWindow

    /// Round the corners of a shape
    /// - Parameter radius: Corner radius in points
    /// - Returns: Self for chaining
    @objc func cornerRadius(_ radius: Double) -> HSUIWindow

    /// Set the frame (size) of an element
    ///
    /// A number of points is a fixed size, which the element keeps however the window is resized;
    /// the window can't be made smaller than its fixed-size content. A percentage, like `"50%"`, is
    /// that share of the element's stack (or of the window, for the window's outermost element),
    /// and follows it as the window is resized. Along a `vstack` or `hstack`, it's a share of the
    /// space left after the stack's spacing, so percentages that add up to 100% fill it exactly. `"fill"` (or `"100%"`) takes whatever space the
    /// stack has left over, shared evenly with any other elements that fill.
    ///
    /// A dimension left out keeps the element's own size: text and buttons take the size their
    /// text needs, images their image's size, and shapes fill the space they're offered.
    /// - Parameter dict: {{w?: number | string, h?: number | string}} The width and/or height, each a number of points, a percentage string like "50%", or "fill"
    /// - Returns: Self for chaining
    /// - Example:
    /// ```js
    /// hs.ui.window({x: 100, y: 100, w: 400, h: 300})
    ///     .vstack(w => w
    ///         .text("A header that keeps its size")
    ///         .rectangle().fill("#336699").frame({w: "50%", h: "fill"})
    ///         .button("OK").frame({w: 80})
    ///     )
    ///     .show()
    /// ```
    @objc func frame(_ dict: [String: Any]) -> HSUIWindow

    /// Set the opacity of an element
    /// - Parameter value: Opacity from 0.0 (transparent) to 1.0 (opaque)
    /// - Returns: Self for chaining
    @objc func opacity(_ value: Double) -> HSUIWindow

    // MARK: Text Modifiers

    /// Set the font for a text element
    /// - Parameter font: An HSFont object (e.g., `HSFont.title()`)
    /// - Returns: Self for chaining
    @objc func font(_ font: HSFont) -> HSUIWindow

    /// Set the text color
    /// - Parameter colorValue: {string | HSColor} A hex color string (e.g. "#FF0000") or an HSColor object
    /// - Returns: Self for chaining
    @objc func foregroundColor(_ colorValue: JSValue) -> HSUIWindow

    // MARK: Image Modifiers

    /// Make an image resizable (allows it to scale with frame size)
    /// - Returns: Self for chaining
    @objc func resizable() -> HSUIWindow

    /// Set the aspect ratio mode for an image
    /// - Parameter mode: "fit" (scales to fit within frame) or "fill" (scales to fill frame)
    /// - Returns: Self for chaining
    @objc func aspectRatio(_ mode: String) -> HSUIWindow

    // MARK: Layout Modifiers

    /// Add padding around a layout container
    /// - Parameter value: Padding in points
    /// - Returns: Self for chaining
    @objc func padding(_ value: Double) -> HSUIWindow

    /// Set spacing between elements in a stack
    /// - Parameter value: Spacing in points
    /// - Returns: Self for chaining
    @objc func spacing(_ value: Double) -> HSUIWindow

    // MARK: Interaction Callbacks

    /// Set a callback to fire when the element is clicked
    /// - Parameter callback: {() => void} A JavaScript function to call on click
    /// - Returns: Self for chaining
    @objc func onClick(_ callback: JSFunction) -> HSUIWindow

    /// Set a callback to fire when the cursor enters or leaves the element
    /// - Parameter callback: {(isHovering: boolean) => void} A JavaScript function called with `true` when the cursor enters and `false` when it leaves
    /// - Returns: Self for chaining
    @objc func onHover(_ callback: JSFunction) -> HSUIWindow
}

@MainActor
@objc class HSUIWindow: NSObject, HSUIWindowAPI, NSWindowDelegate, HSTrackedObject {
    @objc var typeName = "HSUIWindow"

    @objc func toString() -> String {
        return "<\(typeName): \(windowTitleText.isEmpty ? "untitled" : windowTitleText)>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }
    @objc let identifier = UUID().uuidString

    // Window properties
    /// The whole window's frame, title bar included, in Hammerspoon screen coordinates (`y = 0` at the top of the primary screen)
    private var windowFrame: CGRect
    private var nsWindow: NSWindow?
    // The standard window background, which follows the system appearance like Color.primary
    // (the default text color) does
    private var windowBackgroundColor = Color(nsColor: .windowBackgroundColor)
    // Set by backgroundGlass(), and cleared by backgroundColor(): the glass is drawn instead of
    // windowBackgroundColor, in a borderless window
    private var windowGlass: (glass: Glass, cornerRadius: CGFloat)?
    private weak var module: HSUIModule?

    // A shown window is active: it stays on screen, with its callbacks (and those of any web
    // views in it), until it's hidden, closed or destroyed, even if the user dropped their
    // reference to it. A hidden window nobody references can never be shown again, so it's
    // ordinary garbage.
    private(set) var isShown = false {
        didSet {
            module?.windows.setActive(self, isShown)
        }
    }
    // Counts calls to show(), so the deferred close handling can tell whether the window it was
    // told about has been shown again since.
    private var showCount = 0

    // Style configuration
    private var isTitled: Bool = true
    // nil leaves it to AppKit, which only lets titled windows become key
    private var canBecomeKeyOverride: Bool?
    private var isClosable: Bool = true
    private var isMiniaturizable: Bool = true
    private var isResizable: Bool = true
    private var acceptsFirstClick = false
    private var windowTitleText: String = ""
    private var windowLevelName: String = "normal"
    private var windowBehavior: NSWindow.CollectionBehavior = []

    // Lifecycle callbacks
    private var showCallback: JSCallback?
    private var hideCallback: JSCallback?
    private var destroyCallback: JSCallback?

    // Element tree
    private var rootElement: (any HSUIElement)?
    private var currentElement: (any HSUIElement)?
    private var containerStack: [any UIContainer] = []
    // While a container's content function runs, end() can't pop containerStack below this, so a
    // stray end() in the function can't close the container or the ones enclosing it.
    private var containerFloor = 0
    // Bumped by destroy(), so a content function that destroys the window can be detected.
    private var treeGeneration = 0

    /// The built element tree, for tests to check its shape.
    var rootElementForTesting: (any HSUIElement)? { rootElement }

    // Callbacks set with onClick()/onHover(), owned by this window, one per element and event.
    // See elementCallback().
    private enum ElementEvent { case click, hover }
    private struct ElementCallbackKey: Hashable {
        let element: ObjectIdentifier
        let event: ElementEvent
    }
    private var elementCallbacks: [ElementCallbackKey: JSCallback] = [:]

    // Type-erased refs to UIWebView elements (macOS 26+) for eager resource cleanup on destroy.
    private var embeddedWebViews: [AnyObject] = []

    // Initialization
    init(frame: CGRect, module: HSUIModule) {
        self.windowFrame = frame
        self.module = module
        super.init()
        module.windows.add(self)
    }

    convenience init(rect: JSValue, module: HSUIModule) {
        let x = rect.optionalNumber(forProperty: "x") ?? 0
        let y = rect.optionalNumber(forProperty: "y") ?? 0
        let w = rect.optionalNumber(forProperty: "w") ?? 200
        let h = rect.optionalNumber(forProperty: "h") ?? 200

        self.init(frame: CGRect(x: x, y: y, width: w, height: h), module: module)
    }

    isolated deinit {
        AKGarbage("deinit of HSUIWindow(\(identifier))")
        for cb in elementCallbacks.values { cb.detach(from: self) }

        // In the normal shutdown path destroy() has already been called, so nsWindow and
        // rootElement are nil and this is a no-op. In the unexpected edge case where the
        // object is freed without destroy() being called, dispatch AppKit cleanup to the
        // main thread without retaining self (capturing only the NSWindow and UUID values).
        guard let window = nsWindow else { return }
        DispatchQueue.main.async {
            window.contentView = nil
            window.delegate = nil
            window.close()
        }
    }

    // MARK: - Window Management

    @objc func show() -> HSUIWindow {
        guard let root = rootElement else {
            AKError("hs.ui.window: Cannot show window without content")
            return self
        }

        // The NSWindow is made on the first show() and kept until destroy(): hide() only orders it
        // out, so showing it again just orders it back in. Making a new one for each show() would
        // put the content's views into a second hierarchy while the hidden one still holds them,
        // which a web view's WebPage can't survive (#286).
        let window = nsWindow ?? makeWindow(root: root)
        // Grow the window to fit its content now, rather than on the next layout pass, so it
        // doesn't appear at the wrong size first and getFrame() is right straight away
        window.layoutIfNeeded()

        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()

        showCount += 1
        isShown = true

        _ = showCallback?.call(withArguments: [])

        return self
    }

    private func makeWindow(root: any HSUIElement) -> NSWindow {
        // windowFrame is the whole window, title bar included, so lay the content out in what's left
        let styleMask = resolvedStyleMask()
        let contentRect = NSWindow.contentRect(forFrameRect: windowFrame.flippedScreenCoordinates(), styleMask: styleMask)
        let window = HSUIWindowNSWindow(
            contentRect: contentRect,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )

        if windowGlass != nil && isTitled {
            // The title bar is drawn on the window's background, which the glass has to clear
            AKWarning("hs.ui.window: backgroundGlass() only works on a window with titled(false); using its background color instead")
        }
        let background: UICanvasBackground
        if let windowGlass, !isTitled {
            background = .glass(windowGlass.glass, cornerRadius: windowGlass.cornerRadius)
            // Only the glass is drawn, so the window server shapes the shadow to its corners
            window.backgroundColor = .clear
            window.hasShadow = true
        } else {
            background = .color(windowBackgroundColor)
            window.backgroundColor = NSColor(windowBackgroundColor)
        }
        let contentView = UICanvasView(element: root, background: background)
        window.contentView = NSHostingView(rootView: contentView)
        window.isOpaque = false
        window.level = resolvedLevel()
        window.canBecomeKeyOverride = canBecomeKeyOverride
        window.acceptsFirstClick = acceptsFirstClick
        window.collectionBehavior = windowBehavior
        window.isReleasedWhenClosed = false
        window.delegate = self
        if !windowTitleText.isEmpty {
            window.title = windowTitleText
        }

        nsWindow = window
        // Kept until destroy(), including while hidden
        JSExtraMemory.reportBackingStore(of: window)
        return window
    }

    @objc func hide() {
        guard isShown else { return }
        nsWindow?.orderOut(nil)
        isShown = false
        _ = hideCallback?.call(withArguments: [])
    }

    @objc func destroy() {
        guard nsWindow != nil || rootElement != nil else { return } // Already destroyed

        // Destroy embedded web views first to release their JS callbacks before the element
        // tree is released. This breaks JSValue → JSContext chains so the context can be freed.
        if #available(macOS 26.0, *) {
            for obj in embeddedWebViews { (obj as? UIWebView)?.destroy() }
        }
        embeddedWebViews.removeAll()

        // Release the element tree eagerly, along with the closures its elements hold for
        // onClick/onHover (the callbacks themselves are detached below).
        rootElement = nil
        currentElement = nil
        containerStack.removeAll()
        containerFloor = 0
        treeGeneration += 1
        isShown = false

        // Explicitly nil the contentView so UICanvasView (and any element closures it
        // holds) are released before AppKit's async window cleanup runs. That's on the next
        // pass of the main queue rather than now, as this is usually called from JS and the
        // views may hold the last references to an embedded web view's WebKit objects.
        if let window = nsWindow {
            releaseOutsideJavaScript(window)
            if let contentView = window.contentView { releaseOutsideJavaScript(contentView) }
        }
        nsWindow?.contentView = nil
        nsWindow?.delegate = nil
        nsWindow?.close()
        nsWindow = nil

        // Fire the onDestroy callback while still attached, then detach all lifecycle
        // callbacks to release the JSValues (and the JSContext they hold alive).
        _ = destroyCallback?.call(withArguments: [])
        showCallback?.detach(from: self)
        hideCallback?.detach(from: self)
        destroyCallback?.detach(from: self)
        showCallback = nil
        hideCallback = nil
        destroyCallback = nil
        for cb in elementCallbacks.values { cb.detach(from: self) }
        elementCallbacks.removeAll()
    }

    @objc func setFrame(_ rect: JSValue) -> HSUIWindow {
        let current = nsWindow?.frame.flippedScreenCoordinates() ?? windowFrame
        windowFrame = CGRect(
            x: rect.optionalNumber(forProperty: "x") ?? current.origin.x,
            y: rect.optionalNumber(forProperty: "y") ?? current.origin.y,
            width: rect.optionalNumber(forProperty: "w") ?? current.size.width,
            height: rect.optionalNumber(forProperty: "h") ?? current.size.height
        )
        nsWindow?.setFrame(windowFrame.flippedScreenCoordinates(), display: true)
        // AppKit keeps the window at least as big as its content needs, but only on the next
        // layout pass: do it now, so getFrame() reports where the window actually stopped
        nsWindow?.layoutIfNeeded()
        return self
    }

    @objc func getFrame() -> HSRect {
        // Content that changed size since the last layout pass may yet resize the window
        nsWindow?.layoutIfNeeded()
        return (nsWindow?.frame.flippedScreenCoordinates() ?? windowFrame).toBridge()
    }

    // MARK: - Lifecycle Callbacks

    @objc func onShow(_ callback: JSFunction) -> HSUIWindow {
        showCallback?.detach(from: self)
        showCallback = JSCallback(value: callback, owner: self)
        return self
    }

    @objc func onHide(_ callback: JSFunction) -> HSUIWindow {
        hideCallback?.detach(from: self)
        hideCallback = JSCallback(value: callback, owner: self)
        return self
    }

    @objc func onDestroy(_ callback: JSFunction) -> HSUIWindow {
        destroyCallback?.detach(from: self)
        destroyCallback = JSCallback(value: callback, owner: self)
        return self
    }

    // MARK: - NSWindowDelegate

    nonisolated func windowWillClose(_ notification: Notification) {
        // The user clicked the macOS close button. This only hides the window from
        // Hammerspoon's perspective — it does not destroy it — so it is analogous to
        // hide(), and we notify via onHide, not onDestroy.
        let closedShowing = MainActor.assumeIsolated { showCount }
        Task { @MainActor in
            // This is defered to a later tick of the runloop to run after the window has closed.
            // If the window was shown again in the meantime, that newer showing is still active
            // and must keep its pin.
            guard self.isShown, self.showCount == closedShowing else { return }
            self.isShown = false
            _ = self.hideCallback?.call(withArguments: [])
        }
    }

    // MARK: - Window Styling

    @objc func titled(_ show: Bool) -> HSUIWindow { isTitled = show; return self }
    @objc func allowKeyboardFocus(_ enable: Bool) -> HSUIWindow {
        canBecomeKeyOverride = enable
        (nsWindow as? HSUIWindowNSWindow)?.canBecomeKeyOverride = enable
        return self
    }
    @objc func closable(_ show: Bool) -> HSUIWindow { isClosable = show; return self }
    @objc func miniaturizable(_ show: Bool) -> HSUIWindow { isMiniaturizable = show; return self }
    @objc func allowResize(_ enable: Bool) -> HSUIWindow { isResizable = enable; return self }
    @objc func acceptFirstClick(_ enable: Bool) -> HSUIWindow {
        acceptsFirstClick = enable
        (nsWindow as? HSUIWindowNSWindow)?.acceptsFirstClick = enable
        return self
    }
    @objc func windowTitle(_ text: String) -> HSUIWindow {
        windowTitleText = text
        nsWindow?.title = text
        return self
    }

    @objc func level(_ name: String) -> HSUIWindow {
        windowLevelName = name
        nsWindow?.level = resolvedLevel()
        return self
    }

    @objc func behavior(_ name: String) -> HSUIWindow {
        guard let value = WindowCollectionBehavior.named[name] else {
            AKWarning("hs.ui.window: Unknown window behavior '\(name)'")
            return self
        }
        return setBehavior(value)
    }

    @objc func behaviorList(_ names: JSArray<String>) -> HSUIWindow {
        guard let names = convertJSArguments("HSUIWindow.behaviorList()", { try names.toArray(of: String.self, named: "names") }) else { return self }
        return setBehavior(WindowCollectionBehavior.combining(names, caller: "hs.ui.window"))
    }

    private func setBehavior(_ behavior: NSWindow.CollectionBehavior) -> HSUIWindow {
        guard WindowCollectionBehavior.validate(behavior, caller: "hs.ui.window") else { return self }
        windowBehavior = behavior
        nsWindow?.collectionBehavior = behavior
        return self
    }

    private func resolvedStyleMask() -> NSWindow.StyleMask {
        guard isTitled else { return [.borderless] }
        var mask: NSWindow.StyleMask = [.titled]
        if isClosable { mask.insert(.closable) }
        if isMiniaturizable { mask.insert(.miniaturizable) }
        if isResizable { mask.insert(.resizable) }
        return mask
    }

    private func resolvedLevel() -> NSWindow.Level {
        switch windowLevelName {
        case "normal":      return .normal
        case "floating":    return .floating
        case "screenSaver": return .screenSaver
        case "dock":        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        case "status":      return .statusBar
        case "popUpMenu":   return .popUpMenu
        default:
            AKWarning("hs.ui.window: Unknown level '\(windowLevelName)', using 'floating'")
            return .floating
        }
    }

    // MARK: - Background Styling

    @objc func backgroundColor(_ colorValue: JSValue) -> HSUIWindow {
        if let hsColor = HSColor.fromJSValue(colorValue) {
            windowBackgroundColor = hsColor.color
            windowGlass = nil
        } else {
            AKError("hs.ui.window: backgroundColor() requires a hex color string or HSColor object")
        }
        return self
    }

    /// The corner radius backgroundGlass() uses when none is asked for
    static let defaultGlassCornerRadius: CGFloat = 16

    @objc func backgroundGlass(_ options: JSValue) -> HSUIWindow {
        var glass = Glass.regular
        var cornerRadius = Self.defaultGlassCornerRadius

        if options.isObject {
            if let style = options.forProperty("style"), !style.isUndefined, !style.isNull {
                switch style.toString() {
                case "regular": glass = .regular
                case "clear":   glass = .clear
                default:
                    AKError("hs.ui.window: backgroundGlass() style must be 'regular' or 'clear'")
                    return self
                }
            }
            if let tint = options.forProperty("tint"), !tint.isUndefined, !tint.isNull {
                guard let hsColor = HSColor.fromJSValue(tint) else {
                    AKError("hs.ui.window: backgroundGlass() tint requires a hex color string or HSColor object")
                    return self
                }
                glass = glass.tint(hsColor.color)
            }
            if let radius = options.forProperty("cornerRadius"), !radius.isUndefined, !radius.isNull {
                guard radius.isNumber, radius.toDouble().isFinite else {
                    AKError("hs.ui.window: backgroundGlass() cornerRadius must be a number")
                    return self
                }
                cornerRadius = max(0, CGFloat(radius.toDouble()))
            }
        } else if !options.isUndefined && !options.isNull {
            AKError("hs.ui.window: backgroundGlass() options must be an object, or omitted")
            return self
        }

        windowGlass = (glass, cornerRadius)
        return self
    }

    // MARK: - Shape Constructors

    @objc func rectangle() -> HSUIWindow {
        let rect = UIRectangle()
        currentElement = rect
        addToCurrentContainer(rect)
        return self
    }

    @objc func circle() -> HSUIWindow {
        let circle = UICircle()
        currentElement = circle
        addToCurrentContainer(circle)
        return self
    }

    @objc func text(_ content: JSValue) -> HSUIWindow {
        guard let hsString = HSString.fromJSValue(content) else { return self }
        let textElement = UIText(content: hsString)
        currentElement = textElement
        addToCurrentContainer(textElement)
        return self
    }

    @objc func image(_ imageValue: HSImage) -> HSUIWindow {
        let imageElement = UIImage(hsImage: imageValue)
        currentElement = imageElement
        addToCurrentContainer(imageElement)
        return self
    }

    @objc func video(_ videoValue: HSVideo) -> HSUIWindow {
        let videoElement = UIVideo(hsVideo: videoValue)
        currentElement = videoElement
        addToCurrentContainer(videoElement)
        return self
    }

    @objc func button(_ label: JSValue) -> HSUIWindow {
        guard let hsString = HSString.fromJSValue(label) else { return self }
        let buttonElement = UIButton(label: hsString)
        currentElement = buttonElement
        addToCurrentContainer(buttonElement)
        return self
    }

    // MARK: - Layout Containers

    @objc func vstack(_ content: JSFunction) -> HSUIWindow {
        openContainer(UIVStack(), content: content)
    }

    @objc func hstack(_ content: JSFunction) -> HSUIWindow {
        openContainer(UIHStack(), content: content)
    }

    @objc func zstack(_ content: JSFunction) -> HSUIWindow {
        openContainer(UIZStack(), content: content)
    }

    /// Adds `container` to the tree and makes it the one new elements go into. With a `content`
    /// function, calls it and then closes the container again, so callers never need `end()`.
    private func openContainer(_ container: any UIContainer, content: JSFunction) -> HSUIWindow {
        addToCurrentContainer(container)
        let depth = containerStack.count
        containerStack.append(container)
        currentElement = container

        guard content.isFunction, let context = content.context else {
            if !content.isUndefined && !content.isNull {
                AKError("hs.ui: vstack()/hstack()/zstack() content must be a function, or omitted")
            }
            return self
        }

        // Ignore the function's return value; closing the container must not depend on it.
        // callCapturingException rethrows anything the function throws into our JS caller, after
        // the container has been closed below.
        let outerFloor = containerFloor
        let generation = treeGeneration
        containerFloor = depth + 1
        _ = context.callCapturingException { content.call(withArguments: [self]) }

        // If the function destroyed the window, destroy() has already reset the builder state;
        // making this container current again would keep the destroyed tree alive.
        guard treeGeneration == generation else { return self }

        containerFloor = outerFloor
        // Truncate rather than pop once, so containers the function left open are closed too.
        containerStack.removeSubrange(depth...)
        currentElement = container
        return self
    }

    @objc func spacer() -> HSUIWindow {
        let spacer = UISpacer()
        currentElement = spacer
        addToCurrentContainer(spacer)
        return self
    }

    @objc func end() -> HSUIWindow {
        if containerStack.count > containerFloor {
            containerStack.removeLast()
        } else if containerFloor > 0 {
            AKWarning("hs.ui: end() has nothing to close; a container given a content function closes itself")
        }
        currentElement = containerStack.last
        return self
    }

    // MARK: - Shape Modifiers

    @objc func fill(_ colorValue: JSValue) -> HSUIWindow {
        guard let hsColor = HSColor.fromJSValue(colorValue) else {
            AKError("hs.ui: fill() requires a hex color string or HSColor object")
            return self
        }
        if let shapeable = currentElement as? any ShapeModifiable {
            shapeable.fillColor = hsColor
        }
        return self
    }

    @objc func stroke(_ colorValue: JSValue) -> HSUIWindow {
        guard let hsColor = HSColor.fromJSValue(colorValue) else {
            AKError("hs.ui: stroke() requires a hex color string or HSColor object")
            return self
        }
        if let shapeable = currentElement as? any ShapeModifiable {
            shapeable.strokeColor = hsColor
        }
        return self
    }

    @objc func strokeWidth(_ width: Double) -> HSUIWindow {
        if let shapeable = currentElement as? any ShapeModifiable {
            shapeable.strokeWidth = CGFloat(width)
        }
        return self
    }

    @objc func cornerRadius(_ radius: Double) -> HSUIWindow {
        if let shapeable = currentElement as? any ShapeModifiable {
            shapeable.cornerRadius = CGFloat(radius)
        }
        return self
    }

    @objc func frame(_ dict: [String: Any]) -> HSUIWindow {
        if let frameable = currentElement as? any FrameModifiable,
           let uiFrame = UIFrame.from(dict: dict) {
            frameable.elementFrame = uiFrame
        }
        return self
    }

    @objc func opacity(_ value: Double) -> HSUIWindow {
        if let modifiable = currentElement as? any OpacityModifiable {
            modifiable.elementOpacity = value
        }
        return self
    }

    // MARK: - Text Modifiers

    @objc func font(_ font: HSFont) -> HSUIWindow {
        if let textable = currentElement as? any TextModifiable {
            textable.font = font.font
        }
        return self
    }

    @objc func foregroundColor(_ colorValue: JSValue) -> HSUIWindow {
        guard let hsColor = HSColor.fromJSValue(colorValue) else {
            AKError("hs.ui: foregroundColor() requires a hex color string or HSColor object")
            return self
        }
        if let textable = currentElement as? any TextModifiable {
            textable.foregroundColor = hsColor
        }
        return self
    }

    // MARK: - Image Modifiers

    @objc func resizable() -> HSUIWindow {
        if let imageElement = currentElement as? UIImage {
            imageElement.resizable = true
        }
        return self
    }

    @objc func aspectRatio(_ mode: String) -> HSUIWindow {
        if let imageElement = currentElement as? UIImage {
            switch mode.lowercased() {
            case "fit":
                imageElement.aspectRatio = .fit
            case "fill":
                imageElement.aspectRatio = .fill
            default:
                AKError("hs.ui: Invalid aspect ratio mode: \(mode), use 'fit' or 'fill'")
            }
        }
        return self
    }

    // MARK: - Layout Modifiers

    @objc func padding(_ value: Double) -> HSUIWindow {
        if let container = currentElement as? PaddingModifiable {
            container.elementPadding = CGFloat(value)
        }
        return self
    }

    @objc func spacing(_ value: Double) -> HSUIWindow {
        if let container = currentElement as? SpacingModifiable {
            container.elementSpacing = CGFloat(value)
        }
        return self
    }

    // MARK: - Interaction Callbacks

    @objc func onClick(_ callback: JSFunction) -> HSUIWindow {
        if let interactive = currentElement as? any InteractiveModifiable {
            guard let cb = elementCallback(callback, for: interactive, .click) else { return self }
            interactive.clickCallback = { _ = cb.call(withArguments: []) }
        } else {
            AKWarning("hs.ui: onClick() called on an element that does not support interactions")
        }
        return self
    }

    @objc func onHover(_ callback: JSFunction) -> HSUIWindow {
        if let interactive = currentElement as? any InteractiveModifiable {
            guard let cb = elementCallback(callback, for: interactive, .hover) else { return self }
            interactive.hoverCallback = { isHovered in _ = cb.call(withArguments: [isHovered]) }
        } else {
            AKWarning("hs.ui: onHover() called on an element that does not support interactions")
        }
        return self
    }

    /// Elements' callbacks are owned by the window, which the user holds (or which is kept alive
    /// while shown), rather than captured strongly by the element closures: a strong JSValue
    /// there, referencing the window from JS, would be a cycle the GC can't break. Setting an
    /// element's callback again replaces it, detaching the old one.
    private func elementCallback(_ callback: JSFunction, for element: any InteractiveModifiable,
                                 _ event: ElementEvent) -> JSCallback? {
        let key = ElementCallbackKey(element: ObjectIdentifier(element), event: event)
        elementCallbacks.removeValue(forKey: key)?.detach(from: self)
        guard let cb = JSCallback(value: callback, owner: self) else { return nil }
        elementCallbacks[key] = cb
        return cb
    }

    // MARK: - Web View Element

    @available(macOS 26.0, *)
    @objc func webview(_ element: UIWebView) -> HSUIWindow {
        addToCurrentContainer(element)
        currentElement = element
        embeddedWebViews.append(element)
        element.attach(to: self)
        return self
    }

    // MARK: - Helper Methods

    private func addToCurrentContainer(_ element: any HSUIElement) {
        if rootElement == nil {
            rootElement = element
        } else if let container = containerStack.last {
            container.addChild(element)
        }
    }
}
