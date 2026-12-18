import SwiftUI

struct PairingOnboardingView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @State private var viewModel: PairingViewModel

    init(isPreviewMode: Bool = false) {
        let discovery: any ServerDiscoveryProviding = isPreviewMode
            ? PreviewMockServerDiscovery()
            : BonjourServerBrowser()
        _viewModel = State(initialValue: PairingViewModel(discovery: discovery))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack {
            AmbientBackdropView()

            VStack(spacing: 36) {
                VStack(spacing: 14) {
                    LunaCrescentMarkView(size: 68, color: LunaTheme.champagneLight)

                    Text("Luna")
                        .font(LunaTheme.Font.heroSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                }
                .background {
                    RadialGradient(
                        stops: [
                            .init(color: LunaTheme.surfacePanel.opacity(0.85), location: 0.0),
                            .init(color: LunaTheme.surfacePanel.opacity(0.45), location: 0.38),
                            .init(color: LunaTheme.champagneLight.opacity(0.04), location: 0.62),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 250
                    )
                    .frame(width: 560, height: 560)
                    .allowsHitTesting(false)
                }

                if let pairingInfo = viewModel.pairingInfo, let selectedBaseURL = viewModel.selectedBaseURL {
                    pairingCodePanel(pairingInfo: pairingInfo, baseURL: selectedBaseURL)
                } else {
                    discoveryPanel
                }

                if let errorMessage = viewModel.errorMessage {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(LunaTheme.terracottaAlert)
                            .frame(width: 8, height: 8)
                        Text(errorMessage)
                            .lunaEditorialBodyStyle()
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 920)
                }
            }
            .padding(60)
        }
        .onAppear {
            viewModel.startDiscovery()
            viewModel.handleDiscoveredServers(viewModel.discoveredServers, session: sessionStore)
        }
        .onDisappear {
            viewModel.stopDiscovery()
        }
        .onChange(of: viewModel.discoveredServers) { _, discovered in
            viewModel.handleDiscoveredServers(discovered, session: sessionStore)
        }
    }

    private var discoveryPanel: some View {
        @Bindable var viewModel = viewModel
        let servers = viewModel.discoveredServers

        return VStack(spacing: 26) {
            if servers.isEmpty {
                HStack(spacing: 16) {
                    ProgressView()
                    Text("Søker etter LunaCore på lokalnettet…")
                        .font(LunaTheme.Font.cardTitle)
                        .foregroundStyle(LunaTheme.moonlight)
                }
            } else {
                VStack(spacing: 16) {
                    Text("Funnet på lokalnettet")
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.sandMuted)

                    ForEach(Array(servers.enumerated()), id: \.element.id) { index, srv in
                        LunaPillButton(
                            "\(srv.name) · \(srv.displayAddress)",
                            systemImage: "server.rack",
                            prominence: (!viewModel.showManualInput && index == 0) ? .primary : .glassPill
                        ) {
                            guard !viewModel.isRequestingCode else { return }
                            viewModel.startPairing(
                                against: srv.baseURL,
                                localHostnameURL: srv.localHostnameURL,
                                session: sessionStore
                            )
                        }
                        .disabled(viewModel.isRequestingCode)
                    }
                }
            }

            if viewModel.showManualInput {
                VStack(spacing: 16) {
                    LunaTextField(
                        "Serveradresse (f.eks. http://lunacore.local:8090)",
                        text: $viewModel.manualURLInput,
                        leadingSystemImage: "server.rack",
                        keyboardType: .URL,
                        returnKeyType: .go,
                        onSubmit: {
                            guard !viewModel.isRequestingCode else { return }
                            viewModel.submitManualURL(session: sessionStore)
                        }
                    )
                    .frame(width: 760)

                    HStack(spacing: 20) {
                        LunaPillButton(
                            viewModel.isRequestingCode ? "Kobler til…" : "Start paring",
                            systemImage: "link",
                            prominence: .primary
                        ) {
                            guard !viewModel.isRequestingCode else { return }
                            viewModel.submitManualURL(session: sessionStore)
                        }
                        .disabled(viewModel.isRequestingCode)

                        LunaPillButton("Skjul manuell adresse", prominence: .subtleChip) {
                            viewModel.showManualInput = false
                        }
                    }
                }
                .onExitCommand {
                    viewModel.showManualInput = false
                }
            } else {
                LunaPillButton("Skriv inn serveradresse manuelt", systemImage: "keyboard", prominence: .subtleChip) {
                    viewModel.showManualInput = true
                }
            }
        }
    }

    private func pairingCodePanel(pairingInfo: TvPairingRequestResponse, baseURL: URL) -> some View {
        let isCodeExpired = viewModel.isCodeExpired

        return VStack(spacing: 28) {
            Text(isCodeExpired ? "Paringskoden er utløpt" : "Godkjenn TV-en i LunaCore")
                .font(LunaTheme.Font.sectionTitle)
                .foregroundStyle(isCodeExpired ? LunaTheme.warn : LunaTheme.linenPrimary)

            LunaGlassSurface(
                cornerRadius: LunaTokens.Radius.panel,
                tintColor: LunaTheme.surfacePanel,
                opaqueBaseOpacity: LunaGlassStyle.modalBaseOpacity,
                specularOpacity: 0.03,
                borderColor: LunaTheme.modalBorderColor,
                borderWidth: 1.0,
                showsShadow: true
            ) {
                Text(isCodeExpired ? "------" : pairingInfo.displayCode)
                    .font(LunaTheme.Font.pairingCode.monospacedDigit())
                    .foregroundStyle(isCodeExpired ? LunaTheme.sandMuted.opacity(0.65) : LunaTheme.champagneLight)
                    .padding(.horizontal, 56)
                    .padding(.vertical, 28)
            }

            VStack(spacing: 8) {
                Text("Åpne LunaCore på iPhone eller Mac → Apple TV.")
                    .lunaEditorialBodyStyle()
                Text("Velg rom («Kjellerstua» eller «Stua») og trykk Godkjenn — Luna logger inn automatisk.")
                    .lunaEditorialBodyStyle()
                Text("Tilkobling: \(baseURL.absoluteString)")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.center)

            HStack(spacing: 24) {
                LunaPillButton(
                    viewModel.isRequestingCode ? "Henter ny kode…" : "Ny kode",
                    systemImage: "arrow.clockwise",
                    prominence: .primary
                ) {
                    guard !viewModel.isRequestingCode else { return }
                    viewModel.startPairing(
                        against: baseURL,
                        localHostnameURL: viewModel.selectedLocalHostnameURL,
                        session: sessionStore
                    )
                }
                .disabled(viewModel.isRequestingCode)

                LunaPillButton("Bytt server", systemImage: "network", prominence: .glassPill) {
                    viewModel.resetServerSelection()
                }
            }
        }
        .onExitCommand {
            viewModel.resetServerSelection()
        }
    }
}

@MainActor
@Observable
private final class PreviewMockServerDiscovery: ServerDiscoveryProviding {
    var servers: [DiscoveredLunaCoreServer] = []
    var isSearching: Bool = false

    func start() {
        isSearching = false
        servers = [
            DiscoveredLunaCoreServer(
                id: "preview-lunacore",
                name: "LunaCore (Stua)",
                baseURL: PreviewMockFixtures.previewBaseURL,
                apiPath: BonjourDiscoveryPolicy.defaultAPIPath,
                localHostnameURL: nil
            )
        ]
    }

    func stop() {}
}
