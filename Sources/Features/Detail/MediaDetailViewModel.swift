import Foundation
import Observation
import Synchronization

@MainActor
protocol MediaDetailSessionContext: AnyObject {
    var roomName: String { get }
    var hardwareProfile: String { get }
    var homeRefreshNonce: Int { get }
    var detailRefreshNonce: Int { get }
    var lastContentInvalidation: TvContentInvalidationEvent? { get }
    var activePlaybackTarget: PlaybackLaunchRequest? { get set }
    var keepDisplayModeInMenuAfterPlayback: Bool { get }
    var lastPlaybackStopReceipt: PlaybackStopReceipt? { get }
    var detailStreamPrewarmer: any DetailStreamPrewarming { get }
    func makeClient() -> LunaCoreClient?
    func notifyContentMutated()
    func unpairDevice()
    func probeAndFailoverServerURLIfNeeded() async -> Bool
    func awaitPlaybackStopReceipt(
        for itemId: String,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt?
    func awaitPlaybackStopReceipt(
        for itemId: String,
        tmdbId: Int?,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt?
    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool)
}

extension MediaDetailSessionContext {
    var detailRefreshNonce: Int { homeRefreshNonce }
    var lastContentInvalidation: TvContentInvalidationEvent? { nil }
    var lastPlaybackStopReceipt: PlaybackStopReceipt? { nil }
    var detailStreamPrewarmer: any DetailStreamPrewarming { NoopDetailStreamPrewarmer() }
    func probeAndFailoverServerURLIfNeeded() async -> Bool { false }
    func awaitPlaybackStopReceipt(
        for itemId: String,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        nil
    }
    func awaitPlaybackStopReceipt(
        for itemId: String,
        tmdbId: Int?,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await awaitPlaybackStopReceipt(
            for: itemId,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }
    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {}
}

@MainActor
@Observable
final class MediaDetailViewModel {
    let mediaType: String
    let itemId: String
    let initialTitle: String

    private(set) var client: LunaCoreClient?
    var detail: TvItemDetail?
    var selectedSeasonNumber: Int = 1
    var episodes: [TvEpisodeCard] = []
    var isLoading: Bool = true
    var isLoadingEpisodes: Bool = false
    var errorMessage: String?
    var mutationErrorBanner: String?
    var statusInfoBanner: String?
    var pendingSeriesWatchedItem: TvItemDetail?
    var pendingDeleteTarget: TvDeleteRequestTarget?
    var sourcePickerContext: SourcePickerContext?
    var showMoreSheet: Bool = false
    var showFullOverviewSheet: Bool = false
    var showSeasonPickerSheet: Bool = false
    var availableSourceCount: Int? = nil

    let preResolve: DetailPreResolveController

    @ObservationIgnored weak var sessionContext: (any MediaDetailSessionContext)?
    @ObservationIgnored var lastSeenRefreshNonce: Int = -1
    @ObservationIgnored var postPlaybackReloadFallbackTask: Task<Void, Never>?
    @ObservationIgnored var postPlaybackReloadGeneration: UInt64 = 0
    @ObservationIgnored var episodePreResolveTask: Task<Void, Never>?
    @ObservationIgnored var sourceCountTask: Task<Void, Never>?
    @ObservationIgnored var detailLoadTask: Task<Void, Never>?
    @ObservationIgnored var seasonLoadTask: Task<Void, Never>?
    @ObservationIgnored var detailLoadGeneration: UInt64 = 0
    @ObservationIgnored var seasonLoadGeneration: UInt64 = 0
    @ObservationIgnored var seasonSelectToken: UInt64 = 0
    @ObservationIgnored var loadedScopeKey: String?
    @ObservationIgnored var stopReceiptTimeout: Duration = .seconds(3)
    @ObservationIgnored var lastPlaybackLaunchAt: Date?
    @ObservationIgnored var preLaunchStopReceipt: PlaybackStopReceipt?

