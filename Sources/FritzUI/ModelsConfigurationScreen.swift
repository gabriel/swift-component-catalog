import SwiftUI

/// The complete Models page, including the same editor used by Fritz's app.
public struct ModelsConfigurationScreen<Store: ModelsProviderStore, Runtime: ModelsRuntimeStore>: View {
    @Bindable private var store: Store
    @Bindable private var runtime: Runtime
    @State private var editor: ModelsEditorSelection?

    public init(store: Store, runtime: Runtime) {
        self.store = store; self.runtime = runtime
    }

    public var body: some View {
        ModelsConfigurationView(store: store, localModels: runtime, editor: $editor)
            .sheet(item: $editor) {
                ModelsProviderEditor(store: store, localModels: runtime, existing: $0.connection, initialPreset: $0.preset)
            }
            .task { await store.refresh(); await runtime.refresh() }
    }
}
