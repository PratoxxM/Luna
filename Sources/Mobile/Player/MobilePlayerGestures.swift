import Foundation
import Observation
import SwiftUI
import UIKit

enum MobileSkipSymbol {
    static func backward(for preset: SkipStepPreset) -> String {
        switch preset {
        case .ten: return "gobackward.10"
        case .fifteen: return "gobackward.15"
        case .thirty: return "gobackward.30"
        }
    }

    static func forward(for preset: SkipStepPreset) -> String {
        switch preset {
        case .ten: return "goforward.10"
        case .fifteen: return "goforward.15"
        case .thirty: return "goforward.30"
        }
    }
}

@MainActor
@Observable
final class MobileSkipFeedbackState {
    private(set) var backwardAccumulatedSeconds: Int = 0
    private(set) var forwardAccumulatedSeconds: Int = 0
    private(set) var statusToastMessage: String? = nil

    @ObservationIgnored private var backwardClearTask: Task<Void, Never>?
    @ObservationIgnored private var forwardClearTask: Task<Void, Never>?
    @ObservationIgnored private var statusClearTask: Task<Void, Never>?

    func registerBackwardSkip(seconds: Int) {
        forwardAccumulatedSeconds = 0
        forwardClearTask?.cancel()
        backwardAccumulatedSeconds += max(1, seconds)
        backwardClearTask?.cancel()
        backwardClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.backwardAccumulatedSeconds = 0
            }
        }
    }

    func registerForwardSkip(seconds: Int) {
        backwardAccumulatedSeconds = 0
        backwardClearTask?.cancel()
        forwardAccumulatedSeconds += max(1, seconds)
        forwardClearTask?.cancel()
        forwardClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.forwardAccumulatedSeconds = 0
            }
        }
    }

    func showStatusToast(_ message: String) {
        statusClearTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            statusToastMessage = message
        }
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.statusToastMessage = nil
            }
        }
    }

    func cancelTasks() {
        backwardClearTask?.cancel()
        forwardClearTask?.cancel()
        statusClearTask?.cancel()
    }
}

struct MobilePlayerGestureLayer: View {
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    let skipStep: SkipStepPreset
    let onSingleTap: () -> Void
    let onDoubleTapSkip: (Double) -> Void
    let onPinchAspectChange: (Bool) -> Void

    @State private var didTriggerPinchInGesture = false

    var body: some View {
        let topGuard = max(safeAreaInsets.top, 44)
        let bottomGuard = max(safeAreaInsets.bottom, 44)
        let sideWidth = size.width / 3.0

        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    onDoubleTapSkip(-skipStep.stepSeconds)
                }
                .onTapGesture(count: 1) {
                    onSingleTap()
                }
                .frame(width: sideWidth)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 1) {
                    onSingleTap()
                }
                .frame(width: sideWidth)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    onDoubleTapSkip(skipStep.stepSeconds)
                }
                .onTapGesture(count: 1) {
                    onSingleTap()
                }
                .frame(width: sideWidth)
        }
        .padding(.top, topGuard)
        .padding(.bottom, bottomGuard)
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    guard !didTriggerPinchInGesture else { return }
                    if value.magnification > 1.12 {
                        didTriggerPinchInGesture = true
                        onPinchAspectChange(true)
                    } else if value.magnification < 0.88 {
                        didTriggerPinchInGesture = true
                        onPinchAspectChange(false)
                    }
                }
                .onEnded { _ in
                    didTriggerPinchInGesture = false
                }
        )
    }
}

struct MobileSkipFeedbackOverlay: View {
    let state: MobileSkipFeedbackState
    let skipStep: SkipStepPreset

    var body: some View {
        ZStack {
            HStack {
                if state.backwardAccumulatedSeconds > 0 {
                    skipPill(
                        symbol: MobileSkipSymbol.backward(for: skipStep),
                        text: "−\(state.backwardAccumulatedSeconds) s"
                    )
                    .padding(.leading, 36)
                    .transition(.opacity)
                }
                Spacer()
                if state.forwardAccumulatedSeconds > 0 {
                    skipPill(
                        symbol: MobileSkipSymbol.forward(for: skipStep),
                        text: "+\(state.forwardAccumulatedSeconds) s"
                    )
                    .padding(.trailing, 36)
                    .transition(.opacity)
                }
            }

            if let msg = state.statusToastMessage {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(LunaTheme.surfacePanel.opacity(0.90)))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(LunaTheme.champagneLight.opacity(0.32), lineWidth: 0.8)
                        )
                        .padding(.bottom, 108)
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    private func skipPill(symbol: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(LunaTheme.champagneLight)
            Text(text)
                .font(LunaTheme.Font.roundedTimeBadge)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Capsule(style: .continuous).fill(LunaTheme.surfacePanel.opacity(0.84)))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(LunaTheme.champagneLight.opacity(0.32), lineWidth: 0.8)
        )
    }
}

@MainActor
@Observable
final class MobileOrientationLockController {
    private(set) var isLandscapeLocked: Bool = false

    private var defaultMask: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    func toggleLandscapeLock() {
        setLandscapeLocked(!isLandscapeLocked)
    }

    func setLandscapeLocked(_ locked: Bool) {
        isLandscapeLocked = locked
        let targetMask: UIInterfaceOrientationMask = locked ? .landscape : defaultMask
        LunaMobileAppDelegate.orientationMaskOverride = locked ? .landscape : nil
        applyMask(targetMask)
    }

    func restoreDefaultOrientation() {
        guard isLandscapeLocked || LunaMobileAppDelegate.orientationMaskOverride != nil else {
            return
        }
        isLandscapeLocked = false
        LunaMobileAppDelegate.orientationMaskOverride = nil
        applyMask(defaultMask)
    }

    private func applyMask(_ mask: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let windowScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        for window in windowScene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        windowScene.requestGeometryUpdate(preferences) { _ in }
    }
}
