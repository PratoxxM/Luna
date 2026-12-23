/// Decides what a (re)appearing custom row must fetch.
enum CustomRowReloadPolicy {
    enum Action: Equatable {
        case keep
        case reloadFirstPage
        /// Refetch pages until at least this many titles are loaded again.
        case refresh(loadedCount: Int)
    }

    static func action(
        loadedContentKey: String?,
        contentKey: String,
        loadedRefreshNonce: Int,
        refreshNonce: Int,
        itemCount: Int
    ) -> Action {
        guard loadedContentKey == contentKey, itemCount > 0 else { return .reloadFirstPage }
        return loadedRefreshNonce == refreshNonce ? .keep : .refresh(loadedCount: itemCount)
    }
}
