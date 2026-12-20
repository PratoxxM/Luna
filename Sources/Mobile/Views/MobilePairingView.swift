import SwiftUI

struct MobilePairingView: View {
    let session: AppSessionStore
    @State private var viewModel = PairingViewModel(discovery: BonjourServerBrowser())

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    LunaCrescentShape()
                        .fill(LunaTheme.champagneLight)
                        .frame(width: 44, height: 44)
                    Text("Luna")
                        .font(LunaTheme.Font.heroSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                    Text("Koble iPhone eller iPad til LunaCore for rolig soveromsstrømming og romlyd.")
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
                .padding(.top, 48)

                if let info = viewModel.pairingInfo {
                    pairingCodeCard(info)
                } else {
                    discoveryCard
                }

                if let err = viewModel.errorMessage {
                    Text(err)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.terracottaAlert)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .onAppear { viewModel.startDiscovery() }
        .onDisappear { viewModel.stopDiscovery() }
        .onChange(of: viewModel.discoveredServers) { _, servers in
            viewModel.handleDiscoveredServers(servers, session: session)
        }
    }

    private func pairingCodeCard(_ info: TvPairingRequestResponse) -> some View {
        VStack(spacing: 16) {
            Text("Godkjenn denne koden i LunaCore Web → Apple TV")
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.sandMuted)
                .multilineTextAlignment(.center)

            Text(info.displayCode)
                .font(LunaTheme.Font.pairingCode)
                .foregroundStyle(LunaTheme.pairingDigitChampagne)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LunaTheme.surfacePanel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LunaTheme.champagneLight.opacity(0.35), lineWidth: 1.0)
                )

            if viewModel.isCodeExpired, let baseURL = viewModel.selectedBaseURL {
                MobilePrimaryButton(title: "Hent ny kode", systemImage: "arrow.clockwise") {
                    viewModel.startPairing(
                        against: baseURL,
                        localHostnameURL: viewModel.selectedLocalHostnameURL,
                        session: session
                    )
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().tint(LunaTheme.champagneLight)
                    Text("Venter på godkjenning…")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                }
            }

            MobileSecondaryButton(title: "Bytt server") {
                viewModel.resetServerSelection()
            }
        }
        .padding(20)
        .frame(maxWidth: 420)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LunaTheme.surfacePanel.opacity(0.9))
        )
    }

    private var discoveryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Finn LunaCore")
                    .font(LunaTheme.Font.sectionTitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
                Spacer()
                if viewModel.discovery.isSearching {
                    ProgressView().tint(LunaTheme.champagneLight)
                }
            }

            if !viewModel.discoveredServers.isEmpty {
                ForEach(viewModel.discoveredServers) { server in
                    Button {
                        viewModel.startPairing(
                            against: server.baseURL,
                            localHostnameURL: server.localHostnameURL,
                            session: session
                        )
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(server.name)
                                    .font(LunaTheme.Font.cardTitle)
                                    .foregroundStyle(LunaTheme.linenPrimary)
                                Text(server.baseURL.absoluteString)
                                    .font(LunaTheme.Font.caption)
                                    .foregroundStyle(LunaTheme.sandMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(LunaTheme.Font.microChevron)
                                .foregroundStyle(LunaTheme.champagneLight)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LunaTheme.surfaceCard)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))

            VStack(alignment: .leading, spacing: 8) {
                Text("Eller skriv inn adresse manuelt")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                TextField("http://server:8090", text: $viewModel.manualURLInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(LunaTheme.Font.body)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LunaTheme.surfaceCard)
                    )
                MobilePrimaryButton(
                    title: viewModel.isRequestingCode ? "Kobler til…" : "Koble til"
                ) {
                    viewModel.submitManualURL(session: session)
                }
                .disabled(viewModel.isRequestingCode)
            }
        }
        .padding(20)
        .frame(maxWidth: 420)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LunaTheme.surfacePanel.opacity(0.9))
        )
    }
}
