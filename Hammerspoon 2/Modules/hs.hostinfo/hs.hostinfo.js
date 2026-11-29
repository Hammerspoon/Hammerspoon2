//
//  hs.hostinfo.js
//  Hammerspoon 2
//

"use strict";

// Lazily starts the native memory pressure watcher on the first listener and stops it once the
// last listener is removed. See Engine/engine.js for LazyWatcherEmitter itself.
hs.hostinfo._watcherEmitter = new LazyWatcherEmitter("hs.hostinfo", function() {
    return hs.hostinfo._addWatcher((event, level) => {
        hs.hostinfo._watcherEmitter.emit(event, level);
    });
}, function() {
    hs.hostinfo._removeWatcher();
}, hs.hostinfo._eventNames);

/// Register a listener for host events.
///
/// `"memoryPressure"` fires when the system's memory pressure level changes (see `memoryPressure()`). The listener gets the new level.
/// Parameters:
///  - event: {"memoryPressure"} The event to listen for
///  - listener: {(level: "normal" | "warning" | "critical") => void} Called with the new memory pressure level
/// Throws: true
/// Example:
/// ```js
/// try {
///     hs.hostinfo.on('memoryPressure', (level) => console.log("Memory pressure is now " + level))
/// } catch (err) {
///     console.error(err.message)
/// }
/// ```
hs.hostinfo.on = function(event, listener) {
    hs.hostinfo._watcherEmitter.on(event, listener);
};

/// Remove a previously registered host event listener.
/// Parameters:
///  - event: {"memoryPressure"} The event the listener was registered for
///  - listener: {(level: "normal" | "warning" | "critical") => void} The function originally passed to `on`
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
///  - event: {"memoryPressure"} The event to listen for
///  - listener: {(level: "normal" | "warning" | "critical") => void} Called once, then automatically removed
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
