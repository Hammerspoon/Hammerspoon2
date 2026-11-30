//
//  SettingsPermissionsView.swift
//  Hammerspoon 2
//
//  Created by Claude on 20/03/2026.
//

import SwiftUI

@_documentation(visibility: private)
struct PermissionRowView: View {
    let permType: PermissionsType
    let state: PermissionsState

    var body: some View {
        GridRow {
            trafficLight
                .gridColumnAlignment(.center)
            VStack(alignment: .leading, spacing: 2) {
                Text(permType.displayName)
                    .fontWeight(.medium)
                Text(permType.permissionDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .gridColumnAlignment(.leading)
            HStack {
                actionButton
                settingsButton
            }
            .gridColumnAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch state {
        case .trusted:
            Button("Request") {}
                .disabled(true)
        case .unknown, .notTrusted:
            Button("Request") {
                PermissionsManager.shared.request(permType)
            }
        }
    }

    @ViewBuilder
    private var settingsButton: some View {
        Button {
            NSWorkspace.shared.open(permType.settingsURL)
        } label: {
            Image(systemName: "gear")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)

    }

    @ViewBuilder
    private var trafficLight: some View {
        switch state {
        case .trusted:
            Image(systemName: "circle.fill")
                .foregroundStyle(.green)
        case .notTrusted:
            Image(systemName: "circle.fill")
                .foregroundStyle(.red)
        case .unknown:
            Image(systemName: "circle.fill")
                .foregroundStyle(.orange)
        }
    }
}

@_documentation(visibility: private)
struct SettingsPermissionsView: View {
    @State private var permissionStates: [PermissionsType: PermissionsState] = [:]
    @State private var refreshTimer: Timer?
    @State private var isRefreshing = true
    @State private var remainingAllowedAutoRefreshes = 100
    @State private var listHeight: CGFloat?
    @Environment(SettingsWindowModel.self) private var windowModel: SettingsWindowModel?

    var body: some View {
        // The Settings window sizes itself to each tab, so this shows the whole list when it fits
        // on screen, and only scrolls when it doesn't
        ScrollView {
            permissionsList
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentSize.height
        } action: { _, newHeight in
            listHeight = newHeight
        }
        .frame(height: min(listHeight ?? maximumListHeight, maximumListHeight))
        .onAppear {
            remainingAllowedAutoRefreshes = 100
            refreshPermissions()
            startObserving()
        }
        .onDisappear {
            stopObserving()
        }
    }

    /// The tallest the list can be while leaving room on screen for the window's toolbar
    private var maximumListHeight: CGFloat {
        guard let screenHeight = windowModel?.screenHeight else { return 400 }
        return max(300, screenHeight - 250)
    }

    private var permissionsList: some View {
        VStack {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(PermissionsType.allCases, id: \.self) { permType in
                    PermissionRowView(
                        permType: permType,
                        state: permissionStates[permType] ?? .unknown
                    )
                }
            }
            Text("Click the gear icons to open the relevant page in System Settings")
                .font(.caption)
                .padding([.top, .bottom])
        }
        .frame(width: 700)
        .padding(.vertical)
        .frame(maxWidth: .infinity)
    }

    private func refreshPermissions() {
        isRefreshing = true
        for permType in PermissionsType.allCases {
            permissionStates[permType] = PermissionsManager.shared.state(permType)
        }
    }

    private func startObserving() {
        guard refreshTimer == nil else { return }
        guard remainingAllowedAutoRefreshes > 0 else { return }

        let timer = Timer(timeInterval: 5.0, repeats: true) { [self] _ in
            Task { @MainActor in
                refreshPermissions()
                isRefreshing = false
                remainingAllowedAutoRefreshes -= 1
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func stopObserving() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
}

#Preview {
    SettingsPermissionsView()
}
