//
//  hs.hostinfo.js
//  Hammerspoon 2
//

"use strict";

// Each event has its own native watcher (a memory pressure source, an appearance observer), started
// on that event's first listener and stopped once its last listener is removed. See
// Engine/engine.js for KeyedLazyWatcherEmitter itself.
hs.hostinfo._watcherEmitter = new KeyedLazyWatcherEmitter("hs.hostinfo", function(event) {
    return hs.hostinfo._addWatcher(event, (name, value) => {
        hs.hostinfo._watcherEmitter.emit(name, value);
    });
}, function(event) {
    hs.hostinfo._removeWatcher(event);
}, hs.hostinfo._eventNames);

/// Register a listener for host events.
///
/// - `"memoryPressure"` fires when the system's memory pressure level changes (see `memoryPressure()`). The listener gets the new level.
/// - `"interfaceStyle"` fires when macOS switches between its light and dark appearance (see `interfaceStyle()`), including automatic switches when the appearance is set to Auto. The listener gets the new style.
/// Parameters:
///  - event: {"memoryPressure" | "interfaceStyle"} The event to listen for
///  - listener: {(value: "normal" | "warning" | "critical" | "light" | "dark") => void} Called with the new memory pressure level or interface style
/// Throws: true
/// Example:
/// ```js
/// try {
///     hs.hostinfo.on('memoryPressure', (level) => console.log("Memory pressure is now " + level))
///     hs.hostinfo.on('interfaceStyle', (style) => console.log("Switched to " + style + " mode"))
/// } catch (err) {
///     console.error(err.message)
/// }
/// ```
hs.hostinfo.on = function(event, listener) {
    hs.hostinfo._watcherEmitter.on(event, listener);
};

/// Remove a previously registered host event listener.
/// Parameters:
///  - event: {"memoryPressure" | "interfaceStyle"} The event the listener was registered for
///  - listener: {(value: "normal" | "warning" | "critical" | "light" | "dark") => void} The function originally passed to `on`
/// Example:
/// ```js
/// const onPressure = (level) => console.log("Memory pressure: " + level)
/// hs.hostinfo.on('memoryPressure', onPressure)
/// // later…
/// hs.hostinfo.off('memoryPressure', onPressure)
/// ```
hs.hostinfo.off = function(event, listener) {
    hs.hostinfo._watcherEmitter.off(event, listener);
};

/// Register a listener that fires at most once, the next time a host event happens. See `on()` for the events.
/// Parameters:
///  - event: {"memoryPressure" | "interfaceStyle"} The event to listen for
///  - listener: {(value: "normal" | "warning" | "critical" | "light" | "dark") => void} Called once, then automatically removed
/// Throws: true
/// Example:
/// ```js
/// try {
///     hs.hostinfo.once('memoryPressure', (level) => console.log("Memory pressure changed to " + level))
/// } catch (err) {
///     console.error(err.message)
/// }
/// ```
hs.hostinfo.once = function(event, listener) {
    hs.hostinfo._watcherEmitter.once(event, listener);
};
