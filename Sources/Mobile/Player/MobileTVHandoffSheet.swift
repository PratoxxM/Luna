import SwiftUI

struct MobileTVHandoffSheet: View {
    let controller: TVHandoffController
    /// Present in the player: resume on this device after a failed transfer.
    var onContinueHere: (() -> Void)?

    @State private var confirmationTarget: TvHandoffTarget?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    switch controller.state {
                    case .choosing:
                        targetList
                    case .sending(let target):
                        MobileLoadingView(message: "Klargjør i \(target.displayName)…")
                            .frame(minHeight: 180)
                    case .failed(let message):
                        failure(message)
                    case .finished(let message):
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.champagneLight)
                            .frame(maxWidth: .infinity, minHeight: 180)
                    }
                }
                .padding(16)
            }
            .background(LunaTheme.surfacePanel)
            .navigationTitle("Fortsett på TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lukk") { dismiss() }
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
        }
        .onAppear { controller.reset() }
        .task { await controller.refreshTargets() }
        .confirmationDialog(
            "Avbryte det som spilles?",
            isPresented: Binding(
                get: { confirmationTarget != nil },
                set: { if !$0 { confirmationTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmationTarget
        ) { target in
            Button("Spill i \(target.displayName)") {
                Task { await controller.send(to: target) }
            }
        } message: { target in
            Text("\(target.displayName) spiller noe annet nå.")
        }
    }

    @ViewBuilder
    private var targetList: some View {
        if controller.targets.isEmpty {
            VStack(spacing: 14) {
                Text(controller.didFailToLoadTargets
                    ? "Får ikke kontakt med LunaCore akkurat nå."
                    : "Ingen Apple TV er paret med LunaCore ennå.")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .multilineTextAlignment(.center)
                if controller.didFailToLoadTargets {
                    MobileSecondaryButton(title: "Prøv igjen", systemImage: "arrow.clockwise") {
                        Task { await controller.refreshTargets() }
                    }
                }
            }
            .frame(minHeight: 120)
        }
        ForEach(controller.targets) { target in
            Button {
                if target.playing {
                    confirmationTarget = target
                } else {
                    Task { await controller.send(to: target) }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "appletv.fill")
                        .font(LunaTheme.Font.listRowIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.displayName)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.linenPrimary)
                        Text(target.statusLabel)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 56)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LunaTheme.warmSpecular.opacity(0.06))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 14) {
            Text(message)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .multilineTextAlignment(.center)
            MobilePrimaryButton(title: "Prøv igjen", systemImage: "arrow.clockwise") {
                controller.reset()
            }
            if let onContinueHere {
                MobileSecondaryButton(title: "Fortsett her", systemImage: "play.fill") {
                    onContinueHere()
                    dismiss()
                }
            }
        }
        .padding(.top, 24)
    }
}
