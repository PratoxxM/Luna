import Foundation

public struct CatalogGenreCount: Equatable, Sendable {
    public let count: Int
    public let hasMore: Bool

    public init(count: Int, hasMore: Bool) {
        self.count = count
        self.hasMore = hasMore
    }
}

public struct CatalogGenreModalOption: Identifiable, Equatable, Sendable {
    public let chip: TvGenreChip
    public let localizedLabel: String
    public let titleCount: Int?
    public let hasMore: Bool

    public var id: String { chip.id }

    public init(
        chip: TvGenreChip,
        localizedLabel: String,
        titleCount: Int? = nil,
        hasMore: Bool = false
    ) {
        self.chip = chip
        self.localizedLabel = localizedLabel
        self.titleCount = titleCount
        self.hasMore = hasMore
    }

    public var countSubtitle: String? {
        guard let titleCount else { return nil }
        return hasMore ? "\(titleCount)+ titler" : LunaCopy.titlesCount(titleCount)
    }
}

extension CatalogBrowseViewModel {
    public static let maxCatalogPageLimit: Int = 60
    public static let maxAutoPaginationPages: Int = 20
    public static let combinedNorskMinimumInitialItems: Int = 18

    public nonisolated static func isNorwegianGenreChip(_ chip: TvGenreChip) -> Bool {
        let slug = chip.slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let label = chip.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return slug == "norsk" || label == "norsk"
    }

