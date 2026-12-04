//
//  WindowAnimator.swift
//  Hammerspoon 2
//

import AppKit
import AXSwift

/// Animates changes to other applications' window frames (#571).
///
/// macOS has no public way to animate another process's window, so, like Hammerspoon 1, this moves
/// the window a step at a time through the Accessibility API, from a timer. Unlike Hammerspoon 1:
/// - The owning application's `AXEnhancedUserInterface` is turned off once for the whole animation,
///   not around every step, which made Chromium and Electron windows redraw repeatedly.
/// - Each step only writes the attributes that changed, so a move doesn't resize the window, and a
///   resize along one edge doesn't move it.
///
/// Animations are keyed by window ID. A window's frame, position and size read as the frame it's
/// animating to, so code that reads a frame while a window animates (e.g. a hotkey pressed twice
/// quickly) acts on where the window is going, not on where it happens to be.
@MainActor
final class WindowAnimator {
    static let shared = WindowAnimator()

    /// The duration of frame changes that don't give one, if the configuration doesn't change it.
    /// The same as Hammerspoon 1's.
    static let standardDuration: TimeInterval = 0.2

    /// The duration, in seconds, of frame changes that don't give one. 0 doesn't animate.
    var defaultDuration: TimeInterval = WindowAnimator.standardDuration {
        didSet {
            if !defaultDuration.isFinite || defaultDuration < 0 {
                defaultDuration = 0
            }
        }
    }

    /// How often a step is taken. Each one is a round trip to the window's application, so this
    /// doesn't follow a ProMotion display's 120Hz.
    static let stepInterval: TimeInterval = 1.0 / 60.0

    private struct Animation {
        let element: UIElement
        let pid: pid_t
        let start: CGRect
        let target: CGRect
        let startTime: TimeInterval
        let duration: TimeInterval
        /// The frame most recently written to the window
        var written: CGRect
        /// Whether this animation turned off its application's `AXEnhancedUserInterface`, which is
        /// turned back on when the application's last such animation ends
        let suppressesEnhancedUI: Bool
    }

    private var animations: [Int: Animation] = [:]
    /// The number of running animations for each application whose `AXEnhancedUserInterface` they turned off
    private var enhancedUISuppressions: [pid_t: Int] = [:]
    private var timer: Timer?

    private init() {}

    // MARK: - Queries

    /// The frame a window is animating to, or nil if it isn't animating
    func targetFrame(forWindowID windowID: Int) -> CGRect? {
        animations[windowID]?.target
    }

    /// Whether any window is animating
    var isAnimating: Bool {
        !animations.isEmpty
    }

    // MARK: - Animating

    /// Starts animating a window to `target`, taking over from any animation it already has.
    /// - Parameters:
    ///   - element: The window's accessibility element
    ///   - pid: The process ID of the application that owns the window
    ///   - windowID: The window's ID, which must be positive
    ///   - target: The window's new frame
    ///   - duration: How long the animation takes, in seconds
    /// - Throws: An `AXError` if the window's frame can't be read, or it can be neither moved nor resized
    func animate(element: UIElement, pid: pid_t, windowID: Int, to target: CGRect, duration: TimeInterval) throws(AXError) {
        precondition(windowID > 0, "Only windows with an ID can be animated")

        let previous = animations.removeValue(forKey: windowID)
        // Read where the window really is, even when taking over an animation: the application
        // may not have given it the last frame that was asked for (e.g. it has a minimum size).
        let actual: CGRect? = try? element.attribute(.frame)
        guard let start = actual ?? previous?.written else {
            if let previous { release(previous) }
            stopTimerIfIdle()
            throw AXError.noValue
        }

        let movable = (try? element.attributeIsSettable(.position)) ?? false
        let resizable = (try? element.attributeIsSettable(.size)) ?? false
        guard movable || resizable else {
            if let previous { release(previous) }
            stopTimerIfIdle()
            throw AXError.attributeUnsupported
        }

        // A window that can't be resized (or moved) refuses any size (or position), even its own,
        // so animate only what can change.
        let reachable = CGRect(origin: movable ? target.origin : start.origin,
                               size: resizable ? target.size : start.size)

        let suppresses = previous?.suppressesEnhancedUI ?? suppressEnhancedUI(pid: pid)
        animations[windowID] = Animation(element: element,
                                         pid: pid,
                                         start: start,
                                         target: reachable,
                                         startTime: ProcessInfo.processInfo.systemUptime,
                                         duration: duration,
                                         written: start,
                                         suppressesEnhancedUI: suppresses)
        startTimer()
    }