    nonisolated static let episodeFocusPreResolveDebounceNs: UInt64 = 340_000_000

    init(
        mediaType: String,
        itemId: String,
        initialTitle: String,
        preResolve: DetailPreResolveController = DetailPreResolveController()
    ) {
        self.mediaType = mediaType
        self.itemId = itemId
        self.initialTitle = initialTitle
        self.preResolve = preResolve
    }

    var isShowingModal: Bool {
        sourcePickerContext != nil
            || pendingSeriesWatchedItem != nil
            || pendingDeleteTarget != nil
            || showMoreSheet
            || showFullOverviewSheet
            || showSeasonPickerSheet
    }

    var hasSelectedSeasonWatchedEpisodes: Bool {
        !episodes.isEmpty && episodes.allSatisfy(\.watched)
    }

    var hasLocalEpisodes: Bool {
        episodes.contains { $0.availability?.isPhysicalLocal == true }
    }

    var canStageOnNvme: Bool {
        guard let detail,
              (detail.ids.tmdb ?? 0) > 0 || (detail.ids.tvdb ?? 0) > 0 || !(detail.ids.imdb ?? "").isEmpty else {
            return false
        }
        if detail.mediaType == "movie" {
            return detail.availability?.isPhysicalLocal != true
        }
        guard let next = detail.nextUp else { return false }
        if let match = episodes.first(where: { $0.seasonNumber == next.season && $0.episodeNumber == next.episode }) {
            return match.availability?.isPhysicalLocal != true
        }
        return true
    }

    var currentScopeKey: String {
        let room = sessionContext?.roomName ?? ""
        let profile = sessionContext?.hardwareProfile ?? ""
        return "\(mediaType)#\(itemId)#\(room)#\(profile)"
    }

    // MARK: - Lifecycle & Orchestration

    func bind(sessionContext: any MediaDetailSessionContext) {
        self.sessionContext = sessionContext
        setClient(sessionContext.makeClient())
        self.preResolve.configure(prewarmer: sessionContext.detailStreamPrewarmer)
    }

    func setClient(_ next: LunaCoreClient?) {
        guard client != next else { return }
        self.client = next
    }

    func handleTaskAppearance(
        scopeKey: String,
        sessionContext: any MediaDetailSessionContext
    ) async {
        bind(sessionContext: sessionContext)
        let action = DetailReloadPolicy.actionForTaskAppearance(
            hasLoadedDetail: detail != nil,
            loadedScopeKey: loadedScopeKey,
            currentScopeKey: scopeKey,
            lastSeenRefreshNonce: lastSeenRefreshNonce,
            currentRefreshNonce: sessionContext.detailRefreshNonce
        )
        switch action {
        case .skip:
            return
        case .loadInitial:
            postPlaybackReloadGeneration &+= 1
            postPlaybackReloadFallbackTask?.cancel()
            postPlaybackReloadFallbackTask = nil
            lastSeenRefreshNonce = sessionContext.detailRefreshNonce
            await runSerializedDetailLoad(preserveSeason: false, expectedScope: scopeKey)
        case .reloadPreservingSeason:
            postPlaybackReloadGeneration &+= 1
            postPlaybackReloadFallbackTask?.cancel()
            postPlaybackReloadFallbackTask = nil
            lastSeenRefreshNonce = sessionContext.detailRefreshNonce
            await runSerializedDetailLoad(preserveSeason: true, expectedScope: scopeKey)
        }
    }

    func handleHomeRefreshNonceChange(_ newNonce: Int) {
        handleDetailRefreshNonceChange(newNonce)
    }

    func handleDetailRefreshNonceChange(_ newNonce: Int) {
        guard newNonce != lastSeenRefreshNonce else { return }
        lastSeenRefreshNonce = newNonce
        if let invalidation = sessionContext?.lastContentInvalidation,
           !invalidation.matches(mediaType: mediaType, itemId: itemId, tmdbId: detail?.ids.tmdb) {
            return
        }
        guard postPlaybackReloadFallbackTask == nil else { return }
        launchSerializedDetailLoad(preserveSeason: true)
    }

