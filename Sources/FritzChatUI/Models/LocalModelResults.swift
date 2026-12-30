import Foundation
import FritzChatCore

enum DownloadFilter: String, CaseIterable {
    case all = "All Download States"
    case downloaded = "Downloaded"
    case notDownloaded = "Not Downloaded"
}

enum LocalModelLayout: String, CaseIterable {
    case list = "List"
    case families = "Families"
}

struct LocalModelSort: SortComparator, Codable {
    enum Column: String, Codable, CaseIterable {
        case score, speed, popularity, family, name, version, size, active, quantization, variant
        case released, download, memory, context, status

        var title: String {
            switch self {
            case .score: "Score"
            case .speed: "Est. tokens/s"
            case .popularity: "Popularity"
            case .family: "Family"
            case .name: "Model"
            case .version: "Version"
            case .size: "Size"
            case .active: "Active"
            case .quantization: "Quant"
            case .variant: "Variant"
            case .released: "Released"
            case .download: "Download"
            case .memory: "Est. RAM"
            case .context: "Context"
            case .status: "Status"
            }
        }

        var initialOrder: SortOrder {
            switch self {
            case .score, .speed, .popularity, .version, .released: .reverse
            default: .forward
            }
        }
    }

    static let bestFirst = [Self(column: .score, order: .reverse)]
    let column: Column
    var order: SortOrder = .forward

    func compare(_ lhs: LocalModelRow, _ rhs: LocalModelRow) -> ComparisonResult {
        let left = lhs.comparison
        let right = rhs.comparison
        return switch column {
        case .score: compareValues(lhs.baseScore?.points, rhs.baseScore?.points)
        case .speed: compareValues(lhs.speedMidpoint, rhs.speedMidpoint)
        case .popularity: compareValues(lhs.popularity, rhs.popularity)
        case .family: compareValues(lhs.familyKey, rhs.familyKey, using: { $0.localizedStandardCompare($1) })
        case .name: compareValues(lhs.name, rhs.name, using: { $0.localizedStandardCompare($1) })
        case .version: compareValues(left.version, right.version, using: { $0.compare($1, options: [.numeric, .caseInsensitive]) })
        case .size: compareValues(left.parametersB, right.parametersB)
        case .active: compareValues(left.activeParametersB, right.activeParametersB)
        case .quantization: compareValues(left.quantization?.format, right.quantization?.format,
                                           using: { $0.localizedStandardCompare($1) })
        case .variant: compareValues(left.quantization?.variant, right.quantization?.variant) { a, b in
            let grades = LocalModelComparison.Quantization.grades
            guard let x = grades.firstIndex(of: a), let y = grades.firstIndex(of: b) else { return a.compare(b) }
            return x == y ? .orderedSame : x < y ? .orderedAscending : .orderedDescending
        }
        case .released: compareValues(lhs.releaseDate, rhs.releaseDate)
        case .status: compareValues(lhs.status, rhs.status, using: { $0.localizedStandardCompare($1) })
        case .download: compareValues(lhs.downloadBytes, rhs.downloadBytes)
        case .memory: compareValues(lhs.memoryBytes, rhs.memoryBytes)
        case .context: compareValues(lhs.contextValue, rhs.contextValue)
        }
    }
}

/// Compute one inventory for both layouts. Filtering before ranking keeps
/// picks relevant and ensures a random choice can never escape the results.
struct LocalModelResults {
    struct Version: Hashable, Codable {
        let family: String
        let title: String
    }

    struct Variants {
        let key: LocalModelRow.VariantKey
        let rows: [LocalModelRow]
        let pickID: String?

        var score: LocalModelSpecs.CatalogScore? {
            guard let score = rows.first?.baseScore,
                  rows.allSatisfy({ $0.baseScore == score }) else { return nil }
            return score
        }

        // Only values shared by every file belong on the parent.
        var sharedColumns: Set<LocalModelSort.Column> {
            let first = rows[0]
            var columns: Set<LocalModelSort.Column> = [.family, .popularity, .score]
            if rows.allSatisfy({ $0.comparison.parametersB == first.comparison.parametersB }) { columns.insert(.size) }
            if rows.allSatisfy({ $0.comparison.activeParametersB == first.comparison.activeParametersB }) { columns.insert(.active) }
            if rows.allSatisfy({ $0.releaseDate == first.releaseDate }) { columns.insert(.released) }
            if rows.allSatisfy({ $0.contextTokens == first.contextTokens && $0.cache?.title == first.cache?.title }) {
                columns.insert(.context)
            }
            return columns
        }
    }

