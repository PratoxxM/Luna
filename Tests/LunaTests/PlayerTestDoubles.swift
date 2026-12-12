import AetherBridge
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UIKit
import XCTest
@testable import Luna

@MainActor
final class MockPlayerTransport: PlayerTransportControlling {
    var state: PlaybackState
    var playbackPhase: PlaybackPhase
    var currentTime: Double
    var needsForegroundVideoRestore: Bool
    var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] = []
    var activeAudioTrackIndex: Int?
    var subtitleTrackDescriptors: [SmartTrackDescriptor] = []
    var activeSubtitleTrackIndex: Int?
    var events: [String] = []
    var lastAudioDelaySeconds: Double?
    var lastSubtitleDelaySeconds: Double?
    var lastLoadedStartPosition: Double?
    var lastLoadedAudioSourceStreamIndex: Int32?
    var lastLoadedOptions: LoadOptions?
    var lastReloadedOptions: LoadOptions?
    var reloadCallCount: Int = 0
    var heldPictureFrameWaitSeconds: Double = 0
    var attachedStillView: AetherStillView?
    var isHoldingOutgoingPicture: Bool = false
    var releaseOutgoingPictureCallCount: Int = 0
    var discardSessionCachesCallCount: Int = 0
    var lastDiscardPreservePrewarmedSources: Bool?

    var onPlay: (() -> Void)?
    var onSeek: ((Double, Bool) async -> Void)?
    var onHoldOutgoingPicture: (() async -> Bool)?
    var onReleaseOutgoingPicture: (() -> Void)?
    var onLoadStream: ((URL, Double?, LoadOptions) async throws -> Void)?
    var onReloadAtCurrentPosition: ((inout LoadOptions) async throws -> Void)?
    var onStop: ((Bool, Bool) -> Void)?

    init(
        state: PlaybackState = .idle,
        playbackPhase: PlaybackPhase = .idle,
        currentTime: Double = 0,
        needsForegroundVideoRestore: Bool = false
    ) {
        self.state = state
        self.playbackPhase = playbackPhase
        self.currentTime = currentTime
        self.needsForegroundVideoRestore = needsForegroundVideoRestore
    }

    func play() {
        state = .playing
        playbackPhase = .playing
        events.append("play")
        onPlay?()
    }

    func pause() {
        state = .paused
        playbackPhase = .paused
        events.append("pause")
    }

    func togglePlayPause() {
        if state == .playing { pause() } else { play() }
    }

    func seek(to seconds: Double, exact: Bool) async {
        currentTime = seconds
        events.append("seek(\(Int(seconds)),\(exact))")
        if let onSeek { await onSeek(seconds, exact) }
    }

    func setAudioDelay(_ seconds: Double) {
        lastAudioDelaySeconds = seconds
        events.append("audioDelay(\(Int((seconds * 1000.0).rounded()))ms)")
    }

    func setAudioShaping(_ shaping: AudioShaping) {
        events.append("audioShaping(\(shaping.dialogueGainDB))")
    }

    func setSoftwareSubtitleDelay(_ seconds: Double) {
        lastSubtitleDelaySeconds = seconds
        events.append("subtitleDelay(\(Int((seconds * 1000.0).rounded()))ms)")
    }

    func selectAudioTrack(index: Int) {
        activeAudioTrackIndex = index
        events.append("selectAudio(\(index))")
    }

    func selectSubtitleTrack(index: Int) {
        activeSubtitleTrackIndex = index
        events.append("selectSubtitle(\(index))")
    }

    func clearSubtitle() {
        activeSubtitleTrackIndex = nil
        events.append("clearSubtitle")
    }

    func attachStillView(_ view: AetherStillView?) {
        attachedStillView = view
        events.append(view == nil ? "detachStillView" : "attachStillView")
    }

    @discardableResult
    func holdOutgoingPicture() async -> Bool {
        events.append("holdOutgoingPicture")
        let held = if let onHoldOutgoingPicture { await onHoldOutgoingPicture() } else { true }
        isHoldingOutgoingPicture = held
        return held
    }

    func releaseOutgoingPicture() {
        releaseOutgoingPictureCallCount += 1
        isHoldingOutgoingPicture = false
        events.append("releaseOutgoingPicture")
        onReleaseOutgoingPicture?()
    }

    func prepareForItemReplacement() {
        events.append("prepareForItemReplacement")
    }

    func loadStream(url: URL, startPosition: Double?, options: LoadOptions, audioSourceStreamIndex: Int32?) async throws {
        lastLoadedStartPosition = startPosition
        lastLoadedAudioSourceStreamIndex = audioSourceStreamIndex
        lastLoadedOptions = options
        if let startPosition { currentTime = startPosition }
        state = options.autoplay ? .playing : .paused
        playbackPhase = options.autoplay ? .playing : .paused
        events.append("loadStream(\(startPosition.map { String(format: "%.1f", $0) } ?? "nil"))")
        if let onLoadStream { try await onLoadStream(url, startPosition, options) }
    }

    func reloadAtCurrentPosition(applying change: (inout LoadOptions) -> Void) async throws {
        var updated = lastReloadedOptions ?? lastLoadedOptions ?? LoadOptions()
        change(&updated)
        if let onReloadAtCurrentPosition { try await onReloadAtCurrentPosition(&updated) }
        lastReloadedOptions = updated
        lastLoadedOptions = updated
        reloadCallCount += 1
        events.append("reloadAtCurrentPosition")
    }

    func stop(resetDisplayCriteria: Bool, finalTeardown: Bool) {
        state = .idle
        playbackPhase = .idle
        events.append("stop(\(resetDisplayCriteria),\(finalTeardown))")
        onStop?(resetDisplayCriteria, finalTeardown)
    }

    func discardSessionCaches(preservePrewarmedSources: Bool) {
        discardSessionCachesCallCount += 1
        lastDiscardPreservePrewarmedSources = preservePrewarmedSources
        events.append("discardSessionCaches(\(preservePrewarmedSources))")
    }
}