    func handlePlaybackTargetChange(
        oldTarget: PlaybackLaunchRequest?,
        newTarget: PlaybackLaunchRequest?
    ) {
        if newTarget != nil {
            lastPlaybackLaunchAt = Date()
            preLaunchStopReceipt = sessionContext?.lastPlaybackStopReceipt
            postPlaybackReloadGeneration &+= 1
            postPlaybackReloadFallbackTask?.cancel()
            postPlaybackReloadFallbackTask = nil
            episodePreResolveTask?.cancel()
            episodePreResolveTask = nil
            sourceCountTask?.cancel()
            sourceCountTask = nil
            detailLoadTask?.cancel()
            detailLoadTask = nil
            seasonLoadTask?.cancel()
            seasonLoadTask = nil
            seasonSelectToken &+= 1
        } else if let oldTarget {
            // Await the player's `PlaybackStopReceipt` directly (`0 ms` when already emitted)
            // matching both exact `itemId` and marathon episodes sharing the series `tmdbId`,
            // apply optimistic progress/completion immediately, then invalidate cache and refresh.
            postPlaybackReloadGeneration &+= 1
            let expectedGeneration = postPlaybackReloadGeneration
            postPlaybackReloadFallbackTask?.cancel()
            let minRecordedAt = lastPlaybackLaunchAt?.addingTimeInterval(-0.05)
            let staleReceipt = preLaunchStopReceipt
            let targetTmdbId = detail?.ids.tmdb ?? PlaybackStopReceipt.extractTmdbId(from: itemId)
            let timeout = stopReceiptTimeout
            postPlaybackReloadFallbackTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.postPlaybackReloadGeneration == expectedGeneration {
                        self.postPlaybackReloadFallbackTask = nil
                    }
                }
                if let sessionContext = self.sessionContext,
                   let receipt = await sessionContext.awaitPlaybackStopReceipt(
                       for: oldTarget.itemId,
                       tmdbId: targetTmdbId,
                       timeout: timeout,
                       recordedAfter: minRecordedAt,
                       excluding: staleReceipt
                   ) {
                    guard !Task.isCancelled,
                          self.sessionContext?.activePlaybackTarget == nil else {
                        return
                    }
                    guard receipt.didStartPlayback else {
                        return
                    }
                    self.applyOptimisticStopReceipt(receipt)
                }
                guard !Task.isCancelled,
                      self.sessionContext?.activePlaybackTarget == nil else {
                    return
                }
                if let sessionContext = self.sessionContext {
                    self.lastSeenRefreshNonce = sessionContext.detailRefreshNonce
                }
                ItemDetailMemoryCache.invalidate(itemId: self.itemId, tmdbId: self.detail?.ids.tmdb)
                await self.runSerializedDetailLoad(preserveSeason: true, bypassCache: true)
                if let sessionContext = self.sessionContext {
                    self.lastSeenRefreshNonce = sessionContext.detailRefreshNonce
                }
            }
        }
    }

