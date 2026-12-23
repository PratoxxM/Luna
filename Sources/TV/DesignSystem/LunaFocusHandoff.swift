import Observation
import SwiftUI
#if os(tvOS)
import UIKit
#endif

/// Lightweight focus-driven artwork URL box read exclusively inside `LunaFocusAmbientGlowView`
/// so moving D-pad focus across cards never invalidates `HomeView` or `LibraryHubView`.
@MainActor
@Observable
final class FocusedArtworkGlowBox {
    var artworkURL: URL?

    init(artworkURL: URL? = nil) {
        self.artworkURL = artworkURL
    }
}

/// Lightweight per-card memoization box for `resolveArtworkURL` so focus transitions or parent
/// re-renders with identical `(path, baseURL, target)` never re-run `URLComponents` parsing.
@MainActor
internal final class ArtworkURLMemoBox {
    private var hasCachedResult: Bool = false
    private var lastPath: String?
    private var lastBaseURL: URL?
    private var lastTarget: LunaCoreClient.ArtworkTargetWidth?
    private var lastResolvedURL: URL?

    nonisolated init() {}

    func resolve(
        path: String?,
        client: LunaCoreClient?,
        target: LunaCoreClient.ArtworkTargetWidth
    ) -> URL? {
        guard let client else {
            return resolve(path: path, baseURL: nil, target: target) { nil }
        }
        return resolve(path: path, baseURL: client.baseURL, target: target) {
            client.resolveArtworkURL(path, target: target)
        }
    }

    func resolve(
        path: String?,
        baseURL: URL?,
        target: LunaCoreClient.ArtworkTargetWidth,
        resolver: () -> URL?
    ) -> URL? {
        if hasCachedResult,
           lastPath == path,
           lastBaseURL == baseURL,
           lastTarget == target {
            return lastResolvedURL
        }
        let resolved = resolver()
        hasCachedResult = true
        lastPath = path
        lastBaseURL = baseURL
        lastTarget = target
        lastResolvedURL = resolved
        return resolved
    }
}

/// Whether any card in a row or grid holds focus. Only `hasFocus` is observed, so moving between
/// cards in the same container does not re-evaluate it.
@MainActor
@Observable
final class LunaRowFocusTracker {
    private(set) var hasFocus: Bool = false
    @ObservationIgnored private var focusedKey: String?
    @ObservationIgnored private var releaseTask: Task<Void, Never>?

    init() {}

    /// A rightward move reports the old card's loss before the new card's gain, so release is
    /// deferred one turn; a leftward move reports them in the opposite order and keeps the new key.
    func update(key: String, isFocused: Bool) {
        if isFocused {
            focusedKey = key
            releaseTask?.cancel()
            if !hasFocus { hasFocus = true }
        } else if focusedKey == key {
            focusedKey = nil
            releaseTask?.cancel()
            releaseTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard let self, !Task.isCancelled, self.focusedKey == nil else { return }
                if self.hasFocus { self.hasFocus = false }
            }
        }
    }

    func clear() {
        focusedKey = nil
        releaseTask?.cancel()
        if hasFocus { hasFocus = false }
    }
}

/// Lightweight non-observable tracker of currently mounted `LazyVGrid` / `LazyHStack` card IDs.
/// Updating `mountedIDs` in `.onAppear` / `.onDisappear` triggers zero SwiftUI view invalidations,
/// while guaranteeing downward entry focus from `LunaTopBarView` or filter bars lands on the first
/// currently mounted card even when `index == 0` has scrolled offscreen and unmounted.
@MainActor
final class MountedEntryCardTracker {
    private(set) var mountedIDs: Set<String> = []

    init() {}

    var hasAnyMounted: Bool {
        !mountedIDs.isEmpty
    }

    func markAppeared(_ id: String) {
        mountedIDs.insert(id)
    }

    func markDisappeared(_ id: String) {
        mountedIDs.remove(id)
    }

    func resolveEntryID(orderedIDs: [String]) -> String? {
        if let firstMounted = orderedIDs.first(where: { mountedIDs.contains($0) }) {
            return firstMounted
        }
        return orderedIDs.first
    }
}

extension View {
    @MainActor
    func lunaTrackMountedCard(id: String, in tracker: MountedEntryCardTracker) -> some View {
        self
            .onAppear { tracker.markAppeared(id) }
            .onDisappear { tracker.markDisappeared(id) }
    }

    @MainActor
    func lunaRequestDirectFocus(
        nonce: Int,
        isFocused: FocusState<Bool>.Binding
    ) -> some View {
        modifier(
            LunaDirectFocusRequestModifier(
                nonce: nonce,
                isFocused: isFocused
            )
        )
    }

    @MainActor
    func lunaEntryFocusTarget<Value: Hashable>(
        nonce: Int,
        isActive: Bool = true,
        triggerOnInitialNonZeroNonce: Bool = false,
        focus: FocusState<Value?>.Binding,
        target: @escaping @MainActor () -> Value?,
        onTrigger: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(
            LunaEntryFocusTargetModifier(
                nonce: nonce,
                isActive: isActive,
                triggerOnInitialNonZeroNonce: triggerOnInitialNonZeroNonce,
                focus: focus,
                target: target,
                onTrigger: onTrigger
            )
        )
    }
}

