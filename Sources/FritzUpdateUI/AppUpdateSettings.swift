import SettingsUI
import SwiftUI

/// Hosts own the update service and its configuration.
@MainActor public protocol AppUpdateControlling: ObservableObject {
    var isConfigured: Bool { get }
    var canCheckForUpdates: Bool { get }
    var canConfigureAutomaticChecks: Bool { get }
    var automaticallyChecksForUpdates: Bool { get }
    func checkForUpdates()
    func setAutomaticallyChecksForUpdates(_ enabled: Bool)
    func setUpdateChannel(_ updateChannel: AppUpdateChannel)
}

/// The host owns channel persistence and chooses which channels to offer.
public struct AppUpdateChannelPicker<Updater: AppUpdateControlling>: View {
    @Binding private var selection: String
    private let updater: Updater
    private let channels: [AppUpdateChannel]

    public init(
        selection: Binding<String>, updater: Updater,
        channels: [AppUpdateChannel] = AppUpdateChannel.allCases
    ) {
        _selection = selection
        self.updater = updater
        self.channels = channels
    }

    public var body: some View {
        SettingsPicker("Update Channel", selection: $selection) {
            ForEach(channels) { channel in
                Text(channel.title).font(.system(size: 14)).tag(channel.rawValue)
            }
        }
        .onChange(of: selection) { _, value in
            if let channel = channels.first(where: { $0.rawValue == value }) {
                updater.setUpdateChannel(channel)
            }
        }
    }
}

public struct AppUpdateChecksToggle<Updater: AppUpdateControlling>: View {
    @ObservedObject private var updater: Updater

    public init(updater: Updater) {
        self.updater = updater
    }

    public var body: some View {
        SettingsToggle("Automatically Check for Updates", isOn: Binding(
            get: { updater.automaticallyChecksForUpdates },
            set: { updater.setAutomaticallyChecksForUpdates($0) }
        ))
        .disabled(!updater.canConfigureAutomaticChecks)
    }
}

public struct CheckForUpdatesCommand<Updater: AppUpdateControlling>: View {
    @ObservedObject private var updater: Updater

    public init(updater: Updater) {
        self.updater = updater
    }

    public var body: some View {
        if updater.isConfigured {
            Button("Check for Updates") {
                updater.checkForUpdates()
            }
            .disabled(!updater.canCheckForUpdates)
        }
    }
}
