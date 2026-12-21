import SwiftUI

/// Full-width Master-Detail Settings row that cycles through options on Select,
/// keeping D-pad Up/Down straight inside the detail `.focusSection()` and Left cleanly
/// returning to the sidebar without diagonal jumps onto narrow pills.
struct SettingsCycleRow<Value: Equatable, SubtitleContent: View>: View {
    let title: String
    let subtitle: String?
    let options: [Value]
    let selection: Value
    let labelForValue: (Value) -> String
    let isFocused: Bool
    @ViewBuilder let subtitleContent: () -> SubtitleContent
    let onSelect: (Value) -> Void

    init(
        title: String,
        subtitle: String? = nil,
        options: [Value],
        selection: Value,
        labelForValue: @escaping (Value) -> String,
        isFocused: Bool,
        onSelect: @escaping (Value) -> Void
    ) where SubtitleContent == EmptyView {
        self.title = title
        self.subtitle = subtitle
        self.options = options
        self.selection = selection
        self.labelForValue = labelForValue
        self.isFocused = isFocused
        self.subtitleContent = { EmptyView() }
        self.onSelect = onSelect
    }

    init(
        title: String,
        subtitle: String? = nil,
        options: [Value],
        selection: Value,
        labelForValue: @escaping (Value) -> String,
        isFocused: Bool,
        @ViewBuilder subtitleContent: @escaping () -> SubtitleContent,
        onSelect: @escaping (Value) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.options = options
        self.selection = selection
        self.labelForValue = labelForValue
        self.isFocused = isFocused
        self.subtitleContent = subtitleContent
        self.onSelect = onSelect
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTheme.modalRowRadius, style: .continuous)
        let currentLabel = labelForValue(selection)

        Button {
            guard options.count > 1 else { return }
            let next = SettingsFocusModel.nextCycleValue(current: selection, in: options)
            onSelect(next)
        } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(LunaTheme.Font.cardTitle)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.76))
                            .lineLimit(2)
                    } else {
                        subtitleContent()
                    }
                }
                Spacer(minLength: 20)
                if options.count > 1 {
                    HStack(spacing: 10) {
                        Text(currentLabel)
                            .font(LunaTheme.Font.subtitle.weight(.semibold))
                            .foregroundStyle(isFocused ? LunaTheme.champagneLight : LunaTheme.linenPrimary.opacity(0.90))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(LunaTheme.Font.pillIcon)
                            .foregroundStyle(isFocused ? LunaTheme.champagneLight : LunaTheme.sandMuted.opacity(0.72))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(isFocused ? LunaTheme.champagneDeep.opacity(0.28) : LunaTheme.segmentedWellFill)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isFocused ? LunaTheme.champagneLight.opacity(0.55) : LunaTheme.rowSeparator.opacity(0.85),
                                lineWidth: 1.0
                            )
                            .allowsHitTesting(false)
                    )
                } else {
                    Text(currentLabel)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .background {
                if isFocused {
                    shape.fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else {
                    shape.fill(Color.clear)
                }
            }
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(LunaTheme.primaryCTAFocusedRimGradient, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        }
        .lunaChromelessButton(shape)
        .accessibilityValue(currentLabel)
        .accessibilityHint("Trykk Velg for å veksle verdi")
    }
}

struct SettingsAudioSyncSheetView: View {
    @Environment(ComfortPreferences.self) private var comfort
    let onClose: () -> Void
    @FocusState private var closeFocused: Bool

    var body: some View {
        LunaSheetContainer(
            title: SettingsAdvancedSectionView.audioSyncTitle,
            titleUsesSerif: true,
            subtitle: "Negativ verdi sender lyden tidligere · gjelder alle avspillinger på denne Apple TV-en",
            width: .narrow,
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Spacer(minLength: 0)
                    LunaInlineSyncStepper(
                        offsetMs: comfort.audioDelayMs,
                        stepMs: PlaybackSyncTimingPolicy.audioStepMs,
                        compact: false,
                        isHDRSafe: false,
                        focusPrefix: "settings-audio-sync-sheet",
                        onMinus: { comfort.adjustAudioDelay(byMs: -PlaybackSyncTimingPolicy.audioStepMs) },
                        onReset: { comfort.resetAudioDelay() },
                        onPlus: { comfort.adjustAudioDelay(byMs: PlaybackSyncTimingPolicy.audioStepMs) }
                    )
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)

                LunaPillButton("Ferdig", prominence: .primary) {
                    onClose()
                }
                .focused($closeFocused)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .onAppear {
            closeFocused = true
        }
    }
}
