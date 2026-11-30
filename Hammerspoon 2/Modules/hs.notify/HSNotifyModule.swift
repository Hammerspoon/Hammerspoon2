//
//  HSNotifyModule.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 13/05/2026.
//

import Foundation
import JavaScriptCore
import JavaScriptCoreExtras
@unsafe @preconcurrency import UserNotifications

// MARK: - Module API protocol

/// Module for creating and displaying macOS system notifications.
///
/// macOS notifications require user permission before they will appear. Request it once
/// (typically at startup) via `hs.permissions.requestNotifications()` and it will be
/// remembered across sessions:
///
/// ```js
/// hs.permissions.requestNotifications().then(granted => {
///     if (granted) hs.notify.show("Hammerspoon", "Notifications are enabled!")
/// })
/// ```
///
/// ## Quick notification
///
/// ```js
/// // Fire and forget
/// hs.notify.show("Build complete", "Your project compiled successfully.")
///
/// // With a callback invoked when the user interacts
/// hs.notify.show("Build complete", "Click to view the log.", (response) => {
///     console.log("User tapped:", response.actionIdentifier)
/// })
/// ```
///
/// ## Rich notification
///
/// ```js
/// const n = hs.notify.create({
///     title:    "New message",
///     subtitle: "From Alice",
///     body:     "Are you free tonight?",
///     sound:    true,
///     threadIdentifier: "messages-alice",
///     actions: [
///         { identifier: "REPLY", title: "Reply", textInput: true,
///           textInputButtonTitle: "Send", textInputPlaceholder: "Type a reply…" },
///         { identifier: "DISMISS", title: "Dismiss", destructive: true }
///     ],
///     callback: (response) => {
///         if (response.actionIdentifier === "REPLY") {
///             console.log("Reply text:", response.userText)
///         }
///     }
/// })
/// n.send()
/// // Later, if needed:
/// n.withdraw()
/// ```
///
/// The `callback` function receives an `HSNotificationResponse`, and `create()` takes an
/// `HSNotificationOptions`.
///
/// ## Triggers
///
/// Pass a `trigger` object in `create()`'s options to schedule the notification instead of delivering it
/// **Time interval** — deliver after a fixed delay in seconds (minimum 60 s):
/// ```js
/// trigger: { type: "timeInterval", interval: 300 }
/// ```
///
/// **Calendar** — deliver at a specific date/time. Provide either a JS `Date` object or individual
/// date-component keys; any omitted component matches every value:
/// ```js
/// // At a specific moment
/// trigger: { type: "calendar", date: new Date("2026-06-01T09:00:00") }
///
/// // At 09:00 on the next day that matches (e.g. next Monday, weekday 2)
/// trigger: { type: "calendar", weekday: 2, hour: 9, minute: 0 }
/// ```
/// Supported component keys: `year`, `month`, `day`, `hour`, `minute`, `second`, `weekday`.
///
/// - Typedef HSNotificationResponse: How the user interacted with a notification, passed to its callback
///   - actionIdentifier: {string} `"DEFAULT"` when the user tapped the notification body; `"DISMISS"` when dismissed (if `.customDismissAction` is set); otherwise the action's `identifier`
///   - userText?: {string} Text entered in a `textInput` action; only present when applicable
///   - userInfo: {Record<string, any>} The `userInfo` object originally passed to `create()`, if any
///   - notificationId: {string} The notification's unique identifier
/// - Typedef HSNotificationOptions: The options for `hs.notify.create()`
///   - title: {string} The bold heading line
///   - subtitle?: {string} A second line shown beneath the title
///   - body?: {string} The main message body
///   - sound?: {boolean | string} `true` (the default) for the default sound, `false` for none, or the name of an `.aiff` file
///   - badge?: {number} Value to show on the app icon badge
///   - threadIdentifier?: {string} Groups related notifications visually in Notification Center
///   - userInfo?: {Record<string, any>} Arbitrary payload passed back to the callback
///   - interruptionLevel?: {"passive" | "active" | "timeSensitive"} Controls Focus/DND behaviour. Defaults to `"active"`
///   - trigger?: {{type: "timeInterval", interval: number} | {type: "calendar", date?: Date, year?: number, month?: number, day?: number, hour?: number, minute?: number, second?: number, weekday?: number}} When to deliver the notification (see the module documentation). Omit for immediate delivery
///   - actions?: {HSNotificationAction[]} Action buttons
///   - callback?: {(response: HSNotificationResponse) => void} Invoked when the user interacts with the notification
/// - Typedef HSNotificationAction: An action button of a notification
///   - identifier: {string} Unique identifier passed to the callback
///   - title: {string} Button label
///   - destructive?: {boolean} Renders the title in a destructive (red) style. Defaults to `false`
///   - foreground?: {boolean} Brings Hammerspoon to the foreground when tapped. Defaults to `false`
///   - textInput?: {boolean} Converts this action to an inline text-reply button. Defaults to `false`
///   - textInputButtonTitle?: {string} Label on the reply send button (requires `textInput: true`). Defaults to `"Send"`
///   - textInputPlaceholder?: {string} Placeholder shown in the text field (requires `textInput: true`). Defaults to `""`
@objc protocol HSNotifyModuleAPI: JSExport {