final class TestLockedBox<Value: Sendable>: Sendable {
    private let storage: Mutex<Value>

    init(_ initialValue: Value) {
        self.storage = Mutex(initialValue)
    }

    func withLock<Result, E: Error>(
        _ body: (inout sending Value) throws(E) -> sending Result
    ) throws(E) -> sending Result {
        try storage.withLock(body)
    }
}

actor TestStepGate {
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var releaseGate: CheckedContinuation<Void, Never>?
    private var started = false

    func reset() {
        startWaiter = nil
        releaseGate = nil
        started = false
    }

    func wait(label: String, log: TestLockedBox<[String]>) async {
        log.withLock { $0.append("\(label)_start") }
        started = true
        startWaiter?.resume()
        startWaiter = nil
        await withCheckedContinuation { releaseGate = $0 }
        log.withLock { $0.append("\(label)_end") }
    }

    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { startWaiter = $0 }
    }

    func finish() {
        releaseGate?.resume()
        releaseGate = nil
    }
}

final class IsolatedDefaultsScope {
    let suiteName: String
    let defaults: UserDefaults

    init(prefix: String = "luna.v1.test") throws {
        let name = "\(prefix).\(UUID().uuidString)"
        self.suiteName = name
        self.defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func cleanup() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}

@MainActor
final class SharedTestEngineScope {
    let engine: AetherEngine

    init(configured: Bool = true) throws {
        self.engine = configured ? try LunaApp.makeSharedEngine() : try AetherEngine()
    }

    func stop() {
        PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
        engine.stop(resetDisplayCriteria: true)
    }
}

@MainActor
struct PlayerVMTestHarness {
    let host: String
    let scope: IsolatedDefaultsScope
    let engineScope: SharedTestEngineScope
    let comfort: ComfortPreferences
    let prefStore: PlaybackPreferenceStore
    let transport: MockPlayerTransport
    let client: LunaCoreClient
    let vm: PlayerViewModel
    var engine: AetherEngine { engineScope.engine }

