import AppKit
@testable import ComponentCatalog
import FritzChatUI
@testable import FritzUI
import ScreenCaptureKit
import SwiftUI
import XCTest

/// Render actual AppKit windows so scroll views, text selection, toolbars and
/// glass are laid out and composited the way they are in the catalog.
@MainActor final class GalleryRenderingTests: XCTestCase {
    func testAllExamplesRenderInBothAppearances() async throws {
        let samples = Samples()
        for scheme in [ColorScheme.light, .dark] {
            for example in Example.allCases {
                try await render(ExampleView(example: example, samples: samples),
                                 name: example.rawValue, title: example.info.title, scheme: scheme)
            }
            try await render(ListsExample(showTable: true), name: "table", title: "Lists & Tables", scheme: scheme)
            let providers = SampleModels()
            for state in [SampleModels.Scenario.loading, .empty, .failure] {
                providers.scenario = state
                try await render(ProvidersExample(models: providers), name: "providers-\(state.rawValue.lowercased())",
                                 title: "Provider Setup", scheme: scheme)
            }
            try await render(SampleSettings(samples: samples).fritzWindowBackground(),
                             name: "settings", title: "Settings", scheme: scheme, width: 560, height: 360)
            try await render(CatalogBrowser(selection: .constant(.conversation))
                .environment(samples).fritzWindowBackground(resizable: true),
                name: "browser", title: nil, scheme: scheme, width: 1120, height: 780)
            try await render(CatalogBrowser(selection: .constant(.tabs), search: "Bonsplit", showInspector: true)
                .environment(samples).fritzWindowBackground(resizable: true),
                name: "inspector", title: nil, scheme: scheme, width: 1240, height: 780)
            try await render(CatalogBrowser(selection: .constant(.conversation), search: "No matching component")
                .environment(samples).fritzWindowBackground(resizable: true),
                name: "search-empty", title: nil, scheme: scheme, width: 940, height: 640)
            try await render(ChatSurface(chat: SampleChat(populated: false)),
                             name: "conversation-empty", title: "New Chat", scheme: scheme)
            try await render(ModelPickerContent(models: SamplePicker.models, selectedModelID: "coast",
                                                selectModel: { _ in }, initialSearchText: "No match"),
                             name: "modelPicker-empty", title: "Model Picker", scheme: scheme, width: 440, height: 380)
            let provider = ProviderPickerItem(id: "sample", value: 0, name: "Sample", categoryIDs: [])
            try await render(ProviderPickerContent(selection: provider, initialSearchText: "No match",
                                                   categories: [.all], providers: [provider], onSelect: { _ in }),
                             name: "providerPicker-empty", title: "Provider Picker", scheme: scheme, width: 500, height: 420)
            let history = SampleWorkspace().project.history
            try await render(ChatHistoryPopover(canSwitch: true, load: { history }, select: { _ in }, update: { _, _ in }),
                             name: "history", title: "Previous Chats", scheme: scheme, width: 360, height: 360)
            let workspace = SampleWorkspace()
            for inline in [false, true] {
                workspace.showsThreads = inline
                try await render(WorkspaceDemo(workspace: workspace).fritzWindowBackground(resizable: true),
                                 name: inline ? "threads" : "workspace", title: nil, scheme: scheme, width: 1024)
            }
            let models = SampleModels()
            for location in ModelsLocation.allCases {
                let catalog = ModelsCatalogView(store: models, runtime: models, location: location)
                let name = "models-\(location.rawValue)"
                let appearance = scheme == .dark ? "dark" : "light"
                try await withPanel(catalog, name: name, title: location.title, scheme: scheme,
                                    width: 1024, height: 700) { window in
                    try await verify(window, label: "\(name)-\(appearance)")
                    guard location == .local else { return }
                    window.setContentSize(NSSize(width: 860, height: 600))
                    window.layoutIfNeeded()
                    try await expandLocalModel(in: window, models: models)
                    try await verify(window, label: "\(name)-expanded-\(appearance)")
                }
            }
            try await renderInlineSetup(models: models, scheme: scheme)
        }
    }

