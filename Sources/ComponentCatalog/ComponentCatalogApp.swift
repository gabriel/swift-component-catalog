import FritzChatUI
import FritzUI
import FritzUpdateUI
import SwiftUI

@MainActor @Observable
final class Samples {
    var workspace = SampleWorkspace()
    var models = SampleModels()
    var updater = SampleUpdater()
    var appearance = AppAppearance.system

    func reset(_ example: Example) {
        switch example {
        case .projects: workspace = SampleWorkspace()
        case .providers, .catalogs, .downloads, .storage, .sessions, .ollama: models = SampleModels()
        case .updates: updater = SampleUpdater()
        default: break
        }
    }
}

@main
struct ComponentCatalogApp: App {
    @NSApplicationDelegateAdaptor(CatalogDelegate.self) private var delegate
    @State private var samples = Samples()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Component Catalog", id: "catalog") {
            CatalogSceneContent()
                .environment(samples)
                .preferredColorScheme(samples.appearance.colorScheme)
                .fritzWindowBackground(resizable: true)
        }
        .defaultSize(width: 1120, height: 780)
        .fritzWindowStyle()
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                CheckForUpdatesCommand(updater: samples.updater)
            }
            CommandGroup(before: .windowList) {
                Button("Component Catalog") { openWindow(id: "catalog") }
                    .keyboardShortcut("0")
            }
            ChatWorkspaceCommands(
                canStartChat: !samples.workspace.creatingProject,
                canCreateProject: !samples.workspace.creatingProject,
                canStop: samples.workspace.chat.responding,
                newChat: { samples.workspace.newChat() },
                newProject: { samples.workspace.creatingProject = true },
                stop: { samples.workspace.chat.stop() },
                modelActions: {
                    Button("Remote Models…") { openWindow(id: "remote-models") }
                }
            )
        }

        Window("Sample Workspace", id: "main") {
            WorkspaceDemo(workspace: samples.workspace)
                .id(ObjectIdentifier(samples.workspace))
                .preferredColorScheme(samples.appearance.colorScheme)
                .fritzWindowBackground(resizable: true)
        }
        .defaultLaunchBehavior(.suppressed)
        .defaultSize(width: 960, height: 720)
        .fritzWindowStyle()

        LocalModelsWindow {
            ModelsCatalogView(store: samples.models, runtime: samples.models, location: .local)
                .id(ObjectIdentifier(samples.models))
                .preferredColorScheme(samples.appearance.colorScheme)
        }

        Window("Remote Models", id: "remote-models") {
            ModelsCatalogView(store: samples.models, runtime: samples.models, location: .remote)
                .id(ObjectIdentifier(samples.models))
                .frame(minWidth: 820, minHeight: 440)
                .preferredColorScheme(samples.appearance.colorScheme)
        }
        .defaultSize(width: 980, height: 650)
        .defaultLaunchBehavior(.suppressed)

        Settings {
            SampleSettings(samples: samples)
                .preferredColorScheme(samples.appearance.colorScheme)
                .fritzWindowBackground()
        }
        .fritzWindowStyle()
    }
}

@MainActor private final class CatalogDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        FritzSheetTermination.install()
    }
}
