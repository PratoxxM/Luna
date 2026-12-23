import SwiftUI

struct MobileMovieDownloadButton: View {
    let manifest: OfflineDownloadManifest?
    let isPreparing: Bool
    let onStartDownload: () -> Void
    let onPlayOffline: (OfflineDownloadManifest) -> Void
    let onPauseResume: (OfflineDownloadManifest) -> Void

    var body: some View {
        if let manifest {
            switch manifest.status {
            case .completed:
                MobileActionTile(title: "Nedlastet", systemImage: "checkmark.circle.fill", isActive: true) {
                    onPlayOffline(manifest)
                }
            case .downloading:
                let pct = Int((manifest.progressFraction * 100.0).rounded())
                MobileActionTile(title: "\(pct) %", systemImage: "pause.circle") {
                    onPauseResume(manifest)
                }
                .accessibilityLabel("Pause nedlasting, \(pct) prosent")
            case .paused:
                MobileActionTile(title: "Gjenoppta", systemImage: "arrow.down.circle") {
                    onPauseResume(manifest)
                }
            case .queued:
                MobileActionTile(title: "I kø…", systemImage: "clock") {
                    onPauseResume(manifest)
                }
            case .failed:
                MobileActionTile(title: "Prøv igjen", systemImage: "arrow.clockwise.circle", isDestructive: true) {
                    onPauseResume(manifest)
                }
            }
        } else if isPreparing {
            MobileActionTile(title: "Klargjør…", systemImage: "hourglass") {}
                .disabled(true)
        } else {
            MobileActionTile(title: "Last ned", systemImage: "arrow.down.circle") {
                onStartDownload()
            }
        }
    }
}

struct MobileEpisodeDownloadBadgeButton: View {
    let manifest: OfflineDownloadManifest?
    let isPreparing: Bool
    let isDisabled: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Group {
                if let manifest {
                    switch manifest.status {
                    case .completed:
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(LunaTheme.champagneLight)
                    case .downloading:
                        ZStack {
                            Circle()
                                .stroke(LunaTheme.warmSpecular.opacity(0.2), lineWidth: 2)
                            Circle()
                                .trim(from: 0, to: max(0.05, manifest.progressFraction))
                                .stroke(LunaTheme.champagneLight, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 22, height: 22)
                    case .paused, .queued:
                        Image(systemName: "pause.circle")
                            .foregroundStyle(LunaTheme.sandMuted)
                    case .failed:
                        Image(systemName: "exclamationmark.arrow.circlepath")
                            .foregroundStyle(LunaTheme.terracottaAlert)
                    }
                } else if isPreparing {
                    ProgressView()
                        .tint(LunaTheme.champagneLight)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(isDisabled ? LunaTheme.sandMuted.opacity(0.35) : LunaTheme.sandMuted)
                }
            }
            .font(LunaTheme.Font.listRowIcon)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isPreparing)
        .accessibilityLabel(statusDescription)
    }

    private var statusDescription: String {
        guard let manifest else { return isPreparing ? "Klargjør nedlasting" : "Last ned" }
        switch manifest.status {
        case .completed: return "Spill av nedlastet episode"
        case .downloading: return "Pause nedlasting, \(Int((manifest.progressFraction * 100.0).rounded())) prosent"
        case .paused, .queued: return "Gjenoppta nedlasting"
        case .failed: return "Nedlasting feilet, prøv igjen"
        }
    }
}