    func testIdleModelStatusOpensTheMemoryBreakdown() async throws {
        let status = ModelStatusButton(models: [], chatModel: nil, openLocalModels: {}, additionalActions: [
            .init("Remote Models", systemImage: "cloud") {},
            .init("Orchestration", systemImage: OrchestrationButton.systemImage) {},
        ]) { _ in XCTFail("No model is running") }
        for scheme in [ColorScheme.light, .dark] {
            let appearance = scheme == .dark ? "dark" : "light"
            try await withPanel(status, name: "model-status", title: "Model Status", scheme: scheme,
                                width: 360, height: 88) { window in
                try await verify(window, label: "model-status-\(appearance)")
                // Dispatch the click only to the centered control in this nonactivating panel.
                let rect = window.contentLayoutRect
                let point = NSPoint(x: rect.midX, y: rect.midY)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
                    window.sendEvent(event)
                }

                let deadline = ContinuousClock.now + .seconds(3)
                while window.childWindows?.contains(where: \.isVisible) != true, ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(20))
                }
                let popover = try XCTUnwrap(window.childWindows?.first(where: \.isVisible),
                                            "Expected Model Status to open a popover in \(appearance) mode")
                try await Task.sleep(for: .milliseconds(200))
                try await verify(popover, label: "model-status-popover-\(appearance)")
            }
        }
    }

    // Hold each state for capture. The in-memory inventory otherwise finishes
    // checking while AppKit is still fitting the new row.
    private func renderInlineSetup(models: SampleModels, scheme: ColorScheme) async throws {
        let model = try XCTUnwrap(models.nativeModelCatalog.first {
            $0.category == .llm && !$0.isArchived && !models.installedIDs.contains($0.id)
        })
        for stage in [DownloadsExample.Stage.verifying, .progress, .failed] {
            let row = LocalModelRow(id: model.id, name: model.name, help: "", descriptor: model,
                                    status: nil, isRunning: false, installed: false,
                                    download: stage == .verifying ? nil : stage.state)
            let catalog = LocalModelsCatalog(rows: [row], selection: .constant(row.id), importModel: {}) { _ in
                LocalModelSetupSheet(inline: true, model: model, state: stage.state,
                    memoryGB: models.hardware.memoryGB, storage: models.modelStorage, installedDirectory: nil,
                    quantizedKVCache: .constant(false), primaryActionTitle: "Download", canSubmit: stage == .failed,
                    isSaving: false, isDownloading: stage == .progress, close: {}, stopDownload: {}, submit: {}) {
                    EmptyView()
                }
            }
            try await render(catalog, name: "models-local-\(stage.rawValue.lowercased())",
                             title: "Local Models", scheme: scheme, width: 860, height: 600)
        }
    }

    private func expandLocalModel(in window: NSWindow, models: SampleModels) async throws {
        func findOutline(in view: NSView) -> NSOutlineView? {
            if let outline = view as? NSOutlineView { return outline }
            for child in view.subviews {
                if let outline = findOutline(in: child) { return outline }
            }
            return nil
        }
        let outline = try XCTUnwrap(findOutline(in: XCTUnwrap(window.contentView)))
        let row = try XCTUnwrap((0..<outline.numberOfRows).first { index in
            guard let item = outline.item(atRow: index) else { return false }
            return outline.delegate?.outlineView?(outline, shouldSelectItem: item) == true
        })
        let summary = try XCTUnwrap(outline.view(atColumn: 0, row: row, makeIfNecessary: true))
        let marker = outline.frameOfOutlineCell(atRow: row)
        let label = outline.convert(summary.bounds, from: summary)
        XCTAssertFalse(marker.intersects(label), "Disclosure \(marker) overlaps model content \(label)")
        window.makeFirstResponder(outline)
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        let deadline = ContinuousClock.now + .seconds(3)
        var previousHeight: CGFloat?
        repeat {
            try await Task.sleep(for: .milliseconds(20))
            window.layoutIfNeeded()
            guard outline.isItemExpanded(outline.item(atRow: row)),
                  models.nativeModelCatalog.contains(where: { models.modelDownloads[$0.id]?.downloadDirectory != nil })
            else { continue }
            let height = outline.rect(ofRow: row + 1).height
            if height == previousHeight, height > outline.rect(ofRow: row).height { return }
            previousHeight = height
        } while ContinuousClock.now < deadline
        XCTFail("Expected an inline setup row below the selected model")
    }

    func testConversationRestoresOlderRowAndReturnsToLatest() async throws {
        let transcript = ChatTranscript(idType: Int64.self)
        let frames = RowFrames()
        let conversation = ChatConversation(transcript: transcript, isResponding: false) {
            ForEach(Int64(0)..<20, id: \.self) { id in
                ChatUserMessage(content: "Message \(id + 1)")
                    .frame(minHeight: 60)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("transcript")) } action: {
                        frames.rows[id] = $0
                    }
                    .id(id)
            }
        } composer: {
            Text("Draft").frame(height: 60)
        }
        .coordinateSpace(.named("transcript"))

        try await withPanel(conversation, name: "reading-position", title: "Conversation",
                            scheme: .light, width: 720, height: 560) { _ in
            try await frames.requireVisible(19, in: transcript)
            XCTAssertLessThan(try XCTUnwrap(frames.rows[0]).maxY, 0)
            transcript.scroll = ChatScrollState(followsLatest: false)
            transcript.position.scrollTo(id: Int64(0), anchor: .top)
            try await frames.requireVisible(0, in: transcript)
            XCTAssertGreaterThan(try XCTUnwrap(frames.rows[19]).minY, transcript.viewportHeight)
            transcript.scroll = ChatScrollState()
            transcript.followLatest()
            try await frames.requireVisible(19, in: transcript)
        }
    }

    @MainActor private final class RowFrames {
        var rows: [Int64: CGRect] = [:]

        func requireVisible(_ id: Int64, in transcript: ChatTranscript) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline {
                if let row = rows[id], row.height > 0, row.minY >= -1, row.maxY <= transcript.viewportHeight + 1 {
                    return
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTFail("Row \(id) was outside the \(transcript.viewportHeight) pt viewport, frame \(String(describing: rows[id]))")
        }
    }

    private func withPanel<V: View>(_ view: V, name: String, title: String?, scheme: ColorScheme,
                                    width: Int, height: Int, inspect: (NSWindow) async throws -> Void) async throws {
        let label = "\(name)-\(scheme == .dark ? "dark" : "light")"
        FileHandle.standardError.write(Data("Rendering \(label)\n".utf8))
        // A stuck AppKit layout can block even XCTest's main-thread timeout handling.
        let timeout = DispatchWorkItem {
            FileHandle.standardError.write(Data("Timed out rendering \(label)\n".utf8))
            fatalError("Timed out rendering \(label)")
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
        defer { timeout.cancel() }

        _ = NSApplication.shared
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let host = NSHostingController(rootView: view
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FritzWindowStyle.contentBackground)
            .environment(\.colorScheme, scheme)
            .environment(\.controlActiveState, .key)
            .environment(\.locale, Locale(identifier: "en_US")))
        // The fixture owns the window size. Never ask a transcript or split view
        // to recompute the window's ideal size as it changes its scroll position.
        host.sizingOptions = []
        let window = NSPanel(contentRect: rect,
                             styleMask: [.titled, .resizable, .closable, .miniaturizable, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.toolbarStyle = .unified
        window.title = title ?? ""
        window.titleVisibility = title == nil ? .hidden : .visible
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.colorSpace = .sRGB
        host.view.frame = rect
        window.contentViewController = host
        window.setContentSize(rect.size)
        window.center()
        window.orderBack(nil)
        defer {
            window.makeFirstResponder(nil)
            window.toolbar = nil
            window.contentViewController = nil
            window.close()
        }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        window.layoutIfNeeded()
        try await inspect(window)
    }

    private func render<V: View>(_ view: V, name: String, title: String?, scheme: ColorScheme,
                                 width: Int = 840, height: Int = 700) async throws {
        try await withPanel(view, name: name, title: title, scheme: scheme, width: width, height: height) { window in
            try await verify(window, label: "\(name)-\(scheme == .dark ? "dark" : "light")")
        }
    }

    private func verify(_ window: NSWindow, label: String) async throws {
        let bitmap = try await capture(window, label: label)

        if let path = ProcessInfo.processInfo.environment["CATALOG_PREVIEW_DIRECTORY"] {
            let directory = URL(filePath: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: "\(label).png"))
        }

        // Exclude native chrome and rounded corners. A blank content region
        // should still fail when the title and traffic lights rendered correctly.
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        let stride = bitmap.bitsPerPixel / 8
        XCTAssertEqual(bitmap.bitsPerSample, 8)
        let scale = CGFloat(bitmap.pixelsWide) / window.frame.width
        let top = Int((window.frame.height - window.contentLayoutRect.maxY + 4) * scale)
        let inset = Int(15 * scale)
        var darkest = 255
        var lightest = 0
        for row in top..<(bitmap.pixelsHigh - inset) {
            let line = pixels.advanced(by: row * bitmap.bytesPerRow)
            for col in inset..<(bitmap.pixelsWide - inset) {
                let value = Int(line[col * stride + 1])
                darkest = min(darkest, value)
                lightest = max(lightest, value)
            }
            if lightest - darkest > 64 { return }
        }
        XCTFail("No legible content on \(label)")
    }

    private enum CaptureError: Error { case missingWindow(CGWindowID) }

    // ScreenCaptureKit can tear down a capture before its first frame when
    // switching windows. Retry capture only, never the layout or assertions.
    private func capture(_ window: NSWindow, label: String) async throws -> NSBitmapImageRep {
        let id = CGWindowID(window.windowNumber)
        for attempt in 1...2 {
            do {
                return try await captureWindow(id)
            } catch {
                try Task.checkCancellation()
                guard window.windowNumber == Int(id), window.isVisible else { throw error }
                let message = "Capture \(attempt) of \(label) failed (\(error)). Retrying the same window.\n"
                FileHandle.standardError.write(Data(message.utf8))
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        return try await captureWindow(id)
    }

    /// Limit WindowServer capture to this process and this exact sample window.
    private func captureWindow(_ id: CGWindowID) async throws -> NSBitmapImageRep {
        let content = try await SCShareableContent.currentProcess
        guard let fixture = content.windows.first(where: {
            $0.windowID == id && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }) else { throw CaptureError.missingWindow(id) }
        let filter = SCContentFilter(desktopIndependentWindow: fixture)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(fixture.frame.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(fixture.frame.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = false
        defer { withExtendedLifetime((content, fixture, filter, configuration)) {} }
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return NSBitmapImageRep(cgImage: image)
    }
}
