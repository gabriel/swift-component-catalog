import FritzChatCore
import SwiftUI

extension LocalModelHardware {
    func formattedBudget(requiresMetal: Bool) -> String {
        let gib = Double(memoryBudget(requiresMetal: requiresMetal)) / 1_073_741_824
        return gib.formatted(.number.precision(.fractionLength(1))) + " GiB"
    }
}

/// Share the column layout between the sort buttons and the single-line
/// summaries. The selected model's controls span the full list width below it.
struct LocalModelLine: View {
    var row: LocalModelRow?
    let hardware: LocalModelHardware
    let sortedBy: LocalModelSort?
    let width: CGFloat
    let showsTree: Bool
    var showsEstimatedSpeed = false
    var sort: ((LocalModelSort.Column) -> Void)?
    var expanded = false
    var groupsVariants = false
    var variants: LocalModelResults.Variants?
    var shared: Set<LocalModelSort.Column> = []
    var pick = false

    private var isVariant: Bool { variants == nil && !shared.isEmpty }

    // Summary and header always use the same width. Keep the selected
    // secondary column visible when space is tight. Version is menu-only.
    var secondaryColumns: Set<LocalModelSort.Column> {
        if showsTree {
            if groupsVariants, sortedBy?.column == .quantization || sortedBy?.column == .variant { return [.memory] }
            // Build names already contain the family and specs. Use that space
            // for the memory estimate, or the field the user chose to compare.
            let comparisons: [LocalModelSort.Column] = [.size, .active, .quantization, .variant, .context, .released]
            if let column = sortedBy?.column, comparisons.contains(column) { return [column] }
            return [.memory]
        }
        let columns: [LocalModelSort.Column] = groupsVariants
            ? [.memory, .family, .context, .released] : [.family, .memory, .context, .released]
        let available = width - (showsEstimatedSpeed ? 96 : 0) + (groupsVariants ? 133 : 0)
        let count = max(groupsVariants ? 1 : 0, [980, 1060, 1190, 1280].prefix { available >= $0 }.count)
        if let column = sortedBy?.column, columns.contains(column) {
            return Set([column] + columns.filter { $0 != column }.prefix(max(0, count - 1)))
        }
        return Set(columns.prefix(count))
    }

