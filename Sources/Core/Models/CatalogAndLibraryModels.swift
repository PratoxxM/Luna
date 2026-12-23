import Foundation

// MARK: - Catalog & Genre Filter Models (`/api/tv/v2/catalog/:kind`)

public struct TvGenreChip: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let slug: String
    public let label: String
    public let icon: String?
    public let accentColor: String?
    public let tmdbGenreIds: [Int]?
    public let browsePath: String
    public let catalogPath: String?

    public var id: String { "\(slug)#\(browsePath)" }
}

public struct TvCatalogGenreInfo: Codable, Equatable, Hashable, Sendable {
    public let slug: String
    public let label: String
    public let icon: String?
    public let tmdbGenreIds: [Int]?

    public init(slug: String, label: String, icon: String? = nil, tmdbGenreIds: [Int]? = nil) {
        self.slug = slug; self.label = label; self.icon = icon; self.tmdbGenreIds = tmdbGenreIds
    }
}

public struct TvCatalogResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let mediaType: String
    public let title: String
    public let genre: TvCatalogGenreInfo?
    public let sort: String
    public let localOnly: Bool
    public let unwatchedOnly: Bool
    public let page: Int
    public let limit: Int
    public let hasMore: Bool
    public let availableGenres: [TvGenreChip]?
    public let items: [TvMediaCard]
    public let degraded: Bool?

    public init(
        ok: Bool, mediaType: String, title: String, genre: TvCatalogGenreInfo? = nil,
        sort: String, localOnly: Bool, unwatchedOnly: Bool, page: Int, limit: Int,
        hasMore: Bool, availableGenres: [TvGenreChip]? = nil, items: [TvMediaCard], degraded: Bool? = nil
    ) {
        self.degraded = degraded
        self.ok = ok; self.mediaType = mediaType; self.title = title; self.genre = genre
        self.sort = sort; self.localOnly = localOnly; self.unwatchedOnly = unwatchedOnly
        self.page = page; self.limit = limit; self.hasMore = hasMore
        self.availableGenres = availableGenres; self.items = items
    }
}

// MARK: - Unified Library Hub Models (`/api/tv/v2/library`)

public struct TvLibraryCustomList: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let mediaType: String?
    public let sourceType: String?
    public let listMode: String?
    public let rowStyle: String?
    public let itemCount: Int
    public let browsePath: String

    public init(
        id: String, name: String, mediaType: String? = nil, sourceType: String? = nil,
        listMode: String? = nil, rowStyle: String? = nil, itemCount: Int = 0, browsePath: String
    ) {
        self.id = id; self.name = name; self.mediaType = mediaType; self.sourceType = sourceType
        self.listMode = listMode; self.rowStyle = rowStyle; self.itemCount = itemCount
        self.browsePath = browsePath
    }
}

public struct TvLibraryCounts: Codable, Equatable, Sendable {
    public var watchlist: Int
    public let localTotal: Int
    public let localMovies: Int?
    public let localSeries: Int?
    public let nvme: Int
    public let archive: Int
    public let vfs: Int
    public let customLists: Int
    public let customListsCount: Int?
    public let localMoviesNvme: Int?
    public let localMoviesArchive: Int?
    public let localSeriesNvme: Int?
    public let localSeriesArchive: Int?
    public var monitored: Int?
    public let monitoredMovies: Int?
    public let monitoredSeries: Int?
    public var watched: Int?
    public let watchedMovies: Int?
    public let watchedSeries: Int?

    public var resolvedCustomListsCount: Int {
        customListsCount ?? customLists
    }

