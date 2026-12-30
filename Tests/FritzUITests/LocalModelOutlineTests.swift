import AppKit
@testable import FritzChatUI
import SwiftUI
import XCTest

@MainActor final class LocalModelOutlineTests: XCTestCase {
    @MainActor @Observable final class Catalog {
        var selection: String?
        var rows: [LocalModelRow]
        var detailHeight: CGFloat = 92
        var lastSetup: UUID?

        init(count: Int) {
            rows = (1...count).map { Self.row($0) }
        }

        static func row(_ number: Int, downloaded: UInt64? = nil) -> LocalModelRow {
            LocalModelRow(id: "\(number)", name: "Model 1.\(number)", help: "", descriptor: nil,
                          status: nil, isRunning: false, installed: false,
                          download: downloaded.map { .downloading(downloaded: $0, total: 100) })
        }
    }

    private struct Setup: View {
        let id: String
        let catalog: Catalog
        @State private var session = UUID()

        var body: some View {
            // These groups occupy two lines at minimum width and one at 1100 pt.
            WrappingHStackLayout(spacing: 0) {
                Text("Setup for \(id)").frame(width: 450, height: catalog.detailHeight / 2)
                Text("Destination").frame(width: 450, height: catalog.detailHeight / 2)
            }
            .onChange(of: catalog.detailHeight, initial: true) { catalog.lastSetup = session }
        }
    }

    private struct Fixture: View {
        @Bindable var catalog: Catalog

        var body: some View {
            LocalModelsCatalog(rows: catalog.rows, selection: $catalog.selection, importModel: {}) { id in
                Setup(id: id, catalog: catalog)
            }
        }
    }