    init(
        hostPrefix: String = "luna-vm",
        scopePrefix: String,
        currentTime: Double = 0,
        configured: Bool = true,
        bindOnInit: Bool = false,
        transportState: PlaybackState = .playing,
        transportPhase: PlaybackPhase = .playing,
        streamPrewarmer: any NextEpisodeStreamPrewarming = AetherNextEpisodeStreamPrewarmer()
    ) throws {
        self.host = "\(hostPrefix)-\(UUID().uuidString.lowercased()).local"
        self.scope = try IsolatedDefaultsScope(prefix: scopePrefix)
        self.engineScope = try SharedTestEngineScope(configured: configured)
        self.comfort = ComfortPreferences(defaults: scope.defaults)
        self.prefStore = PlaybackPreferenceStore(suiteName: scope.suiteName)
        self.transport = MockPlayerTransport(state: transportState, playbackPhase: transportPhase, currentTime: currentTime)
        self.client = try MockURLProtocol.makeClient(host: host)
        self.vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            preferenceStore: prefStore, streamPrewarmer: streamPrewarmer, bindOnInit: bindOnInit
        )
        self.vm.activeClient = client
    }

    func cleanup(hosts extraHosts: [String] = []) {
        MockURLProtocol.unregister(host: host)
        extraHosts.forEach(MockURLProtocol.unregister(host:))
        ArtworkPipeline.shared.exitPlaybackMemoryMode()
        engineScope.stop()
        scope.cleanup()
    }
}

enum PlayerTestFixtures {
    static func makeMovieSession(
        sessionId: String = "sess-movie-1",
        streamToken: String = "tok-stream-secret-12345678",
        streamURL: String? = nil,
        roomName: String = "Kjellerstua",
        hardwareProfile: String = "dv-fel-714",
        itemId: String = "movie:tmdb:693134",
        tmdbId: Int = 693134,
        title: String = "Dune: Part Two",
        originalLanguage: String? = nil,
        runtimeSeconds: Double? = 9960,
        candidateId: String = "cand-1",
        headline: String = "4K HDR10+ TrueHD Atmos",
        releaseTitle: String = "Dune.Part.Two.2160p",
        source: String = "nvme",
        tier: String? = "nvme",
        resolution: String? = "2160p",
        videoRangeType: String? = "HDR10",
        videoCodec: String? = "hevc",
        dvProfile: Int? = nil,
        dvEnhancementLayer: String? = nil,
        sizeBytes: Int64? = nil,
        startPositionSeconds: Double? = nil,
        declaredDurationSeconds: Double? = nil,
        supportsByteRanges: Bool? = true,
        canClientPrewarmBytes: Bool? = nil,
        tracks: TvSessionTracks? = nil,
        preferDualLayerDolbyVision: Bool = false,
        foldsDolbyVisionFEL: Bool? = nil,
        dolbyVisionHandling: String = "automatic",
        objectAudioMode: String = "render",
        objectAudioLayout: String? = nil,
        generatesBackgroundScrubPreviews: Bool? = nil
    ) -> TvPlaybackSession {
        TvPlaybackSession(
            sessionId: sessionId,
            streamToken: streamToken,
            roomName: roomName,
            hardwareProfile: hardwareProfile,
            item: TvPlaybackItemContext(
                itemId: itemId, mediaType: "movie", ids: TvMediaIds(tmdb: tmdbId),
                title: title, runtimeSeconds: runtimeSeconds, originalLanguage: originalLanguage
            ),
            selectedCandidate: TvCandidateInfo(
                candidateId: candidateId, displayHeadline: headline, releaseTitle: releaseTitle,
                source: source, tier: tier, resolution: resolution, videoRangeType: videoRangeType,
                dvProfile: dvProfile, dvEnhancementLayer: dvEnhancementLayer, audioCodec: "TrueHD Atmos",
                sizeBytes: sizeBytes, tvScore: 1200, isActive: true, explanationChips: nil,
                releaseGroup: nil, isNorwegian: false, videoCodec: videoCodec
            ),
            stream: TvStreamEndpoint(
                url: streamURL ?? "/api/tv/v2/stream/\(sessionId)/\(streamToken)/video.mkv",
                supportsByteRanges: supportsByteRanges,
                canClientPrewarmBytes: canClientPrewarmBytes,
                startPositionSeconds: startPositionSeconds,
                declaredDurationSeconds: declaredDurationSeconds
            ),
            tracks: tracks,
            aetherConfig: TvAetherConfig(
                preferDualLayerDolbyVision: preferDualLayerDolbyVision,
                foldsDolbyVisionFEL: foldsDolbyVisionFEL,
                dolbyVisionHandling: dolbyVisionHandling,
                matchContentEnabled: true,
                objectAudioRendering: objectAudioLayout.map { TvObjectAudioConfig(mode: objectAudioMode, layout: $0) },
                audioBridgeMode: "lossless",
                generatesBackgroundScrubPreviews: generatesBackgroundScrubPreviews
            )
        )
    }

