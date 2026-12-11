//
//  HSFocusedAppInputSourceSelector.swift
//  Hammerspoon 2
//

import AppKit
import Carbon

/// Selects an input method the way the Input menu does: by asking the app that has keyboard focus
/// to switch, through its Text Services Manager port.
///
/// `TISSelectInputSource`, called from a process that doesn't have keyboard focus (which is
/// Hammerspoon almost every time: a hotkey, a watcher, `hs2`), commits the new source system-wide
/// before it sends the focused app message 7. An IMKit input method is then activated and
/// deactivated again a millisecond or two later, so the menu bar shows the new input method while
/// typing stays Latin until focus moves to another app and back (issue #610). Sending message 7
/// ourselves, without that early commit, makes the switch stick, and the system-wide selection
/// follows the app's.
///
/// The symbols are private, so they're looked up at runtime. `select(_:)` returns false whenever
/// this path isn't available or doesn't work, and the caller falls back to `TISSelectInputSource`.
@_documentation(visibility: private)
@MainActor
enum HSFocusedAppInputSourceSelector {
    private typealias KeyFocusProcessFn = @convention(c) (
        UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<DarwinBoolean>
    ) -> Int32
    private typealias ProcessPIDFn = @convention(c) (
        UnsafePointer<ProcessSerialNumber>, UnsafeMutablePointer<pid_t>
    ) -> OSStatus
    private typealias PerProcessRemotePortFn = @convention(c) (
        CFAllocator?, CFString, pid_t
    ) -> Unmanaged<CFMessagePort>?
    private typealias FlattenInputSourceFn = @convention(c) (
        TISInputSource, UnsafeMutablePointer<Unmanaged<AnyObject>?>
    ) -> DarwinBoolean

    @unsafe private struct Symbols {
        let keyFocusProcess: KeyFocusProcessFn
        let processPID: ProcessPIDFn
        let perProcessRemotePort: PerProcessRemotePortFn
        let flattenInputSource: FlattenInputSourceFn
    }

    /// The message the Input menu sends an app's TSM port to select an input source
    private static let selectInputSourceMessageID: Int32 = 7
    /// How long to wait for the app to take the request and to reply. An app that's hung
    /// shouldn't stall Hammerspoon for long; a healthy one replies in a few milliseconds.
    private static let timeout: CFTimeInterval = 0.3
    /// The run loop mode to wait for the reply in. It's private so that nothing else (timers,
    /// other callbacks into JavaScript) runs while the main thread waits.
    private static let replyMode = "net.tenshu.Hammerspoon2.keycodes.tsmReply" as CFString

    private static let symbols: Symbols? = {
        // RTLD_DEFAULT is a C macro, ((void *)-2), which Swift doesn't import
        let defaultHandle = unsafe UnsafeMutableRawPointer(bitPattern: -2)
        func load<T>(_ name: String, as type: T.Type) -> T? {
            // Static initializers aren't main actor-isolated, so this can't log; select() does.
            guard let symbol = unsafe dlsym(defaultHandle, name) else { return nil }
            return unsafe unsafeBitCast(symbol, to: type)
        }
        guard let keyFocusProcess = unsafe load("CPSGetKeyFocusProcess", as: KeyFocusProcessFn.self),
              let processPID = unsafe load("GetProcessPID", as: ProcessPIDFn.self),
              let perProcessRemotePort = unsafe load("CFMessagePortCreatePerProcessRemote", as: PerProcessRemotePortFn.self),
              let flattenInputSource = unsafe load("_CreateFlattenedInputSource", as: FlattenInputSourceFn.self)
        else { return nil }
        return unsafe Symbols(keyFocusProcess: keyFocusProcess,
                              processPID: processPID,
                              perProcessRemotePort: perProcessRemotePort,
                              flattenInputSource: flattenInputSource)
    }()

    /// Whether every private symbol this needs exists on this version of macOS
    static var isAvailable: Bool { unsafe symbols != nil }

