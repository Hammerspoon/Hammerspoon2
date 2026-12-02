//
//  SettingsView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 09/10/2025.
//

import SwiftUI

@_documentation(visibility: private)
struct SettingsView: View {
    @State private var settingsManager = SettingsManager.shared
    @Bindable private var appWindows = AppWindows.shared
    @State private var windowModel = SettingsWindowModel()
    @Environment(\.dismiss) var dismiss

    var body: some View {
        // Animating the selection makes SwiftUI animate the window resizing to fit the new tab,
        // as Apple's own Settings windows do
        TabView(selection: $appWindows.settingsTab.animation()) {
            Tab("Configuration", systemImage: "gearshape", value: .configuration) {
                SettingsConfigView()
            }
            Tab("Permissions", systemImage: "lock.shield", value: .permissions) {
                SettingsPermissionsView()
            }
            Tab("Console", systemImage: "line.3.horizontal", value: .console) {
                SettingsConsoleView()
            }
            Tab("Advanced", systemImage: "hammer", value: .advanced) {
                SettingsAdvancedView()
            }
        }
        // No fixed height: the window sizes itself to fit each tab
        .frame(width: 750)
        .windowResizeAnchor(.top)
        .background(NSWindowAccessor(delegate: windowModel))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === windowModel.window else { return }
            windowModel.keepOnScreen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === windowModel.window else { return }
            windowModel.screenChanged()
        }
        .environment(windowModel)
        .onKeyPress { action in
            if action.key == "w" && action.modifiers == [.command] {
                dismiss()
                return .handled
            }
            return .ignored
        }
    }
}

#Preview {
    SettingsView()
}
