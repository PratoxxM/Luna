import SwiftUI

struct PairingOnboardingView: View {
    private enum PairingCodeAction: Hashable {
        case refreshCode
        case switchServer
    }

    nonisolated static let digitColor: Color = LunaTheme.pairingDigitChampagne

    nonisolated static func statusPillText(baseURL: URL, isExpired: Bool) -> String {
        let host = baseURL.host?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (host?.isEmpty == false) ? host! : baseURL.absoluteString
        return isExpired ? "Kode utløpt · \(label)" : "Venter på godkjenning · \(label)"
    }

    @Environment(AppSessionStore.self) private var sessionStore
    @State private var viewModel: PairingViewModel
    @FocusState private var focusedCodeAction: PairingCodeAction?
    @Namespace private var pairingCodeNamespace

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
                VStack(spacing: 16) {
                    LunaCrescentMarkView(size: 68, color: LunaTheme.champagneLight, sculpted: true)

                    Text("Luna")
                        .font(LunaTheme.Font.heroSerif)
                        .tracking(1.0)
                        .foregroundStyle(LunaTheme.linenPrimary)
                }
                .background {
                    RadialGradient(
                        stops: [
                            .init(color: LunaTheme.specularRimTop.opacity(0.060), location: 0.0),
                            .init(color: LunaTheme.champagneDeep.opacity(0.032), location: 0.34),
                            .init(color: LunaTheme.champagneDeep.opacity(0.012), location: 0.68),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 12,
                        endRadius: 310
                    )
                    .frame(width: 620, height: 620)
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
        let groups = pairingInfo.codeTileGroups(isExpired: isCodeExpired)
        let approvalURL = TvPairingRequestResponse.pairingApprovalURL(
            baseURL: baseURL,
            displayCode: pairingInfo.displayCode,
            pairingCode: pairingInfo.pairingCode
        )

        return VStack(spacing: 30) {
            Text(isCodeExpired ? "Paringskoden er utløpt" : "Godkjenn TV-en i LunaCore")
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(isCodeExpired ? LunaTheme.warn : LunaTheme.linenPrimary)

            HStack(alignment: .center, spacing: 32) {
                HStack(spacing: 20) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        pairingCodeTile(group: group, isExpired: isCodeExpired)
                    }
                }

                PairingQRCodeTileView(approvalURL: approvalURL, isExpired: isCodeExpired)
            }

            VStack(spacing: 10) {
                Text("Åpne LunaCore på iPhone eller Mac → Apple TV.")
                    .lunaEditorialBodyStyle()
                Text("Velg rom («Kjellerstua» eller «Stua») og trykk Godkjenn — Luna logger inn automatisk.")
                    .lunaEditorialBodyStyle()

                HStack(spacing: 10) {
                    Circle()
                        .fill(isCodeExpired ? LunaTheme.warn : Self.digitColor)
                        .frame(width: 8, height: 8)
                    Text(Self.statusPillText(baseURL: baseURL, isExpired: isCodeExpired))
                        .font(LunaTheme.Font.badge)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Capsule().fill(LunaTheme.secondaryRestingFill))
                .overlay(
                    Capsule()
                        .strokeBorder(LunaTheme.controlRestingRimGradient, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                )
                .padding(.top, 6)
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
                .focused($focusedCodeAction, equals: .refreshCode)
                .prefersDefaultFocus(true, in: pairingCodeNamespace)

                LunaPillButton("Bytt server", systemImage: "network", prominence: .glassPill) {
                    viewModel.resetServerSelection()
                }
                .focused($focusedCodeAction, equals: .switchServer)
            }
            .focusScope(pairingCodeNamespace)
        }
        .onAppear {
            focusedCodeAction = .refreshCode
        }
        .onExitCommand {
            viewModel.resetServerSelection()
        }
    }

    private func pairingCodeTile(group: String, isExpired: Bool) -> some View {
        let chars = Array(group)
        return LunaGlassSurface(
            cornerRadius: 20,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: 0.78,
            specularOpacity: 0.02,
            borderColor: nil,
            borderGradient: LunaTheme.pairingTileRimGradient,
            borderWidth: 1.0,
            showsShadow: true
        ) {
            HStack(spacing: 0) {
                ForEach(Array(chars.enumerated()), id: \.offset) { index, ch in
                    Text(String(ch))
                        .font(LunaTheme.Font.pairingCode.monospacedDigit())
                        .foregroundStyle(isExpired ? LunaTheme.sandMuted.opacity(0.55) : Self.digitColor)
                        .frame(width: 78)

                    if index < chars.count - 1 {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: LunaTheme.warmSpecular.opacity(0.11), location: 0.5),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 1, height: 76)
                    }
                }
            }
            .padding(.horizontal, 28)
            .frame(
                minWidth: 292,
                minHeight: PairingQRCodeTileView.tileHeight,
                maxHeight: PairingQRCodeTileView.tileHeight
            )
            .background {
                ZStack {
                    LinearGradient(
                        colors: [LunaTheme.pairingTileTop, LunaTheme.pairingTileBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.warmSpecular.opacity(0.06), location: 0.0),
                            .init(color: .clear, location: 0.50),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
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
