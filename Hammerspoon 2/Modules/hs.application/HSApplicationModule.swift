//
//  Applications.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 13/10/2025.
//

import Foundation
import JavaScriptCore
import AppKit
import AXSwift
import UniformTypeIdentifiers

// MARK: - Declare our JavaScript API

/// Module for interacting with applications
@objc protocol HSApplicationModuleAPI: JSExport {
    /// Fetch all running applications
    ///
    /// Hammerspoon 2's own helper processes (such as the one `hs.osascript` uses) are left out,
    /// since they aren't applications you can interact with and don't answer Accessibility requests.
    /// - Returns: An array of all currently running applications
    /// - Example:
    /// ```js
    /// const apps = hs.application.runningApplications()
    /// apps.forEach(a => console.log(a.name))
    /// ```
    @objc func runningApplications() -> [HSApplication]

    /// Fetch the first running application that matches a name
    ///
    /// Like `runningApplications()`, this never matches Hammerspoon 2's own helper processes.
    /// - Parameter name: The application name to search for
    /// - Returns: The first matching application, or nil if none matched
    /// - Example:
    /// ```js
    /// const safari = hs.application.matchingName("Safari")
    /// ```
    @objc func matchingName(_ name: String) -> HSApplication?

    /// Fetch the first running application that matches a Bundle ID
    /// - Parameter bundleID: The identifier to search for
    /// - Returns: The first matching application, or nil if none matched
    /// - Example:
    /// ```js
    /// const safari = hs.application.matchingBundleID("com.apple.Safari")
    /// ```
    @objc func matchingBundleID(_ bundleID: String) -> HSApplication?

    /// Fetch the running application that matches a POSIX PID
    /// - Parameter pid: The PID to search for
    /// - Returns: The matching application, or nil if none matched
    /// - Example:
    /// ```js
    /// const app = hs.application.fromPID(1234)
    /// ```
    @objc func fromPID(_ pid: Int) -> HSApplication?

    /// Fetch the currently focused application
    /// - Returns: The matching application, or nil if none matched
    /// - Example:
    /// ```js
    /// const app = hs.application.frontmost()
    /// console.log(app.name)
    /// ```
    @objc func frontmost() -> HSApplication?

    /// Fetch the application which currently owns the menu bar
    /// - Returns: The matching application, or nil if none matched
    /// - Example:
    /// ```js
    /// const owner = hs.application.menuBarOwner()
    /// ```
    @objc func menuBarOwner() -> HSApplication?

    /// Fetch the filesystem path for an application
    /// - Parameter bundleID: The application bundle identifier to search for (e.g. "com.apple.Safari")
    /// - Returns: The application's filesystem path, or nil if it was not found
    /// - Example:
    /// ```js
    /// const path = hs.application.pathForBundleID("com.apple.Safari")
    /// ```
    @objc func pathForBundleID(_ bundleID: String) -> String?

    /// Fetch filesystem paths for an application
    /// - Parameter bundleID: The application bundle identifier to search for (e.g. "com.apple.Safari")
    /// - Returns: An array of strings containing any filesystem paths that were found
    /// - Example:
    /// ```js
    /// const paths = hs.application.pathsForBundleID("com.apple.Safari")
    /// ```
    @objc func pathsForBundleID(_ bundleID: String) -> [String]

    /// SKIP_DOCS
    /// Fetch a dictionary of information about an application bundle, given its path
    /// - Parameter bundlePath: The path to a bundle (e.g. "/Applications/Safari.app")
    /// - Returns: A dictionary of information about the bundle
    @objc func infoForBundlePath(_ bundlePath: String) -> [String: Any]?

    /// Fetch filesystem path for an application able to open a given file type
    /// - Parameter fileType: The file type to search for. This can be a UTType identifier, a MIME type, or a filename extension
    /// - Returns: The path to an application for the given filetype, or il if none were found
    /// - Example:
    /// ```js
    /// const path = hs.application.pathForFileType("public.html")
    /// ```
    @objc func pathForFileType(_ fileType: String) -> String?

    /// Fetch filesystem paths for applications able to open a given file type
    /// - Parameter fileType: The file type to search for. This can be a UTType identifier, a MIME type, or a filename extension
    /// - Returns: An array of strings containing the filesystem paths for any applications that were found
    /// - Example:
    /// ```js
    /// const paths = hs.application.pathsForFileType("png")
    /// ```
    @objc func pathsForFileType(_ fileType: String) -> [String]

    /// Launch an application, or give it focus if it's already running
    /// - Parameter bundleID: A bundle identifier for the app to launch/focus (e.g. "com.apple.Safari")
    /// - Returns: {Promise<boolean>} A Promise that resolves to true if successful, false otherwise
    /// - Example:
    /// ```js
    /// hs.application.launchOrFocus("com.apple.Safari").then(ok => console.log(ok))
    /// ```
    @objc func launchOrFocus(_ bundleID: String) -> JSPromise?