    public init(
        watchlist: Int, localTotal: Int, localMovies: Int? = nil, localSeries: Int? = nil,
        nvme: Int, archive: Int, vfs: Int, customLists: Int = 0, customListsCount: Int? = nil,
        localMoviesNvme: Int? = nil, localMoviesArchive: Int? = nil,
        localSeriesNvme: Int? = nil, localSeriesArchive: Int? = nil,
        monitored: Int? = nil, monitoredMovies: Int? = nil, monitoredSeries: Int? = nil,
        watched: Int? = nil, watchedMovies: Int? = nil, watchedSeries: Int? = nil
    ) {
        self.watchlist = watchlist; self.localTotal = localTotal; self.localMovies = localMovies
        self.localSeries = localSeries; self.nvme = nvme; self.archive = archive; self.vfs = vfs
        self.customLists = customLists; self.customListsCount = customListsCount
        self.localMoviesNvme = localMoviesNvme; self.localMoviesArchive = localMoviesArchive
        self.localSeriesNvme = localSeriesNvme; self.localSeriesArchive = localSeriesArchive
        self.monitored = monitored; self.monitoredMovies = monitoredMovies; self.monitoredSeries = monitoredSeries
        self.watched = watched; self.watchedMovies = watchedMovies; self.watchedSeries = watchedSeries
    }

    enum CodingKeys: String, CodingKey {
        case watchlist, localTotal, localMovies, localSeries, nvme, archive, vfs, customLists, customListsCount
        case localMoviesNvme, localMoviesArchive, localSeriesNvme, localSeriesArchive
        case monitored, monitoredMovies, monitoredSeries, watched, watchedMovies, watchedSeries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.watchlist = try c.decode(Int.self, forKey: .watchlist)
        self.localTotal = try c.decode(Int.self, forKey: .localTotal)
        self.localMovies = try c.decodeIfPresent(Int.self, forKey: .localMovies)
        self.localSeries = try c.decodeIfPresent(Int.self, forKey: .localSeries)
        self.nvme = try c.decode(Int.self, forKey: .nvme)
        self.archive = try c.decode(Int.self, forKey: .archive)
        self.vfs = (try? c.decodeIfPresent(Int.self, forKey: .vfs)) ?? 0
        let explicitCustomLists = try c.decodeIfPresent(Int.self, forKey: .customLists)
        let explicitCount = try c.decodeIfPresent(Int.self, forKey: .customListsCount)
        self.customLists = explicitCustomLists ?? explicitCount ?? 0
        self.customListsCount = explicitCount
        self.localMoviesNvme = try c.decodeIfPresent(Int.self, forKey: .localMoviesNvme)
        self.localMoviesArchive = try c.decodeIfPresent(Int.self, forKey: .localMoviesArchive)
        self.localSeriesNvme = try c.decodeIfPresent(Int.self, forKey: .localSeriesNvme)
        self.localSeriesArchive = try c.decodeIfPresent(Int.self, forKey: .localSeriesArchive)
        self.monitored = try c.decodeIfPresent(Int.self, forKey: .monitored)
        self.monitoredMovies = try c.decodeIfPresent(Int.self, forKey: .monitoredMovies)
        self.monitoredSeries = try c.decodeIfPresent(Int.self, forKey: .monitoredSeries)
        self.watched = try c.decodeIfPresent(Int.self, forKey: .watched)
        self.watchedMovies = try c.decodeIfPresent(Int.self, forKey: .watchedMovies)
        self.watchedSeries = try c.decodeIfPresent(Int.self, forKey: .watchedSeries)
    }
}

public struct TvLibraryActiveFilters: Codable, Equatable, Sendable {
    public let tier: String?
    public let mediaType: String?
    public let sort: String?

    public init(tier: String? = nil, mediaType: String? = nil, sort: String? = nil) {
        self.tier = tier
        self.mediaType = mediaType
        self.sort = sort
    }
}

public struct TvStorageTierUsage: Codable, Equatable, Sendable {
    public let usedBytes: Int64
    public let totalBytes: Int64
    public let freeBytes: Int64
    public let usedPct: Double
    public let source: String?

