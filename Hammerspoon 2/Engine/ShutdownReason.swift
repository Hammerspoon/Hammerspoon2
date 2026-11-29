//
//  ShutdownReason.swift
//  Hammerspoon 2
//

/// Why a JS context is being torn down, as passed to `hs.onShutdown` and to Spoons' `shutdown()`
enum ShutdownReason: String {
    /// The config is being reloaded, including by relaunching the app when "Relaunch on reload" is on
    case reload
    /// The app is quitting
    case quit
}
