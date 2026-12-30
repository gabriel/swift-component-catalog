import FritzChatCore
import SwiftUI

/// Both apps present the same native window with their own model inventory.
public struct LocalModelsWindow<Content: View>: Scene {
    private let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    public var body: some Scene {
        Window("Local Models", id: "local-models") {
            content().frame(minWidth: 860, minHeight: 400)
        }
        .defaultSize(width: 1180, height: 620)
        .defaultLaunchBehavior(.suppressed)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
    }
}

/// Both layouts share one selection. The host owns the selection's target
/// and the transfer, so removing a detail row never cancels a download.
public struct LocalModelsCatalog<Sources: View, Kinds: View, Actions: View, Details: View>: View {
    private let rows: [LocalModelRow]
    private let capabilities: Set<String>
    private let showsEstimatedSpeed: Bool
    private let groupsVariants: Bool
    private let offersRecommendedVariants: Bool
    private let allowsDownloadFilters: Bool
    private let clearHostFilters: (() -> Void)?
    private let resetID: UUID?
    private let openFile: (() -> Void)?
    private let importStatus: String?
    private let importModel: () -> Void
    private let isRefreshingCatalog: Bool
    private let refreshCatalog: (@MainActor () async -> String?)?
    private let sources: Sources
    private let kinds: Kinds
    private let actions: (String) -> Actions
    private let details: (String) -> Details
    @Environment(\.scenePhase) private var scenePhase
    private let hardwareSnapshot: (LocalModelMemory?) -> LocalModelHardware
    @State private var hardware = LocalModelHardware.current
    @Binding private var selection: String?
    @State private var query = ""
    @State private var catalogCurrent = false
    @State private var refreshError: String?
    @State private var detailSize: (id: String, height: CGFloat)?
    @State private var lineInsets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
    @State private var showingArchive = false
    @State private var focusedFamily: String?
    @State private var lineWidth: CGFloat = 0
    @State private var compactBenchmarks = false
    @State private var requiredCapabilities: Set<String> = []
    @AppStorage("localModels.layout") private var layout: LocalModelLayout = .list
    @AppStorage("localModels.collapsedFamilies") private var collapsedData: Data?
    @AppStorage("localModels.collapsedVersions") private var collapsedVersionData: Data?
    @AppStorage("localModels.sortOrder") private var localSortData: Data?
    @AppStorage("localModels.downloadFilter") private var downloadFilter: DownloadFilter = .all
    @AppStorage("localModels.showAllVariants") private var showAllVariants = false
    @AppStorage("localModels.runnableOnly") private var runnableOnly = false
    @AppStorage("localModels.abliteratedOnly") private var abliteratedOnly = false

    /// The host supplies its current activity and a manual check that returns
    /// a user-facing error on failure, or nil once the catalog is current.
    public init(rows: [LocalModelRow], selection: Binding<String?>, capabilities: Set<String>? = nil,
                showsEstimatedSpeed: Bool = false, offersRecommendedVariants: Bool = false,
                hardwareSnapshot: @escaping (LocalModelMemory?) -> LocalModelHardware = LocalModelHardware.current(replacing:),
                allowsDownloadFilters: Bool = true,
                clearHostFilters: (() -> Void)? = nil,
                resetID: UUID? = nil, openFile: (() -> Void)? = nil,
                importStatus: String? = nil, importModel: @escaping () -> Void,
                isRefreshingCatalog: Bool = false, refreshCatalog: (@MainActor () async -> String?)? = nil,
                @ViewBuilder sources: () -> Sources = { EmptyView() },
                @ViewBuilder kinds: () -> Kinds = { EmptyView() },
                @ViewBuilder actions: @escaping (String) -> Actions = { _ in EmptyView() },
                @ViewBuilder details: @escaping (String) -> Details) {
        self.rows = rows
        self.groupsVariants = rows.contains { $0.variantKey != nil }
        self.showsEstimatedSpeed = showsEstimatedSpeed
        self.offersRecommendedVariants = offersRecommendedVariants
        self.hardwareSnapshot = hardwareSnapshot
        self._selection = selection
        self.capabilities = capabilities ?? Set(rows.flatMap(\.capabilities))
        self.allowsDownloadFilters = allowsDownloadFilters
        self.clearHostFilters = clearHostFilters
        self.resetID = resetID
        self.openFile = openFile
        self.importStatus = importStatus
        self.importModel = importModel
        self.isRefreshingCatalog = isRefreshingCatalog
        self.refreshCatalog = refreshCatalog
        self.sources = sources()
        self.kinds = kinds()
        self.actions = actions
        self.details = details
    }

