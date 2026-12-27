import FritzModelCore
import SwiftUI

package struct HuggingFaceImportSheet<Store: ModelsCatalogStore>: View {
    private let store: Store

    package init(store: Store) { self.store = store }

    package var body: some View {
        let importer = store.huggingFaceImport
        let transfer = importer.selectedFile.flatMap { store.modelDownloads[$0.id] }
        HuggingFaceImportDialog(
            importer: importer, state: transfer?.state ?? .available,
            isDownloading: transfer?.isDownloading == true, canDownload: !store.modelStorage.isBusy,
            lookup: { try await store.lookupRepository($0) },
            install: { repository, file in
                _ = store.modelDownloads.transfer(for: file, repository: repository, store: store).install()
            },
            stop: { transfer?.stopDownload() }
        ) {
            ModelStorageDestination(storage: store.modelStorage)
        }
    }
}