    /// Ends a window's animation, if it has one.
    /// - Parameters:
    ///   - windowID: The window's ID
    ///   - snap: `true` to move the window straight to the frame it was animating to, `false` to leave it where it is
    func finish(windowID: Int, snap: Bool) {
        guard let animation = animations.removeValue(forKey: windowID) else { return }
        if snap {
            writeFinalFrame(of: animation)
        }
        release(animation)
        stopTimerIfIdle()
    }

    /// Ends every animation, e.g. when the configuration is reloaded.
    /// - Parameter snap: `true` to move each window straight to the frame it was animating to
    func finishAll(snap: Bool) {
        for windowID in Array(animations.keys) {
            finish(windowID: windowID, snap: snap)
        }
    }

    // MARK: - Easing

    /// How far through an animation `elapsed` seconds is, from 0 to 1, easing out like Hammerspoon 1.
    nonisolated static func progress(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        let linear = min(max(elapsed / duration, 0), 1)
        let remaining = 1 - linear
        return 1 - remaining * remaining
    }

    /// The frame `progress` (0 to 1) of the way from `start` to `target`, rounded to whole points
    /// so that steps too small to see aren't written.
    nonisolated static func frame(from start: CGRect, to target: CGRect, progress: Double) -> CGRect {
        func step(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            (from + (to - from) * progress).rounded()
        }
        return CGRect(x: step(start.minX, target.minX),
                      y: step(start.minY, target.minY),
                      width: step(start.width, target.width),
                      height: step(start.height, target.height))
    }

    // MARK: - Private

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.stepInterval, repeats: true) { _ in
            MainActor.assumeIsolated {
                WindowAnimator.shared.step()
            }
        }
        // Common modes, so windows keep animating while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimerIfIdle() {
        guard animations.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    private func step() {
        let now = ProcessInfo.processInfo.systemUptime
        for (windowID, var animation) in animations {
            let progress = Self.progress(elapsed: now - animation.startTime, duration: animation.duration)
            if progress >= 1 {
                finish(windowID: windowID, snap: true)
                continue
            }

            let frame = Self.frame(from: animation.start, to: animation.target, progress: progress)
            do {
                if frame.size != animation.written.size {
                    try animation.element.setAttribute(.size, value: frame.size)
                }
                if frame.origin != animation.written.origin {
                    try animation.element.setAttribute(.position, value: frame.origin)
                }
                animation.written = frame
                animations[windowID] = animation
            } catch {
                // Most likely the window has closed.
                AKDebug("hs.window: stopped animating window \(windowID): \(error.localizedDescription)")
                finish(windowID: windowID, snap: false)
            }
        }
        stopTimerIfIdle()
    }

    private func writeFinalFrame(of animation: Animation) {
        do {
            try animation.element.setFrameAcrossScreens(animation.target)
        } catch {
            AKError("Failed to set frame: \(error.localizedDescription)")
        }
    }

    /// Turns off an application's `AXEnhancedUserInterface` while it has windows animating.
    /// - Returns: `true` if it's off because of an animation, and so must be turned back on afterwards
    private func suppressEnhancedUI(pid: pid_t) -> Bool {
        if let count = enhancedUISuppressions[pid] {
            enhancedUISuppressions[pid] = count + 1
            return true
        }

        let appElement = UIElement(AXUIElementCreateApplication(pid))
        let enhanced: Bool? = try? appElement.attribute(.enhancedUserInterface)
        guard enhanced == true, (try? appElement.setAttribute(.enhancedUserInterface, value: false)) != nil else {
            return false
        }
        enhancedUISuppressions[pid] = 1
        return true
    }

    private func release(_ animation: Animation) {
        guard animation.suppressesEnhancedUI, let count = enhancedUISuppressions[animation.pid] else { return }
        if count > 1 {
            enhancedUISuppressions[animation.pid] = count - 1
            return
        }

        enhancedUISuppressions[animation.pid] = nil
        let appElement = UIElement(AXUIElementCreateApplication(animation.pid))
        do {
            try appElement.setAttribute(.enhancedUserInterface, value: true)
        } catch {
            AKError("Failed to restore AXEnhancedUserInterface for pid \(animation.pid): \(error.localizedDescription)")
        }
    }
}