    public nonisolated static func matchesNorwegianFilter(
        _ card: TvMediaCard,
        norskItemIDs: Set<String>
    ) -> Bool {
        if norskItemIDs.contains(card.id) {
            return true
        }
        return card.badges?.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Norsk") == .orderedSame
        } == true
    }

    public nonisolated static func extractExplicitTotalCount(from rawData: Data) -> Int? {
        guard !rawData.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            return nil
        }
        for key in ["total", "totalCount", "totalItems", "totalEstimate"] {
            if let value = json[key] as? Int, value >= 0 {
                return value
            }
            if let number = json[key] as? NSNumber {
                let candidate = number.intValue
                if candidate >= 0 {
                    return candidate
                }
            }
        }
        return nil
    }

    public nonisolated static func buildGenreModalOptions(
        from availableGenres: [TvGenreChip],
        counts: [String: CatalogGenreCount]?
    ) -> [CatalogGenreModalOption] {
        var uniqueChips: [TvGenreChip] = []
        var seenSlugs: Set<String> = []
        for chip in availableGenres where !isNorwegianGenreChip(chip) {
            let normalizedSlug = chip.slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalizedSlug.isEmpty, seenSlugs.insert(normalizedSlug).inserted else { continue }
            uniqueChips.append(chip)
        }

        let hasCounts = counts.map { !$0.isEmpty } ?? false
        if !hasCounts {
            return uniqueChips.map { chip in
                CatalogGenreModalOption(
                    chip: chip,
                    localizedLabel: LunaCopy.localizedGenreLabel(chip.label),
                    titleCount: nil,
                    hasMore: false
                )
            }
        }

        var options: [CatalogGenreModalOption] = []
        for chip in uniqueChips {
            let normalizedSlug = chip.slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let countEntry = counts?[normalizedSlug]
            if let countEntry, countEntry.count <= 0 && !countEntry.hasMore {
                continue
            }
            options.append(
                CatalogGenreModalOption(
                    chip: chip,
                    localizedLabel: LunaCopy.localizedGenreLabel(chip.label),
                    titleCount: countEntry?.count,
                    hasMore: countEntry?.hasMore ?? false
                )
            )
        }

        return options.sorted { lhs, rhs in
            let lCount = lhs.titleCount ?? -1
            let rCount = rhs.titleCount ?? -1
            if lCount != rCount {
                return lCount > rCount
            }
            return lhs.localizedLabel.localizedCaseInsensitiveCompare(rhs.localizedLabel) == .orderedAscending
        }
    }

    internal func norskScopeKey() -> String {
        "\(mediaType)#\(localOnly)#\(unwatchedOnly)"
    }

    internal func genreCountsScope() -> String {
        "\(mediaType)#\(localOnly)#\(unwatchedOnly)#\(norskOnly)"
    }

    internal func resolveNorskItemIDs(
        client: any CatalogClientProviding,
        forceRefresh: Bool = false
    ) async -> Set<String> {
        let scope = norskScopeKey()
        if !forceRefresh, let cached = norskItemIDsByScope[scope] {
            return cached
        }

        var collected: Set<String> = []
        var fetchedComplete = false

        for page in 1...Self.maxAutoPaginationPages {
            guard !Task.isCancelled else { return collected }
            do {
                let result = try await client.fetchCatalogConditional(
                    kind: mediaType,
                    genre: "norsk",
                    sort: "popular",
                    localOnly: localOnly,
                    unwatchedOnly: unwatchedOnly,
                    page: page,
                    limit: Self.maxCatalogPageLimit,
                    ifNoneMatch: nil
                )
                guard case .updated(let res, _, _) = result else {
                    break
                }
                if res.items.isEmpty {
                    fetchedComplete = true
                    break
                }
                var insertedAny = false
                for card in res.items {
                    if collected.insert(card.id).inserted {
                        insertedAny = true
                    }
                }
                if !res.hasMore || !insertedAny {
                    fetchedComplete = true
                    break
                }
            } catch {
                break
            }
        }

        if fetchedComplete || !collected.isEmpty {
            norskItemIDsByScope[scope] = collected
        }
        return collected
    }

    public func loadGenreCountsIfNeeded(
        session: any TabSessionContext,
        forceRefresh: Bool = false
    ) async {
        guard let client = session.makeCatalogClient() else { return }
        let scope = genreCountsScope()
        if !forceRefresh && genreCountsScopeKey == scope && !genreCounts.isEmpty {
            return
        }

        let currentMediaType = mediaType
        let currentSort = selectedSort
        let currentLocalOnly = localOnly
        let currentUnwatchedOnly = unwatchedOnly
        let currentNorskOnly = norskOnly
        let chips = availableGenres.filter { !Self.isNorwegianGenreChip($0) }

        if currentNorskOnly {
            if let norskResult = try? await client.fetchCatalogConditional(
                kind: currentMediaType,
                genre: "norsk",
                sort: currentSort,
                norskOnly: true,
                localOnly: currentLocalOnly,
                unwatchedOnly: currentUnwatchedOnly,
                page: 1,
                limit: Self.maxCatalogPageLimit,
                ifNoneMatch: nil
            ), case .updated(let norskRes, _, let norskRawData) = norskResult {
                guard !Task.isCancelled, genreCountsScope() == scope else { return }
                if let explicitTotal = Self.extractExplicitTotalCount(from: norskRawData) {
                    allGenresTitleCount = CatalogGenreCount(count: explicitTotal, hasMore: false)
                } else {
                    allGenresTitleCount = CatalogGenreCount(count: norskRes.items.count, hasMore: norskRes.hasMore)
                }
            }
        } else {
            if selectedGenreSlug == nil && !items.isEmpty && !hasMore {
                allGenresTitleCount = CatalogGenreCount(count: items.count, hasMore: false)
            } else if let allResult = try? await client.fetchCatalogConditional(
                kind: currentMediaType,
                genre: nil,
                sort: currentSort,
                norskOnly: false,
                localOnly: currentLocalOnly,
                unwatchedOnly: currentUnwatchedOnly,
                page: 1,
                limit: Self.maxCatalogPageLimit,
                ifNoneMatch: nil
            ), case .updated(let allRes, _, let allRawData) = allResult {
                guard !Task.isCancelled, genreCountsScope() == scope else { return }
                if let explicitTotal = Self.extractExplicitTotalCount(from: allRawData) {
                    allGenresTitleCount = CatalogGenreCount(count: explicitTotal, hasMore: false)
                } else {
                    allGenresTitleCount = CatalogGenreCount(count: allRes.items.count, hasMore: allRes.hasMore)
                }
            }
        }

        guard !chips.isEmpty else { return }
        let maxConcurrent = 4
        var resolved: [String: CatalogGenreCount] = [:]

        await withTaskGroup(of: (String, CatalogGenreCount?).self) { group in
            var iterator = chips.makeIterator()

            func enqueueNext() {
                guard let chip = iterator.next() else { return }
                let slug = chip.slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                group.addTask {
                    guard !Task.isCancelled else { return (slug, nil) }
                    do {
                        let result = try await client.fetchCatalogConditional(
                            kind: currentMediaType,
                            genre: chip.slug,
                            sort: currentSort,
                            norskOnly: currentNorskOnly,
                            localOnly: currentLocalOnly,
                            unwatchedOnly: currentUnwatchedOnly,
                            page: 1,
                            limit: Self.maxCatalogPageLimit,
                            ifNoneMatch: nil
                        )
                        guard case .updated(let res, _, let rawData) = result else {
                            return (slug, nil)
                        }
                        if let explicitTotal = Self.extractExplicitTotalCount(from: rawData) {
                            return (slug, CatalogGenreCount(count: explicitTotal, hasMore: false))
                        }
                        return (slug, CatalogGenreCount(count: res.items.count, hasMore: res.hasMore))
                    } catch {
                        return (slug, nil)
                    }
                }
            }

            for _ in 0..<maxConcurrent {
                enqueueNext()
            }

            for await (slug, countEntry) in group {
                if let countEntry {
                    resolved[slug] = countEntry
                }
                enqueueNext()
            }
        }

        guard !Task.isCancelled, genreCountsScope() == scope else { return }
        if !resolved.isEmpty {
            genreCounts = resolved
            genreCountsScopeKey = scope
        }
    }

    internal func loadCombinedNorskGenreFirstPage(
        client: any CatalogClientProviding,
        session: any TabSessionContext,
        triggerKey: String,
        generation: UInt64?,
        forceNetwork: Bool
    ) async throws {
        let norskIDs = await resolveNorskItemIDs(client: client, forceRefresh: forceNetwork)
        guard !Task.isCancelled,
              (generation == nil || generation == reloadGeneration),
              reloadTriggerKey(for: session) == triggerKey else {
            if generation == nil || generation == reloadGeneration, isLoading {
                isLoading = false
            }
            return
        }

        var collected: [TvMediaCard] = []
        var seenIDs: Set<String> = []
        var lastFetchedPage = 1
        var serverHasMore = false

        for pageIdx in 1...Self.maxAutoPaginationPages {
            let result = try await client.fetchCatalogConditional(
                kind: mediaType,
                genre: selectedGenreSlug,
                sort: selectedSort,
                localOnly: localOnly,
                unwatchedOnly: unwatchedOnly,
                page: pageIdx,
                limit: max(pageSize, Self.maxCatalogPageLimit),
                ifNoneMatch: nil
            )
            guard !Task.isCancelled,
                  (generation == nil || generation == reloadGeneration),
                  reloadTriggerKey(for: session) == triggerKey else {
                if generation == nil || generation == reloadGeneration, isLoading {
                    isLoading = false
                }
                return
            }
            guard case .updated(let res, _, _) = result else {
                serverHasMore = false
                break
            }
            lastFetchedPage = pageIdx
            if pageIdx == 1 {
                if let genres = res.availableGenres, !genres.isEmpty, availableGenres != genres {
                    availableGenres = genres
                }
                if let serverGenre = res.genre, selectedGenreLabel != serverGenre.label {
                    selectedGenreLabel = serverGenre.label
                }
            }
            for card in res.items where Self.matchesNorwegianFilter(card, norskItemIDs: norskIDs) {
                if seenIDs.insert(card.id).inserted {
                    collected.append(card)
                }
            }
            serverHasMore = res.hasMore
            if collected.count >= Self.combinedNorskMinimumInitialItems || !serverHasMore || res.items.isEmpty {
                break
            }
        }

        if currentPage != lastFetchedPage { currentPage = lastFetchedPage }
        if items != collected { items = collected }
        if hasMore != serverHasMore { hasMore = serverHasMore }
        if cachedEtag != nil { cachedEtag = nil }
        if isUnloadedForMemoryWarning { isUnloadedForMemoryWarning = false }
        persistSnapshot(
            for: triggerKey,
            fetchedAt: Date(),
            refreshNonce: session.catalogRefreshNonce,
            preserveExistingEtag: false
        )
    }

    internal func loadCombinedNorskGenreNextPage(
        client: any CatalogClientProviding,
        session: any TabSessionContext,
        triggerKey: String,
        generation: UInt64,
        nextPage: Int
    ) async throws {
        let norskIDs = await resolveNorskItemIDs(client: client)
        guard !Task.isCancelled, generation == reloadGeneration, reloadTriggerKey(for: session) == triggerKey else {
            return
        }

        var pageIdx = nextPage
        var existingIDs = Set(items.map(\.id))
        var appendedCount = 0
        var serverHasMore = hasMore

        while pageIdx <= Self.maxAutoPaginationPages {
            let result = try await client.fetchCatalogConditional(
                kind: mediaType,
                genre: selectedGenreSlug,
                sort: selectedSort,
                localOnly: localOnly,
                unwatchedOnly: unwatchedOnly,
                page: pageIdx,
                limit: max(pageSize, Self.maxCatalogPageLimit),
                ifNoneMatch: nil
            )
            guard !Task.isCancelled, generation == reloadGeneration, reloadTriggerKey(for: session) == triggerKey else {
                return
            }
            guard case .updated(let res, _, _) = result else {
                serverHasMore = false
                break
            }
            currentPage = pageIdx
            serverHasMore = res.hasMore
            for card in res.items where Self.matchesNorwegianFilter(card, norskItemIDs: norskIDs) {
                if existingIDs.insert(card.id).inserted {
                    items.append(card)
                    appendedCount += 1
                }
            }
            if appendedCount > 0 || !serverHasMore || res.items.isEmpty {
                break
            }
            pageIdx += 1
        }
        hasMore = serverHasMore
        persistSnapshot(for: triggerKey)
    }
}