@MainActor
private struct LunaDirectFocusRequestModifier: ViewModifier {
    let nonce: Int
    let isFocused: FocusState<Bool>.Binding

    @State private var acknowledgedNonce: Int = 0
    @State private var retryTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear {
                triggerIfNeeded(currentNonce: nonce)
            }
            .onChange(of: nonce) { _, newNonce in
                triggerIfNeeded(currentNonce: newNonce)
            }
            .onDisappear {
                retryTask?.cancel()
                retryTask = nil
            }
    }

    private func triggerIfNeeded(currentNonce: Int) {
        guard currentNonce > 0 else {
            retryTask?.cancel()
            retryTask = nil
            acknowledgedNonce = 0
            return
        }
        guard currentNonce != acknowledgedNonce else { return }
        acknowledgedNonce = currentNonce
        retryTask?.cancel()
        isFocused.wrappedValue = true
        let focusBinding = isFocused
        retryTask = Task { @MainActor in
            for delayNs: UInt64 in [16_000_000, 48_000_000, 140_000_000, 260_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if !focusBinding.wrappedValue {
                    focusBinding.wrappedValue = true
                } else {
                    return
                }
            }
            return
        }
    }
}

@MainActor
private struct LunaEntryFocusTargetModifier<Value: Hashable>: ViewModifier {
    let nonce: Int
    let isActive: Bool
    let triggerOnInitialNonZeroNonce: Bool
    let focus: FocusState<Value?>.Binding
    let target: @MainActor () -> Value?
    let onTrigger: (@MainActor () -> Void)?

    @State private var lastTriggeredNonce: Int = 0
    @State private var retryTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear {
                if triggerOnInitialNonZeroNonce,
                   nonce > 0,
                   isActive,
                   nonce != lastTriggeredNonce {
                    triggerFocusHandoff(for: nonce)
                }
            }
            .onChange(of: nonce) { _, newNonce in
                guard newNonce > 0 else {
                    retryTask?.cancel()
                    retryTask = nil
                    lastTriggeredNonce = 0
                    return
                }
                guard isActive, newNonce != lastTriggeredNonce else { return }
                triggerFocusHandoff(for: newNonce)
            }
            .onChange(of: isActive) { _, newIsActive in
                if !newIsActive {
                    retryTask?.cancel()
                    retryTask = nil
                }
            }
            .onDisappear {
                retryTask?.cancel()
                retryTask = nil
            }
    }

    private func triggerFocusHandoff(for currentNonce: Int) {
        retryTask?.cancel()
        retryTask = nil
        lastTriggeredNonce = currentNonce
        onTrigger?()
        guard let resolvedTarget = target() else { return }
        focus.wrappedValue = resolvedTarget
        let focusBinding = focus
        retryTask = Task { @MainActor in
            for delayNs: UInt64 in [16_000_000, 48_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if focusBinding.wrappedValue == nil {
                    focusBinding.wrappedValue = resolvedTarget
                } else {
                    return
                }
            }
            return
        }
    }
}

#if os(tvOS)
/// Invisible full-width focus-guide bridge (`canBecomeFocused == true`) that intercepts
/// directional focus crossings across empty `Spacer()` gaps or bar edges and bounces focus
/// deterministically to a caller-chosen target (e.g. active tab, last filter pill, or active season).
@MainActor
struct LunaDirectionalFocusBridge: UIViewRepresentable {
    let isEnabled: Bool
    var cooldownSeconds: TimeInterval = 0.12
    let onAcquireFocus: @MainActor () -> Void

    func makeUIView(context: Context) -> LunaDirectionalFocusBridgeUIView {
        let view = LunaDirectionalFocusBridgeUIView()
        view.isBridgeEnabled = isEnabled
        view.cooldownSeconds = cooldownSeconds
        view.onAcquireFocus = onAcquireFocus
        return view
    }

    func updateUIView(_ uiView: LunaDirectionalFocusBridgeUIView, context: Context) {
        uiView.isBridgeEnabled = isEnabled
        uiView.cooldownSeconds = cooldownSeconds
        uiView.onAcquireFocus = onAcquireFocus
    }
}

@MainActor
final class LunaDirectionalFocusBridgeUIView: UIView {
    var isBridgeEnabled: Bool = false
    var cooldownSeconds: TimeInterval = 0.12
    var onAcquireFocus: (@MainActor () -> Void)?
    private var isBouncing: Bool = false
    private var redirectTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            redirectTask?.cancel()
            redirectTask = nil
            cooldownTask?.cancel()
            cooldownTask = nil
            isBouncing = false
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        false
    }

    override var canBecomeFocused: Bool {
        isBridgeEnabled && !isBouncing
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === self else { return }
        isBouncing = true
        redirectTask?.cancel()
        cooldownTask?.cancel()
        redirectTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            self?.onAcquireFocus?()
        }
        let cooldownNs = UInt64(max(0, cooldownSeconds) * 1_000_000_000)
        cooldownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: cooldownNs)
            guard !Task.isCancelled else { return }
            self?.isBouncing = false
        }
    }
}
#endif