    enum Listing {
        case single(LocalModelRow)
        case variants(Variants)
    }

    struct Group: Identifiable {
        enum ID: Hashable { case picks, models, family(String), version(Version) }
        let id: ID
        let title: String?
        let rows: [LocalModelRow]
        var collapsed = false
        var versions: [Group] = []

        // Group after filtering and sorting. The first matching file determines
        // the group's position, and a lone match keeps its direct setup action.
        var listings: [Listing] {
            var siblings = Dictionary(grouping: rows.filter { $0.variantKey != nil }, by: \.variantKey)
            return rows.compactMap { row in
                guard let key = row.variantKey else { return .single(row) }
                guard let files = siblings.removeValue(forKey: key) else { return nil }
                guard files.count > 1 else { return .single(row) }
                return .variants(Variants(key: key, rows: files, pickID: id == .picks ? row.id : nil))
            }
        }

        var visibleRows: [LocalModelRow] {
            if collapsed { return [] }
            return versions.isEmpty ? rows : versions.filter { !$0.collapsed }.flatMap(\.rows)
        }
    }

    let groups: [Group]
    let recommendations: LocalModelRecommendations?
    let hasMatches: Bool
    var rows: [LocalModelRow] { groups.flatMap(\.visibleRows) }

    init(_ rows: [LocalModelRow], hardware: LocalModelHardware, layout: LocalModelLayout = .list,
         sort: [LocalModelSort] = LocalModelSort.bestFirst, query: String = "", archive: Bool = false,
         family: String? = nil, collapsedFamilies: Set<String> = [], collapsedVersions: Set<Version> = [],
         capabilities: Set<String> = [], runnable: Bool = false, abliterated: Bool = false,
         download: DownloadFilter = .all, recommendedOnly: Bool = false) {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let familyKey = family?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = rows.filter { row in
            if let familyKey, row.familyKey != familyKey { return false }
            let model = row.descriptor
            let archived = model?.belongsInArchive(installed: row.installed == true || row.isRunning) ?? false
            guard archived == archive, row.matches(search), capabilities.isSubset(of: row.capabilities) else { return false }
            if runnable {
                guard let model, hardware.isRunnable(model, isChat: row.isChat, quantized: row.quantized) else { return false }
            }
            if abliterated && model?.isAbliterated != true { return false }
            if archive { return true }
            switch download {
            case .all: return true
            case .downloaded: return row.installed == true
            case .notDownloaded: return row.installed == false
            }
        }

        hasMatches = !filtered.isEmpty
        recommendations = recommendedOnly ? LocalModelRecommendations(matches: filtered, hardware: hardware) : nil
        let matches = recommendations?.rows ?? filtered
        let ordered: [LocalModelRow]
        if sort.isEmpty {
            let (picks, rest) = hardware.recommendations(from: matches, quantized: \.quantized) { $0.descriptor }
            if layout == .list, family == nil, search.isEmpty, !archive, !picks.isEmpty {
                let picked = Set(picks.compactMap(\.variantKey))
                let siblings = rest.filter { $0.variantKey.map(picked.contains) == true }
                let others = rest.filter { $0.variantKey.map(picked.contains) != true }
                var result = [Group(id: .picks, title: "Picks for this Mac", rows: picks + siblings)]
                if !others.isEmpty { result.append(Group(id: .models, title: "More models", rows: others)) }
                groups = result
                return
            }
            ordered = picks + rest
        } else {
            ordered = matches.sorted(using: sort + [LocalModelSort(column: .name)])
        }

        if layout == .families, family == nil {
            // Follow the selected sort at every level, in order of first appearance.
            func grouped(_ rows: [LocalModelRow], by key: (LocalModelRow) -> String) -> [[LocalModelRow]] {
                var groups = Dictionary(grouping: rows, by: key)
                return rows.compactMap { groups.removeValue(forKey: key($0)) }
            }
            groups = grouped(ordered, by: \.familyKey).map { family in
                let key = family[0].familyKey
                let versions = grouped(family, by: \.versionGroup).map { models in
                    let version = Version(family: key, title: models[0].versionGroup)
                    return Group(id: .version(version), title: version.title, rows: models,
                                 collapsed: collapsedVersions.contains(version))
                }
                return Group(id: .family(key), title: family[0].family, rows: family,
                             collapsed: collapsedFamilies.contains(key), versions: versions)
            }
        } else {
            groups = ordered.isEmpty ? [] : [Group(id: .models, title: nil, rows: ordered)]
        }
    }

    func randomID(excluding selection: String?) -> String? {
        rows.map(\.id).filter { $0 != selection }.randomElement()
    }
}