    // MARK: Simple API

    /// Display a notification immediately.
    ///
    /// - Parameters:
    ///   - title: The notification title
    ///   - body: The notification body text
    ///   - callback?: {(response: HSNotificationResponse) => void} Optional function called when the user taps the notification.
    /// - Example:
    /// ```js
    /// hs.notify.show("Build complete", "Your project compiled successfully.")
    /// ```
    @objc(show:::) func show(_ title: String, _ body: String, _ callback: JSFunction)

    // MARK: Rich API

    /// Create a richly configured notification without sending it yet.
    ///
    /// - Parameter options: {HSNotificationOptions} How to configure the notification
    /// - Returns: An `HSNotification` object. Call `.send()` on it to deliver the notification.
    /// - Example:
    /// ```js
    /// const n = hs.notify.create({ title: "Hello", body: "World" })
    /// n.send()
    /// ```
    @objc func create(_ options: JSValue) -> HSNotification?

    // MARK: Management

    /// Remove all delivered Hammerspoon notifications from Notification Center.
    /// - Example:
    /// ```js
    /// hs.notify.removeAllDelivered()
    /// ```
    @objc func removeAllDelivered()

    /// Cancel all pending (not yet delivered) Hammerspoon notifications.
    /// - Example:
    /// ```js
    /// hs.notify.removeAllPending()
    /// ```
    @objc func removeAllPending()
}

// MARK: - Module implementation

@_documentation(visibility: private)
@MainActor
@objc class HSNotifyModule: NSObject, HSModuleAPI, HSNotifyModuleAPI {
    var moduleName = "hs.notify"
    let engineID: UUID

    private var callbacks: [String: JSCallback] = [:]