    // NOTE: These are not documented because they are private API for our JavaScript code
    /// SKIP_DOCS
    @objc(_addWatcher:) func _addWatcher(listener: JSFunction) -> Bool
    /// SKIP_DOCS
    @objc func _removeWatcher()

    /// Swift-retained storage for the JS watcher emitter instance
    /// SKIP_DOCS
    @objc var _watcherEmitter: JSFunction? { get set }

    /// The event names `on()`/`once()` accept - see HSApplicationEvent
    /// SKIP_DOCS
    @objc var _eventNames: [String] { get }

    // MARK: - Swift-retained storage for JS-defined enhancements
    // These are set by hs.application.js. They must be real, pre-declared properties (not
    // dynamically-added JS properties) or JavaScriptCore silently drops them the first time
    // it garbage collects the wrapper it created for this object - see issue #185.

    /// SKIP_DOCS
    @objc var on: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var off: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var once: JSFunction? { get set }
}

// MARK: - Implementations

/// Events emitted by hs.application's watcher
nonisolated enum HSApplicationEvent: String, HSEventName {
    case willLaunch // An application is about to launch
    case didLaunch // An application finished launching
    case didTerminate // An application quit
    case didHide // An application was hidden
    case didUnhide // An application was unhidden
    case didActivate // An application became the frontmost application
    case didDeactivate // An application stopped being the frontmost application
    case didChangeActivationPolicy // An application's activation policy (its `kind`) changed
}

/// Delivers hs.application's events to its JS emitter, for every application that isn't
/// background-only (its `kind` isn't "background"), plus every change of activation policy
class HSApplicationWatcherObject {
    // Owned by the module: this object isn't JS-exported, so it has no wrapper to keep a
    // callback alive, while the module's wrapper is pinned by ModuleRoot
    private let callback: JSCallback?
    private weak var owner: AnyObject?
    private var applicationsSubscription: RunningApplicationsMonitor.Subscription?

    /// The events NSWorkspace posts for agents as well as regular applications. Launches and
    /// terminations come from RunningApplicationsMonitor instead, since NSWorkspace only posts
    /// those for regular applications (#567).
    static let notificationToEventName: [NSNotification.Name: HSApplicationEvent] = [
        NSWorkspace.didHideApplicationNotification: .didHide,
        NSWorkspace.didUnhideApplicationNotification: .didUnhide,
        NSWorkspace.didActivateApplicationNotification: .didActivate,
        NSWorkspace.didDeactivateApplicationNotification: .didDeactivate,
    ]

    init(callback: JSFunction, owner: AnyObject) {
        self.callback = JSCallback(value: callback, owner: owner)
        self.owner = owner
    }

    isolated deinit {
        stop()
        if let owner { callback?.detach(from: owner) }
    }