    /// Whether a source should be selected through the focused app: an enabled input method
    /// (with or without modes). Keyboard layouts and palettes don't have the problem.
    static func shouldUse(for source: TISInputSource) -> Bool {
        guard isKeyboardInputMethod(source),
              let ptr = unsafe TISGetInputSourceProperty(source, kTISPropertyInputSourceIsSelectCapable) else { return false }
        return CFBooleanGetValue(unsafe Unmanaged<CFBoolean>.fromOpaque(ptr).takeUnretainedValue())
    }

    /// Whether a source is an input method rather than a keyboard layout or palette
    static func isKeyboardInputMethod(_ source: TISInputSource) -> Bool {
        guard let ptr = unsafe TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        let type = (unsafe Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue()) as String
        return type == (kTISTypeKeyboardInputMode as String)
            || type == (kTISTypeKeyboardInputMethodWithoutModes as String)
    }

    /// Ask the app with keyboard focus to select `source`, and wait (briefly) until it has.
    /// - Returns: true if the app reported that it selected the source; false if this path isn't
    ///   available or the request failed, in which case the source hasn't been selected.
    static func select(_ source: TISInputSource) -> Bool {
        guard let symbols = unsafe symbols else {
            AKDebug("hs.keycodes: the private TSM symbols are unavailable; using TISSelectInputSource")
            return false
        }
        guard let pid = unsafe keyFocusPID(symbols) else { return false }

        // Our own port can't answer while the main thread is blocked waiting for its reply, and
        // TISSelectInputSource works when Hammerspoon itself has keyboard focus anyway.
        guard pid != getpid() else { return false }

        var flattenedRef: Unmanaged<AnyObject>?
        guard unsafe symbols.flattenInputSource(source, &flattenedRef).boolValue,
              let flattened = unsafe flattenedRef?.takeRetainedValue() else {
            AKDebug("hs.keycodes: couldn't flatten the input source for the focused app")
            return false
        }

        let request = ["tsmInputSourceSelectedInpSrcKey": flattened] as CFDictionary
        guard let data = unsafe CFPropertyListCreateData(nil, request, .xmlFormat_v1_0, 0, nil)?.takeRetainedValue(),
              let port = unsafe symbols.perProcessRemotePort(nil, "com.apple.tsm.portname" as CFString, pid)?.takeRetainedValue()
        else {
            AKDebug("hs.keycodes: no TSM port for the focused process \(pid)")
            return false
        }

        var reply: Unmanaged<CFData>?
        let status = unsafe CFMessagePortSendRequest(port, selectInputSourceMessageID, data,
                                                     timeout, timeout, replyMode, &reply)
        let replyData = unsafe reply?.takeRetainedValue()
        guard status == kCFMessagePortSuccess else {
            AKDebug("hs.keycodes: the focused process \(pid) didn't take the input source request (\(status))")
            return false
        }

        if let replyData,
           let dict = unsafe CFPropertyListCreateWithData(nil, replyData, 0, nil, nil)?.takeRetainedValue() as? [String: Any],
           let error = dict["tsmInputModeReplyToServerErrorKey"] as? Int, error != 0 {
            AKDebug("hs.keycodes: the focused process \(pid) refused the input source (\(error))")
            return false
        }
        return true
    }

    /// The process that receives key events. Not always the frontmost app: a non-activating panel
    /// (Spotlight, Alfred) can have keyboard focus while another app stays frontmost.
    private static func keyFocusPID(_ symbols: Symbols) -> pid_t? {
        var psn = ProcessSerialNumber()
        var unused: DarwinBoolean = false
        var pid: pid_t = -1
        guard unsafe symbols.keyFocusProcess(&psn, &unused) == 0,
              unsafe symbols.processPID(&psn, &pid) == noErr,
              pid > 0 else { return nil }
        return pid
    }
}