    private var collapsedFamilies: Set<String> {
        get { collapsedData.flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? [] }
        nonmutating set { collapsedData = try? JSONEncoder().encode(newValue.sorted()) }
    }

    private var collapsedVersions: Set<LocalModelResults.Version> {
        get { collapsedVersionData.flatMap { try? JSONDecoder().decode(Set<LocalModelResults.Version>.self, from: $0) } ?? [] }
        nonmutating set { collapsedVersionData = try? JSONEncoder().encode(newValue) }
    }

    // No preference means Score. An explicitly saved empty array selects
    // For This Mac. Existing saved column choices keep their direction.
    private var sortOrder: [LocalModelSort] {
        guard let localSortData,
              let saved = try? JSONDecoder().decode([LocalModelSort].self, from: localSortData),
              showsEstimatedSpeed || !saved.contains(where: { $0.column == .speed }) else { return LocalModelSort.bestFirst }
        return saved
    }

    private func sort(by column: LocalModelSort.Column) {
        let current = sortOrder.first
        let reverse = current?.column == column ? current?.order == .forward : column.initialOrder == .reverse
        let sort = LocalModelSort(column: column, order: reverse ? .reverse : .forward)
        localSortData = try? JSONEncoder().encode([sort])
    }

    private var showsTree: Bool { layout == .families && focusedFamily == nil }

