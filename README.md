# Swift Component Catalog

Native macOS SwiftUI components used by [Fritz](https://github.com/gabriel/fritz) and [Hancho](https://github.com/gabriel/hancho). The **Component Catalog** app demonstrates the shared controls in 27 interactive examples.

## Explore the components

Use macOS 15 or newer with Xcode, Swift 6.3 or newer, and [mise](https://mise.jdx.dev).

```sh
mise trust mise.toml
mise setup
mise dev-open
```

`mise build` stages and signs `dist/ComponentCatalog.app`. You can also open `Package.swift` in Xcode and run the **ComponentCatalog** scheme.

- Browse Chat, Workspace, Controls, Models and Settings. Search by title, Swift type, or module. Select **Component Inspector** (⌥⌘I) to see the types and copy an import.
- Try light, dark, and system appearance. Use **Reset Example** (⌘R) to restore sample data. Projects and models share state with their sample windows.
- In **Projects & History**, select a project in the same sidebar Fritz uses. Choose **Projects** or **Chat Threads**, then **Open Workspace**. Create projects, send messages, switch conversations, and archive history. Both sidebar styles share the same data. Use ⌘0 to return to the catalog.
- Try an offline provider in **Connection Fields**. Reveal the sample key and refresh the models, including a simulated discovery failure.
- Open **Model Catalogs** for the full Local Models and Remote Models windows. **Setup & Downloads** includes simulated progress, cancellation, and failure. **Settings** (⌘,) presents the storage and update controls.

The examples use synthetic conversations, an in-memory model store and simulated integration and update services. They do not open provider connections, download weights, save API keys, move model files, or start a model process. Use sample values. Native preferences such as table layout can persist in the catalog’s own defaults. Explicit links, file panels, and copy actions use macOS as usual.

## Compare local models

Local Models opens with the highest **Score** first. Both apps and websites use the value and attribution in the [signed model catalog](https://github.com/gabriel/model-catalog/blob/main/docs/catalog.md#scores-and-benchmarks). The catalog currently uses the Artificial Analysis Intelligence Index for the base model before quantization. The score appears on the base model heading when all files share the same benchmark. Hover over it for attribution. Individual quantizations leave the score blank, even when a filter shows just one file. Expand a file for separate [Kingy AI throughput](https://kingy.ai/local-ai-scoreboard/) measurements. Choose **For This Mac** to prioritize hardware fit and verified chat.

**May fit** means closing other apps could make room for the model. **Low memory** means the weights would exhaust this Mac’s maximum model budget or there is no budget left after reserves. **Runnable** includes chat models estimated to fit with a shorter window (down to 4,096 tokens or the model limit) or 8-bit cache. **Likely fits** and automatic picks still use the reference window.

Hosts can enable **Est. tokens/s** with `showsEstimatedSpeed` and supply an `estimatedTokensPerSecond` range on each row. Both layouts show the midpoint under **Est. t/s** and sort fastest first. Hover to see the range. Click again for slowest first. Missing estimates appear as a dash and sort last in either direction.

Hancho opts into **Recommended** in Local Models. This shows one likely fit per model and repository after search and filters. It favors chat checks, results on matching hardware, memory headroom and a balance of precision and speed. Choose **All Variants** to compare the complete matching list. Other hosts retain the existing full list and Runnable control.

**Popularity** shows all-time Hugging Face downloads across the source repository. Counts of 1,000 or more use compact labels such as **10.3K**. Hover for the full total, repository name and snapshot date. All variants in one repository share its count. A dash means unavailable. Sort by **Popularity** for most downloads first or **Download** for file size. Both rankings stay visible in narrow windows.

Select **Families** to browse the tree by family and major version. Expand **Qwen → 4.x** to compare Qwen4 builds. Click the filter icon on a family to compare its versions, even when collapsed. The family menu works in either layout. Return to **All Families** to restore the grouped view. Sort by total or active parameters, quantization or variant using the **List** column headers or the sort menu. In **Families**, the chosen metric replaces **Est. RAM**. Family and Version are available in the sort menu without separate columns. Choose **Version** in the sort menu for numeric ordering. The catalog remembers the layout, sort direction and collapsed families and versions.

## Model Status

The toolbar popover shows live memory pressure, free and cached pages, pageable app memory, compression and swap. For loaded models it separates actual buffers, context use, batch sizes, KV precision and reused prompt tokens from the estimates at load time. Expand the model by selecting its name.

When a host resizes a context between turns, report the previous usable window and measured buffer total in `previousContextTokens` and `previousBufferBytes`. Model Status shows the change and the buffers added or released. The last completed turn keeps its own reuse figures even when the resize cleared the cache.

Pass `attempt` to `ModelStatusButton` to keep a rejected load and its budgets visible after unloading. If both budgets are exceeded, the shortfalls overlap because Metal uses unified memory. Set `inProcess` only when the model runs in the UI process. Metal reports allocations for the calling process.

## Example source

| Section | SwiftUI examples |
| --- | --- |
| Chat | [Conversation, composer, mentions, message usage, activity and Markdown](Sources/ComponentCatalog/ChatExamples.swift) |
| Workspace | [Projects, chat history, setup, tabs and split panes](Sources/ComponentCatalog/WorkspaceExamples.swift) and [inline threads](Sources/ComponentCatalog/SampleThreads.swift) |
| Controls | [Buttons, menus, dialogs, search, wrapping, lists and tables](Sources/ComponentCatalog/ControlExamples.swift) |
| Models | [Model and provider pickers](Sources/ComponentCatalog/PickerExamples.swift), [connection fields, provider setup, model catalogs, downloads, import, storage, sessions and Ollama](Sources/ComponentCatalog/ModelExamples.swift) |
| Settings | [Connected apps, services, MCP, remote access, WhatsApp and updates](Sources/ComponentCatalog/SettingsExamples.swift) |

## Use the libraries

Add `https://github.com/gabriel/swift-component-catalog.git` to your Swift package dependencies. Pin a reviewed commit in both your manifest and your lockfile. Pick the products your app needs.

```swift
.target(name: "MyApp", dependencies: [
    .product(name: "FritzChatUI", package: "swift-component-catalog"),
    .product(name: "FritzChatMarkdown", package: "swift-component-catalog"),
])
```

```swift
import FritzChatMarkdown
import FritzChatUI
import SwiftUI

struct Message: View {
    let text: String
    let copy: @MainActor () async -> Bool

    var body: some View {
        ChatReply(copy: copy) {
            ChatMarkdown(text, allowsAttachments: false)
        }
    }
}
```

| Product | Contents |
| --- | --- |
| [FritzChatCore](Sources/FritzChatCore) | Conversation history, mention drafts, hardware and local model contracts |
| [FritzChatUI](Sources/FritzChatUI) | Window style, controls, project navigation, composer, transcript, pickers, local catalog and dialogs |
| [FritzChatMarkdown](Sources/FritzChatMarkdown) | Textual rendering, selection, and attachment policy |
| [FritzModelCore](Sources/FritzModelCore) | Provider and model values, usage summaries, bundled model data, signed release projections, and integration transport contracts |
| [FritzUI](Sources/FritzUI) | Full model management, provider editors, downloads, activity rows, usage details, and integration settings. Re-exports FritzChatUI. |
| [FritzUpdateUI](Sources/FritzUpdateUI) | Update channels, Settings controls, and the Check for Updates command |
| [Bonsplit](Packages/Bonsplit) | Tab bars, draggable tabs and split panes |

The package has no dependency on either host. The chat products can be used without the full model catalog or Sparkle. Hosts supply persistence, process ownership, networking, and credentials through [model store protocols](Sources/FritzUI/ModelsConfigurationBackend.swift), [IntegrationTransport](Sources/FritzModelCore/IntegrationClient.swift), and [AppUpdateControlling](Sources/FritzUpdateUI). Fritz supplies its agent adapters in `FritzModelsRuntime`, state in `FritzState`, and the Sparkle lifecycle in `FritzUpdates`.

## Add and verify an example

Add a case and its searchable symbols in [Examples.swift](Sources/ComponentCatalog/Examples.swift) and render the real component from [ExampleView](Sources/ComponentCatalog/CatalogBrowser.swift). Keep sample services in the executable target.

`mise build-tests` compiles all suites. On a Mac with an active graphical session, `mise test` exercises the components and renders every gallery page in light and dark appearance. It uses nonactivating panels and captures only the current test process’s own sample windows. Set `CATALOG_PREVIEW_DIRECTORY` to an absolute output directory to save the native renders. On trusted pull requests, main pushes and manual runs, GitHub Actions runs all tests in the Tart VM and saves the light and dark PNGs for seven days as `component-catalog-previews`. Hosted jobs for outside contributors run the model checks. Both paths verify the locked build and staged bundle. Fritz’s Mac mini CI also runs these tests for its pinned revision, alongside its host-specific snapshot comparisons.

## License

The shared libraries and catalog app are [AGPL-3.0-only](LICENSE), extracted from Fritz. [Bonsplit](Packages/Bonsplit/LICENSE) retains its MIT license. Dependencies retain their respective licenses.
