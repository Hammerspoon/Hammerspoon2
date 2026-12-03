//
//  HSEventName.swift
//  Hammerspoon 2
//

import Foundation

/// The set of event names a watcher module can emit through its `on`/`off`/`once` API.
///
/// Each watcher module declares one enum conforming to this, emits events only via its cases'
/// `rawValue`s, and exposes `allNames` to its JS enhancement script as `_eventNames`. The
/// enhancement script hands that list to its `LazyWatcherEmitter` (see Engine/engine.js), which
/// then rejects any other name passed to `on()`/`once()` - so a typo throws instead of silently
/// registering a listener that can never fire (issue #253).
///
/// Because emission goes through the enum, the compiler guarantees every name the module can
/// actually emit is in the list. The docs pipeline (`scripts/docs-event-names.js`) finds these
/// enums by their conformance to this protocol and declares each as a TypeScript union of its
/// raw values under the enum's own name, which the module's `on`/`off`/`once` docstrings refer to
/// (`- event: {HSPowerEvent}`). Declare each case on a line of its own, followed by a comment
/// saying when it's emitted (`case screensDidLock // The screen was locked`): the docs list the
/// events with those descriptions. `scripts/check-event-names.js` (run by `npm run docs:test`)
/// checks both.
nonisolated protocol HSEventName: RawRepresentable, CaseIterable, Sendable where RawValue == String {}

nonisolated extension HSEventName {
    /// Every event name, in declaration order.
    static var allNames: [String] { allCases.map(\.rawValue) }
}