    static func makeEpisodeSession(
        sessionId: String = "sess-ep-1",
        streamToken: String = "tok-ep-secret-12345678",
        roomName: String = "Stua",
        hardwareProfile: String = "hdr10-512",
        itemId: String = "episode:tmdb:95396:s2:e3",
        tmdbId: Int = 95396,
        title: String = "Who Is Alive?",
        seriesTitle: String = "Severance",
        season: Int = 2,
        episode: Int = 3,
        runtimeSeconds: Double? = 3180,
        candidateId: String = "cand-ep-1",
        releaseTitle: String = "Severance.2160p",
        source: String = "nvme",
        tier: String? = "nvme",
        audioCodec: String = "Atmos",
        canClientPrewarmBytes: Bool? = nil,
        tracks: TvSessionTracks? = nil,
        dolbyVisionHandling: String = "automatic",
        nextEpisode: TvNextEpisodeSummary? = nil
    ) -> TvPlaybackSession {
        TvPlaybackSession(
            sessionId: sessionId,
            streamToken: streamToken,
            roomName: roomName,
            hardwareProfile: hardwareProfile,
            item: TvPlaybackItemContext(
                itemId: itemId, mediaType: "episode", ids: TvMediaIds(tmdb: tmdbId),
                title: title, seriesTitle: seriesTitle, season: season, episode: episode,
                runtimeSeconds: runtimeSeconds
            ),
            selectedCandidate: TvCandidateInfo(
                candidateId: candidateId, displayHeadline: "4K HDR10+", releaseTitle: releaseTitle,
                source: source, tier: tier, resolution: "2160p", videoRangeType: "HDR10Plus",
                dvProfile: nil, dvEnhancementLayer: nil, audioCodec: audioCodec, sizeBytes: nil,
                tvScore: 1100, isActive: true, explanationChips: nil, releaseGroup: nil, isNorwegian: false
            ),
            stream: TvStreamEndpoint(
                url: "/api/tv/v2/stream/\(sessionId)/\(streamToken)/video.mkv",
                canClientPrewarmBytes: canClientPrewarmBytes
            ),
            tracks: tracks,
            aetherConfig: TvAetherConfig(
                preferDualLayerDolbyVision: false, dolbyVisionHandling: dolbyVisionHandling,
                matchContentEnabled: true, audioBridgeMode: "lossless"
            ),
            nextEpisode: nextEpisode
        )
    }

    static func sessionJSONObject(_ session: TvPlaybackSession) throws -> Any {
        let data = try JSONEncoder().encode(session)
        return try JSONSerialization.jsonObject(with: data)
    }

    static func sessionPayload(
        _ session: TvPlaybackSession,
        status: String? = nil,
        resolveId: String? = nil,
        extra: [String: Any] = [:]
    ) throws -> Data {
        var obj: [String: Any] = ["ok": true, "playbackSession": try sessionJSONObject(session)]
        if let status { obj["status"] = status }
        if let resolveId { obj["resolveId"] = resolveId }
        for (k, v) in extra { obj[k] = v }
        return try JSONSerialization.data(withJSONObject: obj)
    }

