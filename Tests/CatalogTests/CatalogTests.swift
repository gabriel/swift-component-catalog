@testable import ComponentCatalog
import FritzChatCore
import FritzModelCore
import SwiftUI
@testable import FritzUI
import XCTest

@MainActor final class CatalogTests: XCTestCase {
    func testSearchCombinesModuleAndNestedComponentAcrossWords() {
        let matches = Example.allCases.filter { $0.info.matches("  fritzUI    USAGEfooter ") }
        XCTAssertEqual(matches, [.messages])
        XCTAssertTrue(Example.allCases.filter { $0.info.matches("Bonsplit Markdown") }.isEmpty)
    }

    func testStatusTextMeetsContrastOnContentAndWindowBackgrounds() {
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            for background in [FritzWindowStyle.contentBackground, FritzWindowStyle.workspaceBackground] {
                let surface = luminance(background, environment)
                for status in [FritzStatusColor.success, FritzStatusColor.warning, FritzStatusColor.failure] {
                    let text = luminance(status, environment)
                    let contrast = (max(text, surface) + 0.05) / (min(text, surface) + 0.05)
                    XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(status) on \(background) in \(scheme)")
                }
            }
        }
    }

    private func luminance(_ color: Color, _ environment: EnvironmentValues) -> Float {
        let value = color.resolve(in: environment)
        return 0.2126 * value.linearRed + 0.7152 * value.linearGreen + 0.0722 * value.linearBlue
    }

    func testTabsStartWithDocumentsAndTwoPopulatedPanes() {
        let tabs = SampleTabs()
        XCTAssertEqual(tabs.strip.allTabIds.compactMap { tabs.strip.tab($0)?.title },
                       ["Field notes", "Trail map", "Packing list"])
        let panes = tabs.split.allPaneIds
        XCTAssertEqual(panes.count, 2)
        XCTAssertEqual(panes.compactMap { tabs.split.selectedTab(inPane: $0)?.title }, ["Saturday", "Sunday"])
        tabs.split.setContainerFrame(CGRect(x: 0, y: 0, width: 800, height: 480))
        XCTAssertEqual(tabs.split.layoutSnapshot().panes.map(\.frame.width), [400, 400])
    }

    func testLoadingProvidersKeepsSavedRowsWhileDiscoveryIsPending() {
        let models = SampleModels()
        let saved = models.connections
        XCTAssertFalse(saved.isEmpty)
        models.scenario = .loading
        XCTAssertTrue(models.isLoading)
        XCTAssertEqual(models.connections, saved)
        XCTAssertTrue(models.catalog.isEmpty)
        models.scenario = .empty
        XCTAssertTrue(models.connections.isEmpty)
        models.scenario = .populated
        XCTAssertFalse(models.isLoading)
        XCTAssertTrue(saved.allSatisfy { models.catalog[$0.id]?.isEmpty == false })
    }

    func testChangingProjectsPreservesEachConversationAndDraft() {
        let workspace = SampleWorkspace()
        let original = workspace.project
        workspace.chat.draft.updateText("Finish the packing list")
        workspace.create("New project", modelID: "summit")
        XCTAssertTrue(workspace.chat.turns.isEmpty)
        XCTAssertTrue(workspace.chat.draft.text.isEmpty)
        XCTAssertEqual(workspace.chat.modelID, "summit")
        let first = workspace.chat
        first.draft.updateText("Second project")
        workspace.newChat()
        workspace.project.update(first.id, .archive)
        workspace.selection.wrappedValue = original.id
        XCTAssertEqual(workspace.chat.draft.text, "Finish the packing list")
        XCTAssertFalse(workspace.chat.turns.isEmpty)
        XCTAssertFalse(workspace.project.chats.contains { $0.id == first.id })
        XCTAssertTrue(first.archived)
    }

    func testSelectingAndArchivingThreadsUsesTheirOwningProject() throws {
        let workspace = SampleWorkspace()
        let original = workspace.project
        let thread = try XCTUnwrap(original.history.first { $0.id != original.chat.id && !$0.archived })
        workspace.create("Field notes", modelID: "coast")
        let secondID = workspace.chat.id
        workspace.selectChat(thread.id)
        XCTAssertTrue(workspace.project === original)
        XCTAssertEqual(workspace.chat.id, thread.id)
        workspace.owner(of: thread.id)?.update(thread.id, .archive)
        XCTAssertNotEqual(workspace.chat.id, thread.id)
        XCTAssertTrue(original.history.contains { $0.id == thread.id && $0.archived })
        workspace.selectChat(secondID)
        workspace.owner(of: thread.id)?.update(thread.id, .restore)
        XCTAssertEqual(workspace.chat.id, secondID)
        XCTAssertTrue(original.history.contains { $0.id == thread.id && !$0.archived })
    }

    func testDeletingLastConversationLeavesAnotherUsableChat() {
        let project = SampleProject("Field notes", chat: SampleChat())
        let removed = project.chat.id
        project.update(removed, .delete)
        XCTAssertFalse(project.chats.contains { $0.id == removed })
        XCTAssertTrue(project.chat.turns.isEmpty)
        project.chat.draft.updateText("Start over")
        project.chat.send()
        XCTAssertEqual(project.chat.turns.first?.prompt, "Start over")
    }

    func testStoppedReplyCannotAppendToNextMessage() async throws {
        let chat = SampleChat(populated: false)
        chat.draft.updateText("First")
        chat.send()
        let firstID = try XCTUnwrap(chat.request)
        chat.stop()
        chat.draft.updateText("Second")
        chat.send()
        await chat.respond(to: firstID)
        XCTAssertEqual(chat.turns.map(\.prompt), ["First", "Second"])
        XCTAssertEqual(chat.turns.map(\.interrupted), [true, false])
        XCTAssertTrue(chat.turns.allSatisfy { $0.reply.isEmpty })
        XCTAssertTrue(chat.responding)
    }

    func testCatalogInstallCanBeCanceledAndRetriedAfterFailure() async throws {
        let models = SampleModels()
        let choice = try XCTUnwrap(models.nativeModelCatalog.first { !$0.isArchived && !models.installedIDs.contains($0.id) })
        let before = try XCTUnwrap(models.availableModels.first {
            ModelsLocation.local.contains($0) && $0.modelID == choice.id
        })
        XCTAssertNil(models.setupConnection(for: before))
        let transfer = models.modelDownloads.transfer(for: choice, store: models)
        XCTAssertNotNil(transfer.install())
        transfer.stopDownload()
        XCTAssertFalse(transfer.isDownloading)
        models.failDownloads = true
        XCTAssertNotNil(transfer.install())
        try await waitForCompletion(transfer)
        guard case .failed = transfer.state else { return XCTFail("Expected an interrupted transfer") }
        XCTAssertFalse(models.installedIDs.contains(choice.id))
        XCTAssertEqual(models.modelDownloads.completedDownloads, 0)

        models.failDownloads = false
        let id = try XCTUnwrap(transfer.install())
        try await waitForCompletion(transfer)
        XCTAssertEqual(transfer.state, .installed)
        XCTAssertEqual(transfer.completedDownloadID, id)
        XCTAssertTrue(models.installedIDs.contains(choice.id))
        XCTAssertEqual(models.modelDownloads.completedDownloads, 1)

        // Saving a freshly installed model should replace its catalog row in place.
        let connection = ProviderConnection(name: choice.name, provider: before.provider, modelID: choice.id)
        try await models.save(connection, key: "")
        let saved = models.availableModels.filter { ModelsLocation.local.contains($0) && $0.modelID == choice.id }
        XCTAssertEqual(saved.map(\.connectionID), [connection.id])
        XCTAssertEqual(models.setupConnection(for: before), connection)
    }

    private func waitForCompletion(_ transfer: ModelTransfer) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while transfer.isDownloading && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertFalse(transfer.isDownloading, "The transfer did not finish")
    }
}