    func applyOptimisticStopReceipt(_ receipt: PlaybackStopReceipt) {
        let pct: Double = receipt.durationSeconds > 0
            ? min(100, max(0, (receipt.positionSeconds / receipt.durationSeconds) * 100.0))
            : 0
        let updatedProgress: TvWatchProgress? = receipt.completed
            ? nil
            : (receipt.positionSeconds > 0
                ? TvWatchProgress(
                    positionSeconds: receipt.positionSeconds,
                    durationSeconds: receipt.durationSeconds,
                    percent: pct,
                    season: receipt.seasonNumber,
                    episode: receipt.episodeNumber,
                    watched: false
                )
                : nil)

        if mediaType == "series" {
            if let epIndex = episodes.firstIndex(where: { ep in
                ep.itemId == receipt.itemId
                    || (receipt.seasonNumber != nil && receipt.episodeNumber != nil
                        && ep.seasonNumber == receipt.seasonNumber
                        && ep.episodeNumber == receipt.episodeNumber)
            }) {
                episodes[epIndex].watched = receipt.completed
                episodes[epIndex].progress = updatedProgress
            }
            if let current = detail {
                var resolvedNextUp = current.nextUp
                if receipt.completed,
                   let s = receipt.seasonNumber,
                   let e = receipt.episodeNumber,
                   current.nextUp.map({ $0.season < s || ($0.season == s && $0.episode <= e) }) ?? true,
                   let nextEp = episodes.first(where: {
                       !$0.watched
                           && $0.isUpcoming != true
                           && ($0.seasonNumber > s || ($0.seasonNumber == s && $0.episodeNumber > e))
                   }) {
                    resolvedNextUp = TvNextUpPointer(season: nextEp.seasonNumber, episode: nextEp.episodeNumber)
                }
                detail = TvItemDetail(
                    itemId: current.itemId,
                    mediaType: current.mediaType,
                    ids: current.ids,
                    title: current.title,
                    originalTitle: current.originalTitle,
                    tagline: current.tagline,
                    overview: current.overview,
                    overviewNo: current.overviewNo,
                    overviewEn: current.overviewEn,
                    year: current.year,
                    status: current.status,
                    runtimeSeconds: current.runtimeSeconds,
                    genres: current.genres,
                    voteAverage: current.voteAverage,
                    rating: current.rating,
                    imdbRating: current.imdbRating,
                    imdbVotes: current.imdbVotes,
                    cast: current.cast,
                    castMembers: current.castMembers,
                    directors: current.directors,
                    creators: current.creators,
                    posterUrl: current.posterUrl,
                    backdropUrl: current.backdropUrl,
                    cardBackdropUrl: current.cardBackdropUrl,
                    logoUrl: current.logoUrl,
                    dominantColor: current.dominantColor,
                    blurHash: current.blurHash,
                    badges: current.badges,
                    nextAirDateBadge: current.nextAirDateBadge,
                    inWatchlist: current.inWatchlist,
                    watched: current.watched,
                    monitored: current.monitored,
                    monitorMode: current.monitorMode,
                    availability: current.availability,
                    progress: updatedProgress,
                    selectedSeason: current.selectedSeason,
                    nextUp: resolvedNextUp,
                    nextEpisode: current.nextEpisode,
                    seasons: current.seasons,
                    episodes: current.episodes
                )
            }
        } else if let current = detail {
            detail = TvItemDetail(
                itemId: current.itemId,
                mediaType: current.mediaType,
                ids: current.ids,
                title: current.title,
                originalTitle: current.originalTitle,
                tagline: current.tagline,
                overview: current.overview,
                overviewNo: current.overviewNo,
                overviewEn: current.overviewEn,
                year: current.year,
                status: current.status,
                runtimeSeconds: current.runtimeSeconds,
                genres: current.genres,
                voteAverage: current.voteAverage,
                rating: current.rating,
                imdbRating: current.imdbRating,
                imdbVotes: current.imdbVotes,
                cast: current.cast,
                castMembers: current.castMembers,
                directors: current.directors,
                creators: current.creators,
                posterUrl: current.posterUrl,
                backdropUrl: current.backdropUrl,
                cardBackdropUrl: current.cardBackdropUrl,
                logoUrl: current.logoUrl,
                dominantColor: current.dominantColor,
                blurHash: current.blurHash,
                badges: current.badges,
                nextAirDateBadge: current.nextAirDateBadge,
                inWatchlist: current.inWatchlist,
                watched: receipt.completed,
                monitored: current.monitored,
                monitorMode: current.monitorMode,
                availability: current.availability,
                progress: updatedProgress,
                selectedSeason: current.selectedSeason,
                nextUp: current.nextUp,
                nextEpisode: current.nextEpisode,
                seasons: current.seasons,
                episodes: current.episodes
            )
        }
    }