    static func makeImageData(utType: String = "public.png", width: Int = 16, height: Int = 16) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = utType == "public.jpeg"
            ? CGImageAlphaInfo.noneSkipLast.rawValue
            : CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: bitmapInfo
            )
        )
        ctx.setFillColor(CGColor(red: 0.80, green: 0.60, blue: 0.32, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try XCTUnwrap(ctx.makeImage())
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, utType as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }
}

private struct MockProtocolDeliveryContext: @unchecked Sendable {
    let urlProtocol: MockURLProtocol
    let client: (any URLProtocolClient)?
    let request: URLRequest
}

final class MockURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    typealias AsyncHandler = @Sendable (URLRequest) async throws -> (HTTPURLResponse, Data)

    private static let handlers = Mutex<[String: AsyncHandler]>([:])
    private static let recordedRequests = Mutex<[String: [URLRequest]]>([:])
    private static let activeTasks = Mutex<[ObjectIdentifier: Task<Void, Never>]>([:])

    static func register(host: String, handler: @escaping Handler) {
        registerAsync(host: host) { req in try handler(req) }
    }

    static func registerAsync(host: String, handler: @escaping AsyncHandler) {
        let key = host.lowercased()
        handlers.withLock { $0[key] = handler }
        recordedRequests.withLock { $0[key] = [] }
    }

    static func unregister(host: String) {
        let key = host.lowercased()
        _ = handlers.withLock { $0.removeValue(forKey: key) }
        _ = recordedRequests.withLock { $0.removeValue(forKey: key) }
    }

    static func requests(forHost host: String) -> [URLRequest] {
        recordedRequests.withLock { $0[host.lowercased()] ?? [] }
    }

    static func bodyData(for request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            out.append(buf, count: n)
        }
        return out
    }

    static func bodyString(for request: URLRequest) -> String {
        String(data: bodyData(for: request), encoding: .utf8) ?? ""
    }

    static func makeClient(
        host: String,
        scheme: String = "http",
        port: Int = 8090,
        deviceToken: String? = "test-device-token"
    ) throws -> LunaCoreClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let baseURL = try XCTUnwrap(URL(string: "\(scheme)://\(host):\(port)"))
        return LunaCoreClient(
            baseURL: baseURL,
            deviceID: "luna-test-device",
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: true,
            appVersion: SideloadSafeStorage.currentAppVersionString(),
            osVersion: "tvOS 26.0",
            session: session,
            imageSession: session
        )
    }

    static func okResponse(_ url: URL, _ data: Data = Data(#"{"ok":true}"#.utf8), status: Int = 200) throws -> (HTTPURLResponse, Data) {
        (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)), data)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        return handlers.withLock { $0[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host?.lowercased(),
              let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.recordedRequests.withLock { $0[host, default: []].append(request) }
        let taskKey = ObjectIdentifier(self)
        let context = MockProtocolDeliveryContext(urlProtocol: self, client: client, request: request)
        Self.activeTasks.withLock { map in
            map[taskKey] = Task.detached(priority: .userInitiated) {
                defer { _ = Self.activeTasks.withLock { $0.removeValue(forKey: taskKey) } }
                do {
                    let (response, data) = try await handler(context.request)
                    guard !Task.isCancelled else { return }
                    context.client?.urlProtocol(context.urlProtocol, didReceive: response, cacheStoragePolicy: .notAllowed)
                    context.client?.urlProtocol(context.urlProtocol, didLoad: data)
                    context.client?.urlProtocolDidFinishLoading(context.urlProtocol)
                } catch {
                    guard !Task.isCancelled else { return }
                    context.client?.urlProtocol(context.urlProtocol, didFailWithError: error)
                }
            }
        }
    }

    override func stopLoading() {
        let task = Self.activeTasks.withLock { $0.removeValue(forKey: ObjectIdentifier(self)) }
        task?.cancel()
    }
}

