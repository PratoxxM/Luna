import Foundation

/// Pure policy determining which inactive root tabs should shed their retained card grids
/// when tvOS emits an explicit memory warning.
public enum TabMemoryEvictionPolicy: Sendable {
    public static let memoryHeavyTabs: Set<MainNavigationTab> = [
        .home, .movies, .series, .library, .search
    ]

    public static func inactiveTabsToUnload(
        activeTab: MainNavigationTab,
        forceOnMemoryWarning: Bool = true
    ) -> Set<MainNavigationTab> {
        guard forceOnMemoryWarning else {
            return []
        }
        return memoryHeavyTabs.subtracting([activeTab])
    }
}