    var body: some View {
        let secondary = secondaryColumns
        // Preserve the model name and quantization at compact widths.
        // Parameter counts are also in the name and remain sortable via the menu.
        let showCounts = !showsTree && (!showsEstimatedSpeed || width >= 920)
        HStack(spacing: showsTree ? 16 : 6) {
            column(.name) { row in
                HStack(spacing: 6) {
                    if let variants {
                        Text(variants.key.title).fontWeight(.medium).truncationMode(.middle)
                            .help(variants.key.repository)
                        Text("\(variants.rows.count) variants").font(.caption).foregroundStyle(.secondary)
                            .fixedSize()
                    } else {
                        Text(isVariant ? row.comparison.quantization?.name ?? row.name : row.name)
                            .truncationMode(.middle).help([row.name, row.help].joined(separator: "\n"))
                        if pick { Text("Pick").font(.caption).foregroundStyle(.secondary) }
                    }
                    if !row.isChat { Text(row.kind).font(.caption).foregroundStyle(.secondary) }
                    if variants == nil && row.descriptor?.runtimeVerified == false {
                        Image(systemName: "exclamationmark.triangle").help("Unverified chat")
                            .accessibilityLabel("Unverified chat")
                    }
                    Spacer(minLength: 0)
                    // The full capability list is in the expanded row.
                    if variants == nil && row.capabilities.contains("Verified tools") {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(FritzStatusColor.success)
                            .accessibilityLabel("Verified tools").help("Verified tools")
                    }
                }
            }
            .padding(.leading, showsTree ? 4 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            column(.score) { row in
                if let score = row.score {
                    Text(score.label).monospacedDigit().fontWeight(.medium)
                        .accessibilityLabel(score.explanation).help(score.explanation)
                } else {
                    Text("—").foregroundStyle(.secondary)
                        .accessibilityLabel("No catalog score").help("No published score for this model.")
                }
            }.frame(width: 54, alignment: .leading)
            if showsEstimatedSpeed {
                column(.speed) { row in
                    if let range = row.estimatedTokensPerSecond {
                        let label = "\(range.lowerBound)–\(range.upperBound)"
                        let details = "Estimated output on this Mac after loading, \(label) tokens per second."
                        Text(label).monospacedDigit().help(details)
                            .accessibilityLabel("Estimated tokens per second").accessibilityValue(label)
                    } else {
                        Text("—").foregroundStyle(.secondary)
                            .accessibilityLabel("Speed estimate unavailable")
                            .help("No speed estimate for this model on this Mac.")
                    }
                }.frame(width: 90, alignment: .leading)
            }
            column(.popularity) { row in
                Text(row.popularity?.formatted() ?? "—")
                    .monospacedDigit().minimumScaleFactor(0.8)
                    .accessibilityLabel("Popularity").accessibilityValue(row.popularityDetails)
                    .help(row.popularityDetails)
            }.frame(width: 88, alignment: .leading)
            if secondary.contains(.family) {
                column(.family) { row in
                    Text(row.family).help(row.family)
                }.frame(width: 88, alignment: .leading)
            }
            if showCounts || sortedBy?.column == .size {
                column(.size) { row in
                    Text(parameterCount(row.comparison.parametersB)).monospacedDigit()
                }.frame(width: 45, alignment: .leading)
            }
            if showCounts || sortedBy?.column == .active {
                column(.active) { row in
                    Text(parameterCount(row.comparison.activeParametersB)).monospacedDigit()
                }.frame(width: 51, alignment: .leading)
            }
            if !groupsVariants && (!showsTree || secondary.contains(.quantization)) {
                column(.quantization) { row in
                    Text(row.comparison.quantization?.format ?? "—")
                        .help(row.comparison.quantization?.name ?? "Unknown quantization")
                }.frame(width: 66, alignment: .leading)
            }
            if !groupsVariants && (!showsTree || secondary.contains(.variant)) {
                column(.variant) { row in
                    Text(row.comparison.quantization?.variant ?? "—")
                        .help(row.comparison.quantization?.name ?? "Unknown quantization")
                }.frame(width: 55, alignment: .leading)
            }
            // At minimum width a manually selected secondary metric takes
            // the hardware column's place. Keep the rankings visible.
            if groupsVariants || showsTree || width >= 890 || secondary.isEmpty {
                Group {
                    if variants != nil { Color.clear }
                    else if let row { fit(row) }
                    else { Text("This Mac").font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                }
                .frame(width: 104, alignment: .leading)
            }
            if secondary.contains(.released) {
                column(.released) { row in
                    Text(row.releaseDate ?? "—").monospacedDigit().foregroundStyle(.secondary)
                }.frame(width: 86, alignment: .leading)
            }
            if secondary.contains(.memory) {
                column(.memory) { row in
                    if let descriptor = row.descriptor {
                        let estimate = localMemory(for: descriptor, quantized: row.quantized)
                        Text(estimate.title).help(estimate.details).accessibilityLabel(estimate.details)
                            .monospacedDigit()
                    } else if let memory = row.reference?.memory {
                        Text(memory.title).help(memory.details).accessibilityLabel(memory.details)
                            .monospacedDigit()
                    } else {
                        Text("—").help("RAM estimate unavailable.")
                    }
                }.frame(width: 68, alignment: .leading)
            }
            if secondary.contains(.context) {
                column(.context) { row in
                    if let context = row.reference?.context {
                        Text(context.title).help(context.details)
                    } else {
                        let context = localContext(for: row)
                        HStack(spacing: 5) {
                            Text(context.title).help(context.details).accessibilityLabel(context.details)
                            if let title = row.cache?.title {
                                Text(title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .help(row.kvCacheDetails)
                                    .accessibilityLabel("KV cache: \(title)")
                            }
                        }
                    }
                }.frame(width: 118, alignment: .leading)
            }
            column(sortedBy?.column == .status ? .status : .download) { row in
                if let variants {
                    ZStack(alignment: .leading) {
                        Color.clear
                        if !expanded { variantStatus(variants) }
                    }
                } else {
                    download(row)
                }
            }.frame(width: 102, alignment: .leading)
        }
        .font(.callout)
        .lineLimit(1)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func variantStatus(_ variants: LocalModelResults.Variants) -> some View {
        if let busy = variants.rows.first(where: { $0.download?.isBusy == true }) {
            download(busy)
        } else if let running = variants.rows.first(where: \.isRunning) {
            download(running)
        } else if let failed = variants.rows.first(where: { if case .failed = $0.download { return true }; return false }) {
            download(failed)
        } else {
            let installed = variants.rows.filter { $0.installed == true }.count
            if installed > 0 { Text("\(installed) installed").foregroundStyle(.secondary) }
        }
    }

    private func parameterCount(_ billions: Double?) -> String {
        guard let billions else { return "—" }
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
        if billions < 0.5 {
            return (billions * 1000).formatted(format) + "M"
        }
        return billions.formatted(format) + "B"
    }

    @ViewBuilder private func column<Cell: View>(
        _ column: LocalModelSort.Column, @ViewBuilder cell: (LocalModelRow) -> Cell
    ) -> some View {
        if let row {
            if column == .name || column == .download || column == .status ||
                shared.contains(column) == (variants != nil) {
                cell(row)
            } else {
                Color.clear
            }
        } else {
            Button {
                sort?(column)
            } label: {
                HStack(spacing: 3) {
                    Text(column.title)
                    if let sortedBy, sortedBy.column == column {
                        Image(systemName: sortedBy.order == .reverse ? "chevron.down" : "chevron.up")
                            .imageScale(.small)
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(sortedBy?.column == column ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(column.help)
            .accessibilityLabel("Sort by \(column.title)")
            .accessibilityValue(sortedBy?.column != column ? "" : sortedBy?.order == .reverse ? "Descending" : "Ascending")
        }
    }

    @ViewBuilder private func download(_ row: LocalModelRow) -> some View {
        if let download = row.download, download.isBusy {
            if expanded {
                Text(download == .checking ? "Preparing…" : download.downloadStatus ?? "")
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.8)
                    .help(download.downloadStatus ?? "")
            } else {
                HStack(spacing: 6) {
                    ProgressView(value: download.fraction).progressViewStyle(.linear).controlSize(.small)
                    if let fraction = download.fraction {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .font(.caption).monospacedDigit().fixedSize()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.name) download")
                .accessibilityValue(download.downloadStatus ?? "")
                .help(download.downloadStatus ?? "")
            }
        } else if case .failed(let message) = row.download {
            Label("Failed", systemImage: "exclamationmark.triangle")
                .foregroundStyle(FritzStatusColor.failure).help(message)
        } else if let download = row.reference?.download {
            Text(download.title).monospacedDigit().help(download.details)
        } else if let activity = row.activity {
            Text(activity).foregroundStyle(row.isRunning ? FritzStatusColor.success : .secondary).help(activity)
        } else if let model = row.descriptor {
            let size = ByteCountFormatter.string(fromByteCount: Int64(clamping: model.size), countStyle: .file)
            let details = "\(row.status) · \(size)"
            Label(size, systemImage: row.installed == true ? "checkmark.circle.fill" : "arrow.down.circle")
                .labelStyle(.titleAndIcon).monospacedDigit()
                .foregroundStyle(row.installed == true ? .primary : .secondary)
                .help(details).accessibilityLabel(details)
        }
    }

    @ViewBuilder private func fit(_ row: LocalModelRow) -> some View {
        if let model = row.descriptor {
            let amount = hardware.formattedBudget(requiresMetal: model.requiresMetal)
            let budget = "About \(amount) available for model buffers after accounting for other apps and memory reserves."
            switch hardware.fit(for: model, quantized: row.quantized) {
            case .needsMetal:
                Text("Needs Metal").foregroundStyle(FritzStatusColor.warning)
            case .belowRecommendation:
                Text("\(model.memoryGB) GB rec.").foregroundStyle(FritzStatusColor.warning)
                    .help("\(model.memoryGB) GB recommended. This Mac has \(hardware.memoryGB) GB.")
            case .mayFit:
                Text("May fit").foregroundStyle(.secondary)
                    .help("The weights exceed the current budget. Closing other apps may free enough memory. \(budget)")
            case .insufficientMemory:
                Text("Low memory").foregroundStyle(FritzStatusColor.warning)
                    .help("The weights alone could use the entire memory budget. \(budget)")
            case .reducedContext:
                Text("Less context").foregroundStyle(FritzStatusColor.warning)
                    .help("The reference window would use up the memory budget. Chat can try a shorter window or 8-bit cache. \(budget)")
            case .likely:
                if let run = hardware.matchingRun(for: model),
                   let low = run.minimumAvailableGiB, let summary = run.summary {
                    Text("Test · \(low.formatted(.number.precision(.fractionLength(2)))) GiB left")
                        .font(.caption)
                        .help("Lowest estimated memory available during a test on \(summary)")
                        .accessibilityLabel("Verified on \(summary)")
                } else {
                    Text("Likely fits").foregroundStyle(.secondary)
                        .help("\(budget) The runtime checks the full allocation at load time.")
                }
            }
        } else {
            Text("—").help("No hardware recommendation available.")
        }
    }

    private func localMemory(for model: any LocalModelMetadata, quantized: Bool) -> (title: String, details: String) {
        let gibibyte = 1_073_741_824.0
        let weights = Double(model.residentWeightBytes) / gibibyte
        let weightsTitle = compactRAM(weights)
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
        guard let cache = model.kvCacheEstimate else {
            return (weightsTitle, "About \(weights.formatted(format)) GiB for model weights. Cache and compute memory estimates are unavailable.")
        }

        let context = "\(cache.tokens.formatted()) tokens"
        func details(for cacheBytes: UInt64, mode: String) -> String {
            let cacheSize = Double(cacheBytes) / gibibyte
            let total = (weights + cacheSize).formatted(format)
            return "\(mode) uses about \(total) GiB (\(cacheSize.formatted(format)) GiB for the KV cache)."
        }

        let standard = details(for: cache.standardBytes, mode: "Standard")
        let overhead = "Compute buffers and other runtime allocations add memory."
        let estimate = "At \(context), \(standard)"
        if let quantizedBytes = cache.quantizedBytes {
            let title = compactRAM(model.estimatedMemoryBytes(quantized: quantized) / gibibyte)
            return ((quantized ? "≅" : "") + title,
                    "\(estimate) \(details(for: quantizedBytes, mode: "8-bit")) \(overhead)")
        }
        if quantized {
            return (weightsTitle, "8-bit KV cache estimate unavailable. The displayed value covers model weights. \(estimate) \(overhead)")
        }
        return (compactRAM(model.estimatedMemoryBytes(quantized: false) / gibibyte), "\(estimate) \(overhead)")
    }

    private func localContext(for row: LocalModelRow) -> (title: String, details: String) {
        let context = row.context
        guard let maximum = row.maximumContext, let available = row.contextTokens else {
            return ("Unknown", "Context limit unknown")
        }
        guard row.isChat else {
            return (ModelContext.compactTokenCount(UInt64(maximum)), context?.summary ?? "Context limit unknown")
        }
        let maximumTitle = ModelContext.compactTokenCount(UInt64(maximum))
        let availableTitle = ModelContext.compactTokenCount(UInt64(available))
        let title = available == maximum ? maximumTitle : "\(availableTitle)/\(maximumTitle)"
        let maximumDetails = "Model maximum: \(maximum.formatted()) tokens."
        if let active = row.cache?.active {
            return (title, "Current chat window uses \(active.contextTokens.formatted()) tokens. \(maximumDetails)")
        }
        if let fit = row.automaticContextFit {
            return (title,
                    "Last window on this Mac: \(fit.formatted()) tokens. \(maximumDetails) Available memory can change between chats.")
        }
        return (title, "\(maximumDetails) Chat fits the window to available memory when the model loads.")
    }
}

private extension LocalModelSort.Column {
    var help: String {
        switch self {
        case .score: "The catalog supplies the base model’s score before quantization. A dash means no score is available."
        case .speed: "Estimated output tokens per second on this Mac after loading. Sort by the midpoint of each range."
        case .popularity: "All-time Hugging Face downloads for the source repository. Variants share one count."
        case .download: "Download size in bytes."
        case .size: "Total model parameters. B means billion and M means million."
        case .active: "Parameters active per token, including published effective counts."
        case .quantization: "GGUF quantization method and precision, such as IQ3 or Q4_K."
        case .variant: "Quantization grade from XXS to XXL, where available."
        default: "Sort by \(title)"
        }
    }
}

extension LocalModelSpecs.CatalogScore {
    var label: String { points.formatted() }

    var explanation: String {
        "\(source) \(label) · \(configuration) before quantization (\(asOf))"
    }
}

struct LocalModelScoreDetails: View {
    let comparison: LocalModelComparison
    let compact: Bool
    @State private var showingResults = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if let score = comparison.score {
                    if let url = URL(string: score.sourceURL), url.scheme == "https" {
                        Link(score.explanation, destination: url)
                    } else {
                        Text(score.explanation)
                    }
                } else {
                    Text("No published score for this model.").foregroundStyle(.secondary)
                }
                if let source = comparison.throughput {
                    if compact {
                        Spacer(minLength: 0)
                        Button("Throughput") { showingResults = true }
                            .buttonStyle(.link).fixedSize()
                            .accessibilityLabel("Show throughput measurements")
                            .popover(isPresented: $showingResults) {
                                VStack(alignment: .leading, spacing: 8) {
                                    scoreboard(source)
                                    measurements(source)
                                }
                                .fixedSize()
                                .padding()
                            }
                    } else {
                        scoreboard(source)
                    }
                }
            }
            if !compact, let source = comparison.throughput { measurements(source) }
        }
        .font(.callout)
    }

    private func scoreboard(_ source: LocalModelSpecs.KingyBenchmark) -> some View {
        HStack(spacing: 4) {
            Link("Kingy AI throughput", destination: URL(string: "https://kingy.ai/local-ai-scoreboard/")!)
                .help("llama.cpp · \(source.edition)")
            Text(source.fileSHA256 == nil ? "· Other builds" : "· This file").foregroundStyle(.secondary)
        }
    }

    private func measurements(_ source: LocalModelSpecs.KingyBenchmark) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            ForEach(source.measurements.indices, id: \.self) { index in
                let run = source.measurements[index]
                GridRow {
                    Text("\(run.tokensPerSecond.formatted()) tokens/s")
                    Text(run.hardware)
                    Text(run.file).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .help("\(run.file) · llama.cpp · \(run.tested)")
            }
        }
        .font(.caption).monospacedDigit()
    }
}