final class TrackTestSpyPrewarmer: DetailStreamPrewarming, @unchecked Sendable {
    let state = TestLockedBox<(registered: [String], unregistered: [String])>(([], []))
    func registerStreamSecret(_ secret: String) { state.withLock { $0.registered.append(secret) } }
    func unregisterStreamSecret(_ secret: String) { state.withLock { $0.unregistered.append(secret) } }
    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {}
}

final class SpyNextEpisodePrewarmer: NextEpisodeStreamPrewarming, @unchecked Sendable {
    struct Call: Equatable, Sendable { let url: URL; let token: String?; let byteBudget: Int }
    let calls = TestLockedBox<[Call]>([])
    let prewarmedURLs = TestLockedBox<Set<URL>>([])

    func isPrewarmed(url: URL) -> Bool {
        prewarmedURLs.withLock { $0.contains(url) }
    }

    func prewarm(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        calls.withLock { $0.append(Call(url: url, token: httpHeaders["Authorization"], byteBudget: byteBudget)) }
        _ = prewarmedURLs.withLock { $0.insert(url) }
    }
}

@MainActor
final class AsyncCancellingReloadTransport: PlayerTransportControlling {
    var state: PlaybackState = .playing
    var playbackPhase: PlaybackPhase = .playing
    var currentTime: Double = 42
    var needsForegroundVideoRestore: Bool = false
    var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] = [
        PlaybackAudioTrackDescriptor(id: 0, name: "Japanese TrueHD", codec: "truehd", language: "jpn", channels: 8),
    ]
    var activeAudioTrackIndex: Int? = 0
    var subtitleTrackDescriptors: [SmartTrackDescriptor] = [
        SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob", isExternal: true),
    ]
    var activeSubtitleTrackIndex: Int? = 10
    var reloadCallCount: Int = 0
    var activeReloadCount: Int = 0
    var maxConcurrentReloads: Int = 0
    var lastReloadedOptions: LoadOptions?
    private var call1StartedContinuation: CheckedContinuation<Void, Never>?
    private var call1Started = false
    private var call1Continuation: CheckedContinuation<Void, Error>?
    private var call1Cancelled = false

    func play() {}
    func pause() {}
    func togglePlayPause() {}
    func seek(to seconds: Double, exact: Bool) async {}
    func setAudioDelay(_ seconds: Double) {}
    func stop(resetDisplayCriteria: Bool, finalTeardown: Bool) {}

    func waitUntilFirstReloadStarts() async {
        if call1Started { return }
        await withCheckedContinuation { call1StartedContinuation = $0 }
    }

    private func completeCancelledFirstReloadAfterYield() {
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            self.call1Cancelled = true
            let cont = self.call1Continuation
            self.call1Continuation = nil
            cont?.resume(throwing: CancellationError())
        }
    }

    func reloadAtCurrentPosition(applying change: (inout LoadOptions) -> Void) async throws {
        var options = lastReloadedOptions ?? LoadOptions()
        change(&options)
        reloadCallCount += 1
        let callIndex = reloadCallCount
        activeReloadCount += 1
        maxConcurrentReloads = max(maxConcurrentReloads, activeReloadCount)
        defer { activeReloadCount -= 1 }
        if callIndex == 1 {
            call1Started = true
            call1StartedContinuation?.resume()
            call1StartedContinuation = nil
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    if call1Cancelled { cont.resume(throwing: CancellationError()) } else { call1Continuation = cont }
                }
            } onCancel: { [weak self] in
                Task { @MainActor in self?.completeCancelledFirstReloadAfterYield() }
            }
        }
        lastReloadedOptions = options
    }
}

enum TestViewTree {
    @MainActor
    static func collectViewControllers(includingRoot: Bool = false, of controller: UIViewController) -> [UIViewController] {
        var result: [UIViewController] = includingRoot ? [controller] : []
        for child in controller.children {
            if !includingRoot { result.append(child) }
            result.append(contentsOf: collectViewControllers(includingRoot: includingRoot, of: child))
        }
        if let presented = controller.presentedViewController {
            if !includingRoot { result.append(presented) }
            result.append(contentsOf: collectViewControllers(includingRoot: includingRoot, of: presented))
        }
        return result
    }
}
