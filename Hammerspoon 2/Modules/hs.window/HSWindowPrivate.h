//
//  HSWindowPrivate.h
//  Hammerspoon 2
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// Makes the application that owns a window frontmost, bringing forward that window and none of
/// its other windows.
///
/// SetFrontProcessWithOptions(kSetFrontProcessFrontWindowOnly) can't be told which window to bring
/// forward: WindowServer picks the application's last used window, so focusing a window on one
/// display can pull another of the application's windows forward on a different display (#488).
/// SkyLight's private @c _SLPSSetFrontProcessWithOptions takes the window instead. Window switchers
/// such as AltTab and yabai use it, and it doesn't need System Integrity Protection disabled.
///
/// This doesn't make the window key: the application can still make its own last used window key
/// once it has activated (Google Chrome does, #510). Call HSWindowMakeKey() for that.
///
/// The functions are looked up at runtime, so this returns @c NO rather than crashing if a macOS
/// update removes them, and the caller can fall back to SetFrontProcessWithOptions.
///
/// @param pid       The process that owns the window.
/// @param windowID  The window's CGWindowID.
/// @return @c YES if the application was made frontmost through the window, @c NO if that is
///         unavailable or WindowServer refused it.
BOOL HSWindowBringToFront(pid_t pid, CGWindowID windowID);

/// Makes a window its application's key window, the way AltTab and yabai do: by posting the
/// application the synthetic event records (SkyLight's private @c SLPSPostEventRecordTo) that
/// WindowServer sends when the user chooses the window.
///
/// Setting the window's AXMain attribute isn't enough for every application: Google Chrome keeps
/// its last used window key when it is activated through another window (#510).
///
/// The events reach the application asynchronously, after Accessibility calls made in the
/// meantime, so another window can still end up key: focusing two windows of an application in
/// quick succession can leave the first one key. HSWindow.focus() corrects that when it re-asserts
/// the window.
///
/// @param pid       The process that owns the window.
/// @param windowID  The window's CGWindowID.
/// @return @c YES if the events were posted, @c NO if that is unavailable or WindowServer refused it.
BOOL HSWindowMakeKey(pid_t pid, CGWindowID windowID);

/// Makes an application frontmost without bringing any of its windows forward, through SkyLight's
/// private @c _SLPSSetFrontProcessWithOptions with the @c kCPSNoWindows mode. yabai does this with
/// Finder to leave nothing focused, when the focused window leaves a space that has no other window.
///
/// @param pid  The process to make frontmost.
/// @return @c YES if it was made frontmost, @c NO if that is unavailable or WindowServer refused it.
BOOL HSWindowActivateWithoutWindows(pid_t pid);