    private func withCatalog(count: Int, layout: LocalModelLayout = .list,
                             perform: @MainActor (Catalog, NSOutlineView, UserDefaults) async throws -> Void) async throws {
        _ = NSApplication.shared
        let suite = "LocalModelOutlineTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(layout.rawValue, forKey: "localModels.layout")
        defaults.set(try JSONEncoder().encode([LocalModelSort(column: .name)]), forKey: "localModels.sortOrder")
        let catalog = Catalog(count: count)
        let window = NSWindow(contentRect: .init(x: -10_000, y: -10_000, width: 860, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        let host = NSHostingView(rootView: Fixture(catalog: catalog).defaultAppStorage(defaults))
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }
        window.orderBack(nil)
        func findOutline(in view: NSView) -> NSOutlineView? {
            if let outline = view as? NSOutlineView { return outline }
            for child in view.subviews {
                if let outline = findOutline(in: child) { return outline }
            }
            return nil
        }
        let expected = count + (layout == .families ? 2 : 0)
        try await wait(in: host) { findOutline(in: host)?.numberOfRows == expected }
        try await perform(catalog, XCTUnwrap(findOutline(in: host)), defaults)
    }

    private func wait(in view: NSView, file: StaticString = #filePath, line: UInt = #line,
                      until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        repeat {
            view.window?.layoutIfNeeded()
            view.layoutSubtreeIfNeeded()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(15))
        } while ContinuousClock.now < deadline
        let outline = view as? NSOutlineView
        let state = outline.map { outline in
            let row = outline.selectedRow + 1
            let summary = "Rows \(outline.numberOfRows), selection \(outline.selectedRow), bounds \(outline.visibleRect)"
            guard row > 0, row < outline.numberOfRows,
                  let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) else { return summary }
            return summary + ", detail \(outline.frameOfCell(atColumn: 0, row: row)), cell \(cell.bounds), fitting \(cell.fittingSize)"
        }
        XCTAssertTrue(condition(), state ?? "Catalog did not finish loading", file: file, line: line)
    }

    func testDisclosureAndSelectionShareOneDetailAndSkipHeadings() async throws {
        try await withCatalog(count: 3, layout: .families) { catalog, outline, _ in
            let heading = try XCTUnwrap(outline.item(atRow: 0))
            let version = try XCTUnwrap(outline.item(atRow: 1))
            let first = try XCTUnwrap(outline.item(atRow: 2))
            let second = try XCTUnwrap(outline.item(atRow: 3))
            XCTAssertEqual(outline.delegate?.outlineView?(outline, shouldSelectItem: heading), false)
            XCTAssertEqual(outline.delegate?.outlineView?(outline, shouldSelectItem: version), false)
            XCTAssertEqual(outline.level(forItem: version), 1)
            XCTAssertEqual(outline.level(forItem: first), 2)
            for row in 0...2 { XCTAssertFalse(outline.frameOfOutlineCell(atRow: row).isEmpty) }
            XCTAssertGreaterThan(outline.frameOfCell(atColumn: 0, row: 2).width, 700)

            outline.expandItem(first)
            try await self.wait(in: outline) { catalog.selection == "1" && outline.selectedRow == 2 }
            let detail = try XCTUnwrap(outline.item(atRow: 3))
            XCTAssertEqual(outline.delegate?.outlineView?(outline, shouldSelectItem: detail), false)
            XCTAssertEqual(outline.level(forItem: detail), outline.level(forItem: first) + 1)

            let down = String(try XCTUnwrap(UnicodeScalar(NSDownArrowFunctionKey)))
            let window = try XCTUnwrap(outline.window)
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: [.numericPad, .function], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: down, charactersIgnoringModifiers: down, isARepeat: false, keyCode: 125))
            outline.keyDown(with: event)
            try await self.wait(in: outline) { catalog.selection == "2" && outline.isItemExpanded(second) }
            XCTAssertFalse(outline.isItemExpanded(first))
            XCTAssertTrue(outline.isItemExpanded(heading))
            XCTAssertEqual(outline.selectedRow, 3)
            XCTAssertEqual(outline.numberOfRows, 6)

            outline.collapseItem(second)
            try await self.wait(in: outline) { catalog.selection == nil && outline.selectedRow == -1 }
            XCTAssertEqual(outline.numberOfRows, 5)
        }
    }

    func testClickingExpandedModelClosesOnlyItsDetails() async throws {
        try await withCatalog(count: 3, layout: .families) { catalog, outline, _ in
            catalog.selection = "1"
            try await self.wait(in: outline) { outline.selectedRow == 2 && outline.numberOfRows == 6 }
            let cell = outline.frameOfCell(atColumn: 0, row: 2)
            let point = outline.convert(NSPoint(x: cell.midX, y: cell.midY), to: nil)
            let window = try XCTUnwrap(outline.window)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
            outline.mouseDown(with: event)
            try await self.wait(in: outline) {
                catalog.selection == nil && outline.selectedRow == -1 && outline.numberOfRows == 5
            }
            XCTAssertTrue(outline.isItemExpanded(outline.item(atRow: 0)))
            XCTAssertTrue(outline.isItemExpanded(outline.item(atRow: 1)))
        }
    }

    func testFamilyDisclosureClosesSelectedDetailsAndSurvivesRegrouping() async throws {
        try await withCatalog(count: 3, layout: .families) { catalog, outline, defaults in
            let family = try XCTUnwrap(outline.item(atRow: 0))
            catalog.selection = "2"
            try await self.wait(in: outline) { outline.numberOfRows == 6 && outline.selectedRow == 3 }
            outline.collapseItem(family)
            try await self.wait(in: outline) {
                catalog.selection == nil && outline.selectedRow == -1 && outline.numberOfRows == 1
            }
            // All matching families can be folded while the headings remain usable.
            catalog.rows.append(Catalog.row(4))
            defaults.set(LocalModelLayout.list.rawValue, forKey: "localModels.layout")
            try await self.wait(in: outline) { outline.numberOfRows == 4 }
            defaults.set(LocalModelLayout.families.rawValue, forKey: "localModels.layout")
            try await self.wait(in: outline) { outline.numberOfRows == 1 }
            if let data = defaults.data(forKey: "localModels.collapsedVersions") {
                let closed = try JSONDecoder().decode(Set<LocalModelResults.Version>.self, from: data)
                XCTAssertEqual(closed, [], "Folding a family should preserve version preferences")
            }
            let restoredFamily = try XCTUnwrap(outline.item(atRow: 0))
            outline.expandItem(restoredFamily)
            try await self.wait(in: outline) { outline.numberOfRows == 6 }
            XCTAssertTrue(outline.isItemExpanded(restoredFamily))
            let version = try XCTUnwrap(outline.item(atRow: 1))
            XCTAssertTrue(outline.isItemExpanded(version))
            XCTAssertEqual(outline.numberOfChildren(ofItem: version), 4)
            XCTAssertNil(catalog.selection)
            XCTAssertEqual(outline.selectedRow, -1)
        }
    }

    func testReopeningJustCollapsedFamilyDoesNotRestoreSelectionOrDetails() async throws {
        try await withCatalog(count: 3, layout: .families) { catalog, outline, _ in
            let family = try XCTUnwrap(outline.item(atRow: 0))
            catalog.selection = "2"
            try await self.wait(in: outline) {
                catalog.selection == "2" && outline.selectedRow >= 0 && outline.numberOfRows == 6
            }
            let selectedModel = try XCTUnwrap(outline.item(atRow: outline.selectedRow))
            XCTAssertTrue(outline.isItemExpanded(selectedModel))

            outline.collapseItem(family)
            try await self.wait(in: outline) {
                catalog.selection == nil && outline.selectedRow == -1 && outline.numberOfRows == 1
            }
            XCTAssertFalse(outline.isItemExpanded(selectedModel))
            outline.expandItem(family)
            try await self.wait(in: outline) { outline.numberOfRows == 5 && outline.isItemExpanded(family) }

            XCTAssertNil(catalog.selection)
            XCTAssertEqual(outline.selectedRow, -1)
            XCTAssertFalse(outline.isItemExpanded(selectedModel))
        }
    }

    func testSelectionRevealsOffscreenDetailsAndSurvivesRegrouping() async throws {
        try await withCatalog(count: 40) { catalog, outline, defaults in
            catalog.selection = "40"
            try await self.wait(in: outline) {
                guard outline.selectedRow == 39, outline.numberOfRows == 41 else { return false }
                let detail = outline.rect(ofRow: 40)
                return detail.height >= catalog.detailHeight && outline.visibleRect.maxY >= detail.maxY
            }
            defaults.set(LocalModelLayout.families.rawValue, forKey: "localModels.layout")
            try await self.wait(in: outline) { outline.numberOfRows == 43 && outline.selectedRow == 41 }
            XCTAssertEqual(catalog.selection, "40")
            XCTAssertTrue(outline.isItemExpanded(outline.item(atRow: 41)))
            outline.cancelOperation(nil)
            try await self.wait(in: outline) { catalog.selection == nil && outline.numberOfRows == 42 }
        }
    }

    func testLiveUpdatesResizeTheSameDetailAndRemovingTheModelClearsSelection() async throws {
        try await withCatalog(count: 3) { catalog, outline, _ in
            catalog.selection = "1"
            try await self.wait(in: outline) {
                catalog.lastSetup != nil && outline.numberOfRows == 4 && outline.rect(ofRow: 1).height >= catalog.detailHeight
            }
            let cell = try XCTUnwrap(outline.view(atColumn: 0, row: 1, makeIfNecessary: false))
            // The cell's unconstrained fitting size always puts both groups on
            // one line. Use the fixture's known heights at each window width.
            let insets = outline.frameOfCell(atColumn: 0, row: 1).height - catalog.detailHeight
            @MainActor func detailFits(_ height: CGFloat) -> Bool {
                abs(outline.frameOfCell(atColumn: 0, row: 1).height - insets - height) < 1
            }
            let session = try XCTUnwrap(catalog.lastSetup)
            catalog.lastSetup = nil
            // A background inventory check changes the setup controls alone.
            // It does not publish transfer progress to the catalog.
            catalog.detailHeight = 160
            try await self.wait(in: outline) {
                catalog.lastSetup != nil && outline.rect(ofRow: 1).height >= 160 && detailFits(catalog.detailHeight)
            }
            XCTAssertEqual(catalog.lastSetup, session)
            catalog.lastSetup = nil
            catalog.rows[0] = Catalog.row(1, downloaded: 42)
            catalog.detailHeight = 92
            try await self.wait(in: outline) {
                catalog.lastSetup != nil && outline.rect(ofRow: 1).height < 160 && detailFits(catalog.detailHeight)
            }
            XCTAssertEqual(catalog.lastSetup, session)
            XCTAssertEqual(catalog.selection, "1")

            let window = try XCTUnwrap(outline.window)
            window.setContentSize(.init(width: 1100, height: 400))
            try await self.wait(in: outline) {
                outline.rect(ofRow: 1).height < catalog.detailHeight && detailFits(catalog.detailHeight / 2)
            }
            window.setContentSize(.init(width: 860, height: 400))
            try await self.wait(in: outline) {
                outline.rect(ofRow: 1).height >= catalog.detailHeight && detailFits(catalog.detailHeight)
            }
            XCTAssertEqual(catalog.selection, "1")

            XCTAssertTrue(outline.view(atColumn: 0, row: 1, makeIfNecessary: false) === cell)
            XCTAssertEqual(catalog.lastSetup, session)
            catalog.rows.removeFirst()
            try await self.wait(in: outline) { outline.numberOfRows == 2 && catalog.selection == nil }
            XCTAssertEqual(outline.selectedRow, -1)
            catalog.rows.removeAll()
            try await self.wait(in: outline) { outline.numberOfRows == 0 }
            XCTAssertFalse(outline.usesAlternatingRowBackgroundColors)
        }
    }
}
