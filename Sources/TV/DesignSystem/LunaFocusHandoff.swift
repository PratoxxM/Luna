import Observation
import SwiftUI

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