    func start() {
        let selector = #selector(handleEvent(notification:))
        for notificationName in Self.notificationToEventName.keys {
            AKDebug("hs.application: Registering for \(notificationName.rawValue)")
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: selector, name: notificationName, object: nil)
        }
        applicationsSubscription = RunningApplicationsMonitor.shared.subscribe { [weak self] event in
            self?.handle(event)
        }
    }

    func stop() {
        for notificationName in Self.notificationToEventName.keys {
            NSWorkspace.shared.notificationCenter.removeObserver(self, name: notificationName, object: nil)
        }
        applicationsSubscription?.cancel()
        applicationsSubscription = nil
    }

    @objc func handleEvent(notification: NSNotification) {
        guard let eventName = Self.notificationToEventName[notification.name] else {
            AKError("hs.application: received unknown notification: \(notification.name)")
            return
        }
        emit(eventName, for: notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    /// Reports a launch or termination of an application that isn't background-only, and every
    /// change of activation policy. A background-only application that becomes an agent or a
    /// regular one is reported by its policy change, not as launching, since it was already
    /// running; from then on, it's reported like any other.
    private func handle(_ event: RunningApplicationsMonitor.Event) {
        let eventName: HSApplicationEvent
        switch event.kind {
        case .didChangeActivationPolicy:
            emit(.didChangeActivationPolicy, for: event.application)
            return
        case .willLaunch: eventName = .willLaunch
        case .didLaunch: eventName = .didLaunch
        case .didTerminate: eventName = .didTerminate
        }
        guard event.activationPolicy != .prohibited else { return }
        emit(eventName, for: event.application)
    }

    private func emit(_ eventName: HSApplicationEvent, for application: NSRunningApplication?) {
        _ = callback?.call(withArguments: [eventName.rawValue, application?.asHSApplication() as Any])
    }
}

@_documentation(visibility: private)
@MainActor
@objc class HSApplicationModule: NSObject, HSModuleAPI, HSApplicationModuleAPI {
    var moduleName = "hs.application"
    let engineID: UUID
    private var watcher: HSApplicationWatcherObject?

    // Swift-retained storage for the JS-defined watcher emitter instance
    @objc var _watcherEmitter: JSFunction?
    @objc var _eventNames: [String] { HSApplicationEvent.allNames }
    @objc var on: JSFunction?
    @objc var off: JSFunction?
    @objc var once: JSFunction?

    // MARK: - Module lifecycle
    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        _removeWatcher()
        _watcherEmitter = nil
        on = nil
        off = nil
        once = nil
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
        shutdown()
    }

    @objc func toString() -> String {
        let n = runningApplications().count
        return "<\(moduleName): \(n) running app\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - API relating to running applications
    @objc func runningApplications() -> [HSApplication] {
        return Self.userVisibleApplications().compactMap { $0.asHSApplication() }
    }

    @objc func matchingName(_ name: String) -> HSApplication? {
        return Self.userVisibleApplications().first(where: { $0.localizedName == name })?.asHSApplication()
    }

    /// The running applications, without Hammerspoon 2's own helper processes
    static func userVisibleApplications() -> [NSRunningApplication] {
        let mainBundleURL = Bundle.main.bundleURL
        return NSWorkspace.shared.runningApplications.filter {
            !isEmbeddedHelper(bundleURL: $0.bundleURL, mainBundleURL: mainBundleURL)
        }
    }

    /// Whether an application is one of Hammerspoon 2's own helpers, e.g. the XPC service
    /// `hs.osascript` runs scripts in. LaunchServices registers XPC services of type Application as
    /// applications, but they never answer Accessibility requests, so anything that asks each
    /// running application for something would wait out the full timeout on them.
    /// - Parameters:
    ///   - bundleURL: The application's bundle
    ///   - mainBundleURL: Hammerspoon 2's own bundle
    /// - Returns: true if the application's bundle is inside Hammerspoon 2's bundle
    nonisolated static func isEmbeddedHelper(bundleURL: URL?, mainBundleURL: URL) -> Bool {
        guard let bundleURL else { return false }
        let appComponents = bundleURL.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let mainComponents = mainBundleURL.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return appComponents.count > mainComponents.count && appComponents.starts(with: mainComponents)
    }

    @objc func matchingBundleID(_ bundleID: String) -> HSApplication? {
        return NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID })?.asHSApplication()
    }

    @objc func fromPID(_ pid: Int) -> HSApplication? {
        return NSWorkspace.shared.runningApplications.first(where: { $0.resolvedPID == pid })?.asHSApplication()
    }

    @objc func frontmost() -> HSApplication? {
        return NSWorkspace.shared.frontmostApplication?.asHSApplication()
    }

    @objc func menuBarOwner() -> HSApplication? {
        return NSWorkspace.shared.menuBarOwningApplication?.asHSApplication()
    }

    @objc(_addWatcher:) func _addWatcher(listener: JSFunction) -> Bool {
        if watcher != nil {
            AKWarning("hs.application._addWatcher(): Already watching. Refusing to create a second.")
            return false
        }

        let watcherObject = HSApplicationWatcherObject(callback: listener, owner: self)
        watcherObject.start()
        watcher = watcherObject
        return true
    }

    @objc func _removeWatcher() {
        guard let watcherObject = watcher else { return }
        watcherObject.stop()
        watcher = nil
        AKDebug("hs.application._removeWatcher(): Removed all application event watchers")
    }

    // MARK: - API for application information
    @objc func pathForBundleID(_ bundleID: String) -> String? {
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path(percentEncoded: false)
    }

    @objc func pathsForBundleID(_ bundleID: String) -> [String] {
        return NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).compactMap { $0.path(percentEncoded: false) }
    }

    @objc func infoForBundlePath(_ bundlePath: String) -> [String: Any]? {
        guard let app = Bundle(path: bundlePath) else {
            return nil
        }
        return app.infoDictionary
    }

    private func fileTypeToUTType(_ fileType: String) -> UTType? {
        var utType: UTType?

        utType = UTType(fileType)
        if utType == nil {
            utType = UTType(mimeType: fileType)
        }
        if utType == nil {
            utType = UTType(filenameExtension: fileType)
        }

        return utType
    }

    @objc func pathForFileType(_ fileType: String) -> String? {
        guard let utType = fileTypeToUTType(fileType) else {
            AKError("Unable to resolve file type: \(fileType)")
            return nil
        }

        return NSWorkspace.shared.urlForApplication(toOpen: utType)?.path(percentEncoded: false)
    }

    @objc func pathsForFileType(_ fileType: String) -> [String] {
        guard let utType = fileTypeToUTType(fileType) else {
            AKError("Unable to resolve file type: \(fileType)")
            return []
        }

        return NSWorkspace.shared.urlsForApplications(toOpen: utType).compactMap { $0.path(percentEncoded: false) }
    }

    @objc func launchOrFocus(_ bundleID: String) -> JSPromise? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return JSEngine.shared.createResolvedPromise(with: false)
        }

        return JSEngine.shared.createPromise { holder in
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { app, error in
                Task { @MainActor in
                    if let error = error {
                        AKError("hs.application.launchOrFocus: \(error.localizedDescription)")
                        holder.resolveWith(false)
                    } else {
                        holder.resolveWith(app != nil)
                    }
                }
            }
        }
    }
}