    public init(
        usedBytes: Int64,
        totalBytes: Int64,
        freeBytes: Int64 = 0,
        usedPct: Double = 0,
        source: String? = nil
    ) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.usedPct = usedPct
        self.source = source
    }

    public var clampedUsedFraction: Double {
        if usedPct.isFinite && usedPct > 0 {
            return min(1.0, max(0.0, usedPct / 100.0))
        }
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(max(0, usedBytes)) / Double(totalBytes)))
    }

    public var formattedCapacityRange: String {
        LunaByteFormatter.formatDecimalCapacityRange(usedBytes: usedBytes, totalBytes: totalBytes)
    }

    public var formattedCapacityWithFreeSpace: String {
        LunaByteFormatter.formatDecimalCapacityWithFreeSpace(
            usedBytes: usedBytes,
            totalBytes: totalBytes,
            freeBytes: freeBytes
        )
    }
}

public struct TvLibraryStorageSummary: Codable, Equatable, Sendable {
    public let nvme: TvStorageTierUsage?
    public let archive: TvStorageTierUsage?

    public init(nvme: TvStorageTierUsage? = nil, archive: TvStorageTierUsage? = nil) {
        self.nvme = nvme
        self.archive = archive
    }
}

public struct TvLibraryResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let section: String
    public let activeFilters: TvLibraryActiveFilters?
    public let storage: TvLibraryStorageSummary?
    public var counts: TvLibraryCounts
    public var watchlist: [TvMediaCard]
    public var localItems: [TvMediaCard]
    public let localHasMore: Bool?
    public var monitoredItems: [TvMediaCard]?
    public let monitoredHasMore: Bool?
    public var watchedItems: [TvMediaCard]?
    public let watchedHasMore: Bool?
    public let customLists: [TvLibraryCustomList]?

    public var resolvedCustomLists: [TvLibraryCustomList] {
        customLists ?? []
    }

    public init(
        ok: Bool, section: String, activeFilters: TvLibraryActiveFilters? = nil,
        storage: TvLibraryStorageSummary? = nil,
        counts: TvLibraryCounts, watchlist: [TvMediaCard],
        localItems: [TvMediaCard], localHasMore: Bool? = nil,
        monitoredItems: [TvMediaCard]? = nil, monitoredHasMore: Bool? = nil,
        watchedItems: [TvMediaCard]? = nil, watchedHasMore: Bool? = nil,
        customLists: [TvLibraryCustomList]? = nil
    ) {
        self.ok = ok; self.section = section; self.activeFilters = activeFilters; self.storage = storage
        self.counts = counts; self.watchlist = watchlist
        self.localItems = localItems; self.localHasMore = localHasMore
        self.monitoredItems = monitoredItems; self.monitoredHasMore = monitoredHasMore
        self.watchedItems = watchedItems; self.watchedHasMore = watchedHasMore
        self.customLists = customLists
    }

    enum CodingKeys: String, CodingKey {
        case ok, section, activeFilters, storage, counts, watchlist, localItems, localHasMore
        case monitoredItems, monitoredHasMore, watchedItems, watchedHasMore, customLists
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = try c.decode(Bool.self, forKey: .ok)
        self.section = try c.decode(String.self, forKey: .section)
        self.activeFilters = try c.decodeIfPresent(TvLibraryActiveFilters.self, forKey: .activeFilters)
        self.storage = try c.decodeIfPresent(TvLibraryStorageSummary.self, forKey: .storage)
        self.counts = try c.decode(TvLibraryCounts.self, forKey: .counts)
        self.watchlist = try c.decode([TvMediaCard].self, forKey: .watchlist)
        self.localItems = try c.decode([TvMediaCard].self, forKey: .localItems)
        self.localHasMore = try c.decodeIfPresent(Bool.self, forKey: .localHasMore)
        self.monitoredItems = try c.decodeIfPresent([TvMediaCard].self, forKey: .monitoredItems)
        self.monitoredHasMore = try c.decodeIfPresent(Bool.self, forKey: .monitoredHasMore)
        self.watchedItems = try c.decodeIfPresent([TvMediaCard].self, forKey: .watchedItems)
        self.watchedHasMore = try c.decodeIfPresent(Bool.self, forKey: .watchedHasMore)
        self.customLists = try c.decodeLossyArrayIfPresent(TvLibraryCustomList.self, forKey: .customLists)
    }
}