    public var body: some View {
        let active = rows.lazy.compactMap { $0.cache?.active }.first
        let sort = sortOrder
        let results = LocalModelResults(rows, hardware: hardware, layout: layout, sort: sort, query: query,
            archive: showingArchive, family: focusedFamily, collapsedFamilies: collapsedFamilies,
            collapsedVersions: collapsedVersions, capabilities: requiredCapabilities, runnable: runnableOnly && allowsDownloadFilters,
            abliterated: abliteratedOnly && allowsDownloadFilters, download: allowsDownloadFilters ? downloadFilter : .all,
            recommendedOnly: offersRecommendedVariants && !showAllVariants)
        let ids = results.rows.map(\.id)
        VStack(spacing: 0) {
            modelFilters
            LocalModelLine(hardware: hardware, sortedBy: sort.first, width: lineWidth,
                           showsTree: showsTree, showsEstimatedSpeed: showsEstimatedSpeed, sort: self.sort, groupsVariants: groupsVariants)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { lineWidth = $0 }
                .padding(lineInsets).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            list(results, sort: sort.first)
                // Leave room for the selected row, pinned list header and
                // download controls when the window is close to minimum height.
                .onGeometryChange(for: Bool.self, of: { $0.size.height < 380 }) { compactBenchmarks = $0 }
                .overlay {
                    if results.groups.isEmpty && results.hasMatches {
                        ContentUnavailableView {
                            Label("No Recommended Variants", systemImage: "memorychip")
                        } description: {
                            Text("No matching file meets the current memory and compatibility checks. Close other apps and refresh, or try a smaller model.")
                        } actions: {
                            Button("Show All Variants") { showAllVariants = true }
                        }
                    } else if results.groups.isEmpty {
                        ContentUnavailableView {
                            Label("No Matching Models", systemImage: "magnifyingglass")
                        } actions: {
                            FritzButton("Clear Search and Filters") {
                                query = ""
                                clearFilters()
                            }
                        }
                    }
                }
        }
        .navigationTitle(showingArchive ? "Archived Models" : "Local Models")
        .searchable(text: $query, placement: .toolbar, prompt: "Search Models")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $layout) {
                    ForEach(LocalModelLayout.allCases, id: \.self) { layout in
                        Text(layout.rawValue).tag(layout)
                    }
                }
                .labelsHidden().pickerStyle(.segmented)
                .help("Show a single list or group models by family and major version")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if let refreshCatalog {
                    Button("Refresh Catalog", systemImage: catalogCurrent ? "checkmark" : "arrow.clockwise") {
                        hardware = hardwareSnapshot(active)
                        catalogCurrent = false
                        Task {
                            refreshError = await refreshCatalog()
                            catalogCurrent = refreshError == nil
                        }
                    }
                    .keyboardShortcut("r")
                    .disabled(isRefreshingCatalog)
                    .symbolEffect(.rotate, options: .repeating, isActive: isRefreshingCatalog)
                    .help(isRefreshingCatalog ? "Refreshing Catalog…" : catalogCurrent ? "Catalog Is Up to Date" : "Refresh Catalog")
                }
                Button("Pick a Random Model", systemImage: "shuffle") {
                    selection = results.randomID(excluding: selection)
                }
                .disabled(ids.isEmpty || (ids.count == 1 && ids.first == selection))
                .help("Show a random model from these results")
                Toggle("Archived Models", systemImage: "archivebox", isOn: $showingArchive)
                    .help(showingArchive ? "Show Current Models" : "Show Archived Models")
                if let openFile {
                    Button("Open GGUF…", systemImage: "folder", action: openFile).help("Open GGUF…")
                }
                Button(action: importModel) {
                    if let importStatus {
                        Label(importStatus, systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon)
                    } else {
                        Label("Import from Hugging Face…", systemImage: "square.and.arrow.down")
                    }
                }
                .help("Import from Hugging Face…")
            }
        }
        // Keep one memory snapshot while browsing. Download progress and
        // individual tokens must not reorder the list under the selection.
        .onChange(of: scenePhase) {
            if scenePhase == .active { hardware = hardwareSnapshot(active) }
        }
        .onChange(of: active, initial: true) { hardware = hardwareSnapshot(active) }
        .task(id: catalogCurrent) {
            guard catalogCurrent else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            catalogCurrent = false
        }
        .alert("Couldn’t Refresh Catalog", isPresented: Binding(
            get: { refreshError != nil }, set: { if !$0 { refreshError = nil } }
        )) { Button("OK") {} } message: { Text(refreshError ?? "") }
        .onChange(of: ids, initial: true) {
            if let selection, !ids.contains(selection) { self.selection = nil }
        }
        .onChange(of: resetID) {
            showingArchive = false
            focusedFamily = nil
            requiredCapabilities.removeAll()
            selection = nil
        }
        .onChange(of: allowsDownloadFilters) {
            if !allowsDownloadFilters { clearDownloadFilters() }
        }
    }

    private func list(_ results: LocalModelResults, sort: LocalModelSort?) -> some View {
        LocalModelOutline(groups: results.groups, selection: $selection, lineInsets: $lineInsets,
                          detailHeight: detailSize?.id == selection ? detailSize?.height : nil,
                          setCollapsed: { id, collapsed in
            switch id {
            case .family(let key):
                if collapsed { collapsedFamilies.insert(key) }
                else { collapsedFamilies.remove(key) }
            case .version(let key):
                if collapsed { collapsedVersions.insert(key) }
                else { collapsedVersions.remove(key) }
            case .picks, .models: break
            }
        }) { item in
            switch item {
            case let .heading(id, title, count):
                heading(id, title: title, count: count)
            case let .variants(group, expanded):
                LocalModelLine(row: group.rows[0], hardware: hardware, sortedBy: sort, width: lineWidth,
                               showsTree: showsTree, showsEstimatedSpeed: showsEstimatedSpeed, expanded: expanded,
                               groupsVariants: true, variants: group, shared: group.sharedColumns)
                    .frame(minHeight: 26)
            case let .model(row, shared, pick):
                modelRow(row, sort: sort, shared: shared, pick: pick).id(row.id)
            case .details(let id):
                VStack(alignment: .leading, spacing: 6) {
                    if let row = rows.first(where: { $0.id == id }), row.descriptor != nil {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(row.name).fontWeight(.medium).textSelection(.enabled)
                            Text(row.detailMetrics).font(.caption).foregroundStyle(.secondary)
                        }
                        if let count = results.recommendations?.variantCounts[id], let model = row.descriptor {
                            HStack(spacing: 12) {
                                Text(recommendationSummary(row, model: model))
                                    .font(.callout).foregroundStyle(.secondary)
                                if count > 1 {
                                    Button("Show All \(count) Variants") { showAllVariants = true }
                                        .buttonStyle(.link)
                                }
                            }
                        }
                        if row.score != nil || (row.isChat && row.comparison.throughput != nil) {
                            LocalModelScoreDetails(score: row.score, throughput: row.comparison.throughput,
                                                   compact: compactBenchmarks)
                        }
                    }
                    details(id)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6).padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
                // The hosting view's unconstrained ideal size misses wrapped lines.
                // Report the padded height at the width AppKit actually gave us.
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
                    if height > 0, selection == id { detailSize = (id, height) }
                }
                .id(id)
            }
        }
    }

    private func heading(_ id: LocalModelResults.Group.ID, title: String, count: Int) -> some View {
        let total = count == 1 ? "1 model" : "\(count) models"
        return HStack(spacing: 6) {
            switch id {
            case .family:
                Image(systemName: "folder.fill").foregroundStyle(.tint).accessibilityHidden(true)
                Text(title).font(.body.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(count, format: .number).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .accessibilityLabel(total)
                Spacer()
                Button {
                    focusedFamily = title
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.body).frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Show Only \(title)")
                .help("Show only models in the \(title) family")
            case .version:
                Text(title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader).accessibilityValue(total).help(total)
            case .picks, .models:
                Text(title).accessibilityAddTraits(.isHeader)
                if id == .picks {
                    Text("· Passed all 3 chat checks").fontWeight(.regular).foregroundStyle(.secondary)
                } else {
                    Text(count, format: .number).foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout.weight(.semibold))
        .lineLimit(1)
        .padding(.leading, showsTree ? 4 : 0)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    private func modelRow(_ row: LocalModelRow, sort: LocalModelSort?,
                          shared: Set<LocalModelSort.Column>, pick: Bool) -> some View {
        let expanded = selection == row.id
        return LocalModelLine(row: row, hardware: hardware, sortedBy: sort, width: lineWidth,
                              showsTree: showsTree, showsEstimatedSpeed: showsEstimatedSpeed, expanded: expanded,
                              groupsVariants: groupsVariants, shared: shared, pick: pick)
            .frame(minHeight: 26)
            .contextMenu {
                Button(expanded ? "Collapse Details" : "Show Details") {
                    selection = expanded ? nil : row.id
                }
                actions(row.id)
                Divider()
                if focusedFamily == nil {
                    Button("Show Only \(row.family)") { focusedFamily = row.family }
                } else {
                    Button("Show All Families") { focusedFamily = nil }
                }
                Menu("Filter Models") { localFilterOptions }
            }
    }

    private func recommendationSummary(_ row: LocalModelRow, model: any LocalModelMetadata) -> String {
        let budget = Double(hardware.memoryBudget(requiresMetal: model.requiresMetal))
        let remaining = (budget - model.estimatedMemoryBytes(quantized: row.quantized)) / 1_073_741_824
        let room = remaining.formatted(.number.precision(.fractionLength(1)))
        let scope = model.kvCacheEstimate.map { "at \($0.tokens.formatted()) tokens" } ?? "before cache"
        return "Estimated \(room) GiB left in the model budget \(scope)"
    }

    private var runnableHelp: String {
        "Meets RAM and Metal requirements and fits the estimated budget. Chat can use a shorter window or 8-bit cache."
    }

    private var modelFilters: some View {
        let active = requiredCapabilities.count + (abliteratedOnly ? 1 : 0)
            + (!showingArchive && downloadFilter != .all ? 1 : 0)
            + (offersRecommendedVariants && runnableOnly ? 1 : 0)
        let current = sortOrder.first
        return HStack(spacing: 8) {
            sources
            LocalModelSortMenu(column: current?.column, showsEstimatedSpeed: showsEstimatedSpeed) { column in
                if let column { sort(by: column) }
                else { localSortData = try? JSONEncoder().encode([LocalModelSort]()) }
            }
            .id(showsEstimatedSpeed)
            .fixedSize()
            .help("Score sorts by base model. For This Mac favors models that fit and passed chat checks.")
            familyFilter
            if offersRecommendedVariants {
                Picker("Variants", selection: $showAllVariants) {
                    Text("Recommended").tag(false)
                    Text("All Variants").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                .help("Recommended shows one file per model that likely fits this Mac, favoring chat checks, memory headroom and speed.")
            } else {
                ModelPickerFilterButton(title: "Runnable", isSelected: runnableOnly) { runnableOnly.toggle() }
                    .disabled(!allowsDownloadFilters)
                    .help(runnableHelp)
            }
            Menu(active == 0 ? "Filters" : "Filters (\(active))") { localFilterOptions }
                .fixedSize().help("Filter by capabilities, download status and more")
            if Kinds.self == EmptyView.self {
                let mac = hardware.chip.map { "\($0) · \(hardware.memoryGB) GB" } ?? hardware.summary
                let budget = hardware.metalAvailable
                    ? "\(hardware.formattedBudget(requiresMetal: true)) for models" : "Metal unavailable"
                let summary = "\(mac) · \(budget)"
                ViewThatFits(in: .horizontal) {
                    Label(summary, systemImage: "cpu")
                    Label("\(hardware.memoryGB) GB · \(budget)", systemImage: "cpu")
                    Label(budget, systemImage: "cpu")
                }
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                // Keep a long device name out of the window's intrinsic width.
                .frame(minWidth: 0, idealWidth: 180, maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(summary)
                .help("\(summary)\nEstimated budget for one model after allowing for other apps and Metal reserves. Chat checks again at load time.")
            } else {
                Spacer(minLength: 0)
                kinds
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { if !showsTree { Divider().accessibilityHidden(true) } }
    }

    private var familyFilter: some View {
        let families = Dictionary(grouping: rows, by: \.familyKey).values.compactMap { $0.first?.family }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return HStack(spacing: 4) {
            Menu {
                Button("All Families") { focusedFamily = nil }
                Divider()
                ForEach(families, id: \.self) { family in
                    Button(family) { focusedFamily = family }
                }
            } label: {
                Text(focusedFamily ?? "All Families").lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 140)
            .accessibilityLabel("Model family")
            .accessibilityValue(focusedFamily ?? "All Families")
            if focusedFamily != nil {
                Button("Show All Families", systemImage: "xmark.circle.fill") { focusedFamily = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain).help("Show All Families")
            }
        }
    }

    private func clearFilters() {
        showingArchive = false
        focusedFamily = nil
        clearHostFilters?()
        clearDownloadFilters()
        requiredCapabilities.removeAll()
    }

    private var localCapabilityOptions: some View {
        let options = capabilities
        return Group {
            if !requiredCapabilities.isEmpty {
                Button("Clear Capabilities") { requiredCapabilities.removeAll() }
                Divider()
            }
            ForEach(options.union(requiredCapabilities).sorted(), id: \.self) { tag in
                Toggle(tag, isOn: Binding(
                    get: { requiredCapabilities.contains(tag) },
                    set: { selected in
                        if selected { requiredCapabilities.insert(tag) }
                        else { requiredCapabilities.remove(tag) }
                    }))
            }
        }
    }

    private func clearDownloadFilters() {
        downloadFilter = .all
        runnableOnly = false
        abliteratedOnly = false
    }

    @ViewBuilder
    private var localFilterOptions: some View {
        if showingArchive || focusedFamily != nil || clearHostFilters != nil || downloadFilter != .all
            || runnableOnly || abliteratedOnly || !requiredCapabilities.isEmpty {
            Button("Clear Filters", action: clearFilters)
            Divider()
        }
        if layout == .families && (!collapsedFamilies.isEmpty || !collapsedVersions.isEmpty) {
            Button("Expand All Families") {
                collapsedFamilies.removeAll()
                collapsedVersions.removeAll()
            }
        }
        Toggle("Archived Models", isOn: $showingArchive)
        if !capabilities.isEmpty { Menu("Capabilities") { localCapabilityOptions } }
        if !showingArchive {
            Picker("Download Status", selection: $downloadFilter) {
                ForEach(DownloadFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .disabled(!allowsDownloadFilters)
        }
        Toggle("Runnable on This Mac", isOn: $runnableOnly)
            .help(runnableHelp)
            .disabled(!allowsDownloadFilters)
        Toggle("Abliterated", isOn: $abliteratedOnly)
            .disabled(!allowsDownloadFilters)
    }
}

// Keep the same items under the pointer while the catalog updates during menu tracking.
private struct LocalModelSortMenu: NSViewRepresentable {
    let column: LocalModelSort.Column?
    let showsEstimatedSpeed: Bool
    let choose: (LocalModelSort.Column?) -> Void
    private var title: String { column?.title ?? "For This Mac" }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let menu = NSMenu()
        func add(_ column: LocalModelSort.Column?) {
            let item = menu.addItem(withTitle: column?.title ?? "For This Mac",
                                    action: #selector(Coordinator.select(_:)), keyEquivalent: "")
            item.representedObject = column
            item.target = context.coordinator
        }
        add(nil)
        menu.addItem(.separator())
        for column in LocalModelSort.Column.allCases where column != .speed || showsEstimatedSpeed { add(column) }
        let icon = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: "Sort by")
        return NSPopUpButton(title: title, image: icon, pullDownMenu: menu)
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.choose = choose
        if button.title != title { button.title = title }
    }

    @MainActor final class Coordinator: NSObject {
        var choose: ((LocalModelSort.Column?) -> Void)?

        @objc func select(_ item: NSMenuItem) {
            choose?(item.representedObject as? LocalModelSort.Column)
        }
    }
}

extension SortComparator {
    package func compareValues<Value: Comparable>(
        _ lhs: Value?, _ rhs: Value?,
        using compare: (Value, Value) -> ComparisonResult = { lhs, rhs in
            if lhs < rhs { return .orderedAscending }
            return rhs < lhs ? .orderedDescending : .orderedSame
        }
    ) -> ComparisonResult {
        guard let lhs else { return rhs == nil ? .orderedSame : .orderedDescending }
        guard let rhs else { return .orderedAscending }
        return order == .forward ? compare(lhs, rhs) : compare(rhs, lhs)
    }
}