    // Private userInfo key used to carry the category ID through to didReceive for pruning.
    fileprivate static let categoryIdKey = "_hs.notify.categoryId"

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        UserNotificationRouter.shared.notifyModule = self
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        for key in callbacks.keys {
            callbacks[key]?.detach(from: self)
        }
        callbacks.removeAll()
        if UserNotificationRouter.shared.notifyModule === self {
            UserNotificationRouter.shared.notifyModule = nil
        }
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
        shutdown()
    }

    @objc func toString() -> String {
        let n = callbacks.count
        return "<\(moduleName): \(n) pending notification\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Internal callback registration

    func storeCallback(identifier: String, callback: JSFunction) {
        callbacks[identifier] = JSCallback(value: callback, owner: self)
    }

    // MARK: - HSNotifyModuleAPI

    @objc(show:::) func show(_ title: String, _ body: String, _ callback: JSFunction) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let id = UUID().uuidString
        if callback.isObject {
            callbacks[id] = JSCallback(value: callback, owner: self)
        }

        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Task { @MainActor in
                    AKError("hs.notify.show(): Failed to deliver notification: \(error.localizedDescription)")
                }
            }
        }
    }

    @objc func create(_ options: JSValue) -> HSNotification? {
        // Read the callback from the JSValue itself: converting the options object to a dictionary
        // turns a function into an empty dictionary, so it can't be found there.
        guard options.isObject, let dict = options.toDictionary() as? [String: Any] else {
            // Throw, as JSC did when this took a dictionary and was passed something else
            if let ctx = options.context {
                ctx.exception = JSValue(newErrorFromMessage: "hs.notify.create(): options must be an object", in: ctx)
            }
            return nil
        }
        let callbackValue = options.forProperty("callback")
        let callback = (callbackValue?.isFunction ?? false) ? callbackValue : nil
        let options = dict

        guard let title = options["title"] as? String, !title.isEmpty else {
            AKError("hs.notify.create(): 'title' is required and must be a non-empty string")
            return nil
        }

        let content = UNMutableNotificationContent()
        content.title = title

        // swiftlint:disable opening_brace
        if let subtitle = options["subtitle"] as? String         { content.subtitle = subtitle }
        if let body = options["body"] as? String                 { content.body = body }
        if let threadId = options["threadIdentifier"] as? String { content.threadIdentifier = threadId }
        if let badge = options["badge"] as? NSNumber             { content.badge = badge }
        // swiftlint:enable opening_brace

        if let rawUserInfo = options["userInfo"] as? [AnyHashable: Any] {
            content.userInfo = rawUserInfo
        }

        // Sound: omitted → default, true → default, false → silent, string → named file
        let soundVal = options["sound"]
        if let soundName = soundVal as? String {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(soundName))
        } else if let soundBool = soundVal as? Bool {
            content.sound = soundBool ? .default : nil
        } else {
            content.sound = .default
        }

        if #available(macOS 12.0, *) {
            if let level = options["interruptionLevel"] as? String {
                switch level {
                case "passive":       content.interruptionLevel = .passive
                case "timeSensitive": content.interruptionLevel = .timeSensitive
                default:              content.interruptionLevel = .active
                }
            }
        }

        // Parse the optional trigger.
        let trigger = Self.buildTrigger(from: options["trigger"] as? [AnyHashable: Any])

        // Build action buttons into a UNNotificationCategory.
        // The category is NOT registered here — HSNotification.send() registers it atomically
        // with the notification request to eliminate the race between registration and delivery.
        let actionsNS = options["actions"] as? NSArray
        let actionsRaw = actionsNS?.compactMap { $0 as? [AnyHashable: Any] } ?? []
        var pendingCategory: UNNotificationCategory?
        if !actionsRaw.isEmpty {
            var actions: [UNNotificationAction] = []
            for actionDict in actionsRaw {
                guard let actionId    = actionDict["identifier"] as? String,
                      let actionTitle = actionDict["title"] as? String else { continue }

                var opts: UNNotificationActionOptions = []
                if (actionDict["destructive"] as? Bool) == true { opts.insert(.destructive) }
                if (actionDict["foreground"]  as? Bool) == true { opts.insert(.foreground) }

                if (actionDict["textInput"] as? Bool) == true {
                    let btnTitle    = actionDict["textInputButtonTitle"] as? String ?? "Send"
                    let placeholder = actionDict["textInputPlaceholder"] as? String ?? ""
                    actions.append(UNTextInputNotificationAction(
                        identifier: actionId, title: actionTitle, options: opts,
                        textInputButtonTitle: btnTitle, textInputPlaceholder: placeholder
                    ))
                } else {
                    actions.append(UNNotificationAction(identifier: actionId, title: actionTitle, options: opts))
                }
            }

            if !actions.isEmpty {
                let categoryId = "hs.notify.\(UUID().uuidString)"
                content.categoryIdentifier = categoryId
                pendingCategory = UNNotificationCategory(
                    identifier: categoryId, actions: actions,
                    intentIdentifiers: [], options: []
                )
                // Piggyback the category ID in userInfo so didReceive can prune it after use.
                var userInfo = content.userInfo
                userInfo[HSNotifyModule.categoryIdKey] = categoryId
                content.userInfo = userInfo
            }
        }

        let id = UUID().uuidString
        let notification = HSNotification(
            identifier: id,
            content: content,
            callback: callback,
            registerCallback: { @MainActor [weak self] notifId, cb in
                self?.storeCallback(identifier: notifId, callback: cb)
            }
        )
        notification.trigger = trigger
        notification.pendingCategory = pendingCategory
        return notification
    }

    // MARK: - Trigger builder

    private static func buildTrigger(from dict: [AnyHashable: Any]?) -> UNNotificationTrigger? {
        guard let dict, let type = dict["type"] as? String else { return nil }
        switch type {
        case "timeInterval":
            guard let interval = dict["interval"] as? TimeInterval, interval > 0 else {
                AKError("hs.notify: trigger.type 'timeInterval' requires 'interval' > 0")
                return nil
            }
            return UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)

        case "calendar":
            var components = DateComponents()
            if let date = (dict["date"] as? NSDate).map({ $0 as Date }) {
                let cal = Calendar.current
                components = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            } else {
                if let v = dict["year"]    as? Int { components.year    = v }
                if let v = dict["month"]   as? Int { components.month   = v }
                if let v = dict["day"]     as? Int { components.day     = v }
                if let v = dict["hour"]    as? Int { components.hour    = v }
                if let v = dict["minute"]  as? Int { components.minute  = v }
                if let v = dict["second"]  as? Int { components.second  = v }
                if let v = dict["weekday"] as? Int { components.weekday = v }
            }
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

        default:
            AKError("hs.notify: unknown trigger type '\(type)' — expected 'timeInterval' or 'calendar'")
            return nil
        }
    }

    @objc func removeAllDelivered() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    @objc func removeAllPending() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}