private struct IgnoredLossyJSONElement: Decodable {
    init(from decoder: Decoder) throws {
        if var arr = try? decoder.unkeyedContainer() {
            while !arr.isAtEnd {
                _ = try arr.decode(IgnoredLossyJSONElement.self)
            }
            return
        }
        if let dict = try? decoder.container(keyedBy: AnyCodingKey.self) {
            for key in dict.allKeys {
                _ = try dict.decode(IgnoredLossyJSONElement.self, forKey: key)
            }
            return
        }
        _ = try? decoder.singleValueContainer()
    }

    private struct AnyCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }
}

extension KeyedDecodingContainer {
    internal func decodeLossyArrayIfPresent<Element: Decodable>(
        _ type: Element.Type,
        forKey key: Key
    ) throws -> [Element] {
        guard contains(key) else { return [] }
        if (try? decodeNil(forKey: key)) == true {
            return []
        }
        var arrayContainer = try nestedUnkeyedContainer(forKey: key)
        var parsed: [Element] = []
        while !arrayContainer.isAtEnd {
            if let item = try? arrayContainer.decode(Element.self) {
                parsed.append(item)
            } else {
                guard (try? arrayContainer.decode(IgnoredLossyJSONElement.self)) != nil else {
                    break
                }
            }
        }
        return parsed
    }
}

// MARK: - Bootstrap & Room Profile Models

public struct TvRoomDefinition: Codable, Identifiable, Equatable, Sendable {
    public let roomId: String?
    public let roomName: String
    public let hardwareProfile: String
    public let equipmentLabel: String?
    public let atmosphere: String?
    public let speakerLayout: String?
    public let label: String?

    public var id: String { roomId ?? roomName }

    public init(
        roomId: String? = nil, roomName: String, hardwareProfile: String,
        equipmentLabel: String? = nil, atmosphere: String? = nil,
        speakerLayout: String? = nil, label: String? = nil
    ) {
        self.roomId = roomId; self.roomName = roomName; self.hardwareProfile = hardwareProfile
        self.equipmentLabel = equipmentLabel; self.atmosphere = atmosphere
        self.speakerLayout = speakerLayout; self.label = label
    }
}

public struct TvBootstrapServerCapabilities: Codable, Equatable, Sendable {
    public let deviceRealtimeWs: Bool?

    public init(deviceRealtimeWs: Bool? = nil) {
        self.deviceRealtimeWs = deviceRealtimeWs
    }
}

public struct TvBootstrapServerInfo: Codable, Equatable, Sendable {
    public let deviceWebsocketPath: String?
    public let capabilities: TvBootstrapServerCapabilities?
    public let serverRev: Int?

    public init(
        deviceWebsocketPath: String? = nil,
        capabilities: TvBootstrapServerCapabilities? = nil,
        serverRev: Int? = nil
    ) {
        self.deviceWebsocketPath = deviceWebsocketPath
        self.capabilities = capabilities
        self.serverRev = serverRev
    }
}

public struct TvBootstrapResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let serverRev: Int?
    public let pendingHandoff: TvPendingCommand?
    public let server: TvBootstrapServerInfo?
    public let device: TvPairedDeviceInfo
    public let defaultRooms: [TvRoomDefinition]?
    public let storage: TvLibraryStorageSummary?

    public var resolvedServerRev: Int? {
        serverRev ?? server?.serverRev
    }

    public init(
        ok: Bool,
        device: TvPairedDeviceInfo,
        defaultRooms: [TvRoomDefinition]? = nil,
        server: TvBootstrapServerInfo? = nil,
        serverRev: Int? = nil,
        pendingHandoff: TvPendingCommand? = nil,
        storage: TvLibraryStorageSummary? = nil
    ) {
        self.ok = ok
        self.serverRev = serverRev
        self.pendingHandoff = pendingHandoff
        self.server = server
        self.device = device
        self.defaultRooms = defaultRooms
        self.storage = storage
    }
}