    func handleDisappear(sessionContext: (any MediaDetailSessionContext)? = nil) {
        if let sessionContext {
            self.sessionContext = sessionContext
        }
        postPlaybackReloadGeneration &+= 1
        postPlaybackReloadFallbackTask?.cancel()
        postPlaybackReloadFallbackTask = nil
        episodePreResolveTask?.cancel()
        episodePreResolveTask = nil
        sourceCountTask?.cancel()
        sourceCountTask = nil
        detailLoadTask?.cancel()
        detailLoadTask = nil
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        seasonSelectToken &+= 1
        seasonLoadGeneration &+= 1
        isLoadingEpisodes = false

        let isLaunchingPlayback = self.sessionContext?.activePlaybackTarget != nil
        let currentClient = refreshedClient()
        let showingModal = isShowingModal && currentClient != nil
        preResolve.handleDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: showingModal,
            client: currentClient
        )
        self.sessionContext?.handleDetailDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: showingModal
        )
    }

    func reloadFromError() async {
        await runSerializedDetailLoad(preserveSeason: false)
    }

    func scheduleSelectSeason(_ seasonNumber: Int) {
        seasonLoadTask?.cancel()
        seasonSelectToken &+= 1
        let token = seasonSelectToken
        seasonLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.selectSeason(seasonNumber)
            if self.seasonSelectToken == token {
                self.seasonLoadTask = nil
            }
        }
    }

    func selectSeason(_ seasonNumber: Int) async {
        episodePreResolveTask?.cancel()
        episodePreResolveTask = nil
        let previousSeason = selectedSeasonNumber
        selectedSeasonNumber = seasonNumber
        guard let detail else { return }
        let loadedOk = await loadSeasonEpisodes(detail: detail, seasonNumber: seasonNumber, previousSeason: previousSeason)
        if loadedOk, sessionContext?.activePlaybackTarget == nil {
            schedulePreResolve(for: detail, immediate: false)
        }
    }

    func handleEpisodeFocusChanged(_ ep: TvEpisodeCard) {
        episodePreResolveTask?.cancel()
        episodePreResolveTask = nil
        guard ep.isUpcoming != true else { return }
        episodePreResolveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.episodeFocusPreResolveDebounceNs)
            guard !Task.isCancelled,
                  let self,
                  self.sessionContext?.activePlaybackTarget == nil,
                  !self.isShowingModal,
                  let detail = self.detail else {
                return
            }
            let cleanTitle = EpisodeTitleFormatter.nonGenericEpisodeTitle(
                ep.title,
                seriesTitle: detail.title,
                season: ep.seasonNumber,
                episode: ep.episodeNumber,
                episodeCode: ep.seasonEpisodeCode
            ) ?? ""
            let startPos = Self.effectiveStartPosition(for: ep)
            self.preResolve.schedule(
                targetItemId: ep.itemId,
                title: cleanTitle,
                seriesTitle: detail.title,
                startPos: startPos,
                immediate: true,
                client: self.refreshedClient()
            )
            self.episodePreResolveTask = nil
        }
    }

    nonisolated static func resolveRestoredEpisodeFocusID(
        lastFocusedEpisodeID: String?,
        episodes: [TvEpisodeCard],
        nextUp: TvNextUpPointer?
    ) -> String? {
        let resolvedNextID: String? = {
            if let next = nextUp,
               let match = episodes.first(where: { $0.seasonNumber == next.season && $0.episodeNumber == next.episode }) {
                return match.id
            }
            return episodes.first(where: { !$0.watched && $0.isUpcoming != true })?.id
        }()

        if let lastID = lastFocusedEpisodeID,
           let current = episodes.first(where: { $0.id == lastID }) {
            if current.watched, let nextID = resolvedNextID {
                return nextID
            }
            return current.id
        }
        return resolvedNextID
    }
}
