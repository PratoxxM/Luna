import Observation
import SwiftUI

@MainActor
@Observable
final class CardFocusHandoffState {
    private(set) var targetID: String?
    private(set) var focusNonce: Int = 0
    @ObservationIgnored private var resetTask: Task<Void, Never>?

    func nonce(for id: String) -> Int {
        targetID == id ? focusNonce : 0
    }

    func handoff(to id: String, clearAfterNs: UInt64 = 90_000_000) {
        resetTask?.cancel()
        targetID = id
        focusNonce &+= 1
        resetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: clearAfterNs)
            guard !Task.isCancelled, let self else { return }
            self.targetID = nil
            self.resetTask = nil
        }
    }

    func clear() {
        resetTask?.cancel()
        resetTask = nil
        targetID = nil
    }
}

extension View {
    @ViewBuilder
    func lunaVerticalScrollFadeMask(
        enabled: Bool,
        topHeight: CGFloat,
        bottomHeight: CGFloat,
        softBottomFade: Bool = false
    ) -> some View {
        if enabled {
            self.mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.clear, LunaTheme.pureBlack],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topHeight)

                    LunaTheme.pureBlack

                    if softBottomFade {
                        LinearGradient(
                            stops: [
                                .init(color: LunaTheme.pureBlack, location: 0.0),
                                .init(color: LunaTheme.pureBlack.opacity(0.38), location: 0.55),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: bottomHeight)
                    } else {
                        LinearGradient(
                            colors: [LunaTheme.pureBlack, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: bottomHeight)
                    }
                }
            }
        } else {
            self
        }
    }
}

/// Atmospheric espresso vignette along the top (`52 pt` when scrolled past the top bar)
/// or bottom (`36 pt` over scrollable grids) so artwork and captions glide out softly.
struct LunaScrollEdgeVignette: View {
    enum Edge: Sendable {
        case top
        case bottom
    }

    nonisolated static let scrolledTopHeight: CGFloat = 52
    nonisolated static let scrollableBottomHeight: CGFloat = 36

    let edge: Edge
    let height: CGFloat

    init(edge: Edge, height: CGFloat? = nil) {
        self.edge = edge
        self.height = height ?? (edge == .top ? Self.scrolledTopHeight : Self.scrollableBottomHeight)
    }

    var body: some View {
        Group {
            switch edge {
            case .top:
                LinearGradient(
                    stops: [
                        .init(color: LunaTheme.espressoBase, location: 0.0),
                        .init(color: LunaTheme.espressoBase.opacity(0.62), location: 0.48),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height)
                .ignoresSafeArea(edges: [.top, .horizontal])
            case .bottom:
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: LunaTheme.espressoBase.opacity(0.55), location: 0.52),
                        .init(color: LunaTheme.espressoBase.opacity(0.94), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height)
                .ignoresSafeArea(edges: [.bottom, .horizontal])
            }
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }
}