// MARK: - UNUserNotificationCenterDelegate

// UserNotificationRouter is the notification center's delegate, and passes on responses to
// notifications that aren't the app's own.
extension HSNotifyModule: UNUserNotificationCenterDelegate {

    // Dispatch user interactions to the registered JS callback.
    // Apple guarantees this is called on the main thread, so assumeIsolated is safe.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Apple guarantees this is called on the main thread.
        MainActor.assumeIsolated {
            handleResponse(notificationId: response.notification.request.identifier,
                           actionIdentifier: response.actionIdentifier,
                           userText: (response as? UNTextInputNotificationResponse)?.userText,
                           userInfo: response.notification.request.content.userInfo)
        }
        completionHandler()
    }
}

extension HSNotifyModule {
    /// Calls the JS callback registered for a notification with the user's response, then prunes
    /// the notification's action category. Split out of didReceive so tests can drive it, since
    /// a UNNotificationResponse can't be constructed.
    func handleResponse(notificationId notifId: String,
                        actionIdentifier: String,
                        userText: String?,
                        userInfo rawUserInfo: [AnyHashable: Any]) {
        let actionId: String
        switch actionIdentifier {
        case UNNotificationDefaultActionIdentifier: actionId = "DEFAULT"
        case UNNotificationDismissActionIdentifier: actionId = "DISMISS"
        default: actionId = actionIdentifier
        }

        // Strip the internal category key before exposing userInfo to JS.
        let categoryId = rawUserInfo[HSNotifyModule.categoryIdKey] as? String
        var userInfo = rawUserInfo
        userInfo.removeValue(forKey: HSNotifyModule.categoryIdKey)

        if let cb = callbacks.removeValue(forKey: notifId) {
            var responseObj: [AnyHashable: Any] = [
                // swiftlint:disable colon
                "actionIdentifier": actionId,
                "userInfo":         userInfo,
                "notificationId":   notifId,
                // swiftlint:enable colon
            ]
            if let text = userText { responseObj["userText"] = text }
            _ = cb.call(withArguments: [responseObj])
            cb.detach(from: self)
        }

        // Prune the per-notification category now that it has served its purpose.
        if let categoryId {
            Task {
                await NotificationCategories.shared.update { $0.filter { $0.identifier != categoryId } }
            }
        }
    }
}
