# Luna (`v4.3.0`) — Codebase Module Map

Domain-level architecture, dual-target build boundary, `/api/tv/v2` surface mapping, and test layout for **Luna** (`tvOS 26.0`, Swift `6.2`, `AetherEngine 7.82.0`).

---

## 1. Dual-Target Build Topology

| Target | Manifest | Platform | Scope |
| :--- | :--- | :--- | :--- |
| **`LunaCore`** | `Package.swift` | Linux (`swift:6.2`) & macOS | Pure-Swift networking, `/api/tv/v2` DTOs, `DiskSWRStore`, `ArtworkDiskCache`, `BlurHashDecoder`, `SideloadSafeStorage`, `ServerSessionCore`, `CatalogShelfIndexer`, `SmartTrackRuleEngine`, pure ViewModels, and playback/timeline/scrub/series policies. Zero `SwiftUI`/`UIKit`/`AVFoundation` dependencies. |
| **`Luna`** | `project.yml` + `Packages/AetherBridge/` | `tvOS 26.0` (`arm64` & Simulator) | Full Lampelys 10-foot `SwiftUI`/`UIKit` app shell, `NWBrowser` Bonjour discovery, `CoreGraphics`/`ImageIO` `ArtworkPipeline`, `AVAudioSession`/QMS display criteria coordination, and single-instance `@MainActor AetherEngine` (`7.82.0`) playback host. |

---

## 2. Source Domains (`Sources/` & `Packages/`)

### `Sources/App/` — Lifecycle, Top Bar & Offline Preview Mode
- Owns the single app-lifetime `@MainActor AetherEngine`, root `MainNavigationShell` (*Hjem · Filmer · Serier · Bibliotek* + *Søk · Innstillinger*), `LunaTopBarView`, scroll-collapse/Menu-wakeup state (`LunaNavigationBarVisibility`), and deterministic `--preview-screen` / `--preview-focus` Simulator launch fixtures (`PreviewLaunchConfiguration`, `PreviewMockFixtures`, `PreviewMockDetailAndPlayerFixtures`, `PreviewMockURLProtocol`, `PreviewMockArtworkRenderer`).

### `Sources/Core/` — Networking, Discovery, Config, Cache, Models & Playback Policies
- **`Config/`**: Bundle-ID-independent `SideloadSafeStorage` (`luna.v1.*` keys for ATVLoadly OTA safety), `DeviceHardwareCapabilities` (A19 8 GB RAM / 128 GB NVMe / Wi-Fi 7, `4 GiB` session cache / `2 GiB` NVMe free reserve / `1,024 MiB` RAM reserve / `512 MiB` memory shed floor / `96` forward segments), `ComfortPreferenceModels` (`RoomProfileLockMode`: `.auto`, `.stua` HDR10+ `5.1.2`, `.kjellerstua` DV P7 FEL `7.1.4`; calibrated paper-white `HDRSubtitlePreset` `1.0×`/`0.88×`/`0.78×`), `ServerFailoverPolicy`, `@Observable ServerSessionCore` + `ServerSessionCore+DeviceEvents` (`GET /api/tv/v2/bootstrap`, `PATCH /api/tv/v2/device/profile`, live WS event/handoff orchestration), `AppSessionStore` Darwin adapter, `ComfortPreferences`, `PlaybackPreferenceStore`, and `SmartTrackRuleEngine`.
- **`Discovery/`**: Pure-Swift `BonjourServiceParser` and tvOS `NWBrowser` `BonjourServerBrowser` for dual-stack `_lunacore._tcp` mDNS discovery.
- **`Cache/`**: Consolidated multi-tab conditional ETag/JSON `DiskSWRStore`, size-agnostic `ArtworkSubjectKey`, SHA-256 `ArtworkDiskCache` + `ThreadSafeLRUMemoryCache`, `InflightTaskCoalescer`, pure-Swift `BlurHashDecoder`, and off-main-actor `CoreGraphics` `ArtworkPipeline` / `BlurHashImageCache`.
- **`Catalog/` & `Models/`**: `CatalogShelfIndexer` (handoff ordering & cross-row active-series deduplication), `Codable` `/api/tv/v2` DTOs (`MediaCardModels`, `HomeShelfModels`, `CatalogAndLibraryModels`, `DetailModels`, `PlaybackModels`, `PlaybackActionModels`, `PlaybackDrawerModels`, `TvDeletionModels`), `ChapterModels` (`theintrodb` + MKV merge & `.postCredits`), and `EpisodeTitleFormatter`.
- **`Networking/`**: `LunaCoreHTTPTransport`, `LunaCoreClient` extensions (`/pair/*`, `/bootstrap`, `/home`, `/catalog/*`, `/rows/*`, `/library`, `/items/*`, `/search`, `/monitor`, `/watchlist`, `/watched`, `/delete/*`, `/playback/*` incl. `/playback/cancel`), `LunaCoreSessionPool` (`api`, `artwork`, `ws`, `ws-device` lanes + self-signed LAN TLS trust), `PlaybackResolveSocket` (`WS /api/tv/v2/ws/playback/:resolveId`), and `DeviceEventSocket` (`WS /api/tv/v2/ws/device`).
- **`Playback/`**: Pure-Swift playback state machines and math: `PlaybackCoreAbstractions` (`PlaybackCurtainWatchdog` `5.0 s` / `2.5 s` switch, `PlaybackCurtainPresentationPolicy` `180 ms` `0-RTT` silent black grace, `PlaybackPrewarmBudgetPolicy`, `PlaybackErrorGuidancePolicy`, `PlaybackStallCounter`), `PlaybackStartupAndRangePolicies` (`ColdStartLoadPolicy`, `VideoDynamicRangeFormatter`), `PlaybackFailoverPolicy` (`10 s` stalled / `14 s` rebuffering, max `2` attempts), `PlaybackSessionPolicy`, `PlaybackStopReceipt`, `PlayerOSDVisibilityPolicy`, `PlayerStartupState`, `PlayerTimelinePolicy` (`0.5s`/`2s`/`10s` buckets & 6-step `Menu` exit ladder), `RemoteScrubMath`, `PlaybackTrickplayPolicy` (includes `BackgroundScrubPreviewPolicy`), `PlaybackTrackIntent`, `OriginalLanguageTrackSelector`, `PlaybackSubtitleSyncActionPolicy`, `DolbyVisionFallbackPolicy`, `EmbeddedFontNamePolicy`, `SubtitleOCRPolicy`, `SubtitleOverlayLayout` (includes `SubtitleCueIndex`), and `SeriesFlowPolicy` / `SeriesFlowEligibility`.

### `Sources/DesignSystem/` — Lampelys 10-Foot Design System
- Generated `LunaTokens` (from `design/tokens.json`, `>= 22 pt` tvOS typography floor), `LunaTheme` & `LunaThemeTypography` (neutral-warm obsidian `#0E0E0D` / `#1A1A19` & honey-brass `#C48C3A`), `LunaCopy` (Norwegian localization & pluralization paired with `Resources/Localizable.xcstrings`), `LunaFocusStyle`, `LunaControls` (`LunaSegmentedControl`, `LunaToggleSwitch`, `LunaUnderlineTabButton`, `LunaOutlineBadge`), `LunaPillButton`, `LunaListRow`, `LunaSheetContainer`, `LunaBadges`, `LunaTextField`, `CachedArtworkView`, `AmbientBackdropView`, and `PosterCardView` / `BackdropCardView`.

### `Sources/Features/` & `Packages/AetherBridge/` — Screens, ViewModels & Player Host
- **`Onboarding/`, `Home/`, `Browse/`, `Library/`, `Search/`, `Detail/`, `Settings/`, `Shared/`**: Pure-Swift `@Observable` ViewModels (`PairingViewModel`, `HomeViewModel`, `CatalogBrowseViewModel`, `LibraryViewModel`, `SearchViewModel`, `MediaDetailViewModel`, `DetailPreResolveController`, `SourcePickerViewModel`) paired with focus-isolated tvOS `SwiftUI` views and modal sheets, including `CatalogFilterBarView` + `CatalogGenrePickerSheetView`, 3-tab `LibraryFilterStripsView` (*Filmer · Serier · Huskeliste*) + non-focusable `LibraryStorageCapacityCard`, custom obsidian `SearchView` + `SearchInlineKeyboardView` (with hidden text-field trigger for Siri/iPhone Continuity), `PersonPillButton` + `CustomRowBrowseView` (`person:*` filmography explorer), and 4-tab `SettingsView` (`audioAndVideo`, `subtitles`, `advanced`, `system`).
- **`Player/` & `Packages/AetherBridge/`**: Pins `AetherEngine 7.82.0` with 5 audio/Dolby Vision traits (`TrueHDObjectAudio`, `DTSXObjectAudio`, `DualLayerDolbyVision`, `DolbyVisionFelCurves`, `DolbyVisionStillReshaping`) and coordinates playback through `PlayerViewModel` and its controllers (`PlayerSessionController`, `PlayerSessionController+ResolveAndSwitch`, `PlayerSessionController+SourceSwitch`, `PlayerSessionController+Teardown`, `PlayerSessionController+Alternatives`, `PlayerSessionController+Failover`, `PlayerResolvePipeline`, `PlayerEngineConfigurator`, `PlayerTransportProtocol`, `PlayerEnginePublishers`, `PlayerTrackController`, `PlayerScrubController`, `PlayerRestoreController`, `PlayerQoSReporter`, `PlayerRemoteCommandHandler`, `PlayerNextEpisodePrewarmer`), `PlayerOSDCoordinator`, `PlayerAudioSessionCoordinator`, `PlayerNowPlayingCoordinator`, `PlayerContainerView`, `PlayerContainerOverlayHelpers`, `PlayerFatalErrorOverlayView`, `PlayerTimelineScrubberView`, `ScrubPreviewBubbleView`, `SiriRemoteTouchSurface`, `ResolvingCurtainView`, `PlayerBottomBarView`, `PlayerQuickPanelView`, `SubtitleOverlayView`, `SubtitleCueLabelView`, `EmbeddedFontRegistry`, `SeriesFlowOverlays`, `SeriesFlowCardViews`, and `NerdHUDView`.

---

## 3. Test Architecture (`Tests/`)

| Suite Directory | Runner | Responsibility |
| :--- | :--- | :--- |
| **`Tests/LunaCoreTests/`** | `./scripts/test-core.sh --agent` (`swift test --parallel` in `swift:6.2`) | 14 canonical suites + shared `LunaCoreTestSupport.swift` (`<= 700 LOC`): `CatalogAndLibraryViewModelsTests`, `DetailAndSourcePickerViewModelsTests`, `DeviceSyncAndHandoffTests`, `DiskSWRAndArtworkCacheTests` (incl. `InflightTaskCoalescer`), `EpisodeAndChapterModelsTests`, `HomeAndShelfViewModelsTests`, `LunaCoreClientAndTransportTests`, `ModelDecodingAndContractsTests`, `PlaybackDiagnosticsAndSubtitlePoliciesTests`, `PlaybackTimelineAndScrubTests`, `PlaybackTrackAndLanguageTests` (incl. `ComfortPreferences`/audio shaping), `SearchAndPairingViewModelsTests` (incl. Bonjour/failover), `SeriesFlowAndCurtainPolicyTests`, `SideloadStorageAndSessionTests`. |
| **`Tests/LunaTests/`** | `xcodebuild test -scheme Luna` (tvOS Simulator in `.github/workflows/build-tvos.yml`) | 10 canonical suites + shared `PlayerTestDoubles.swift` (`<= 700 LOC`): `ArtworkPipelineAndThemeTests` (incl. `EmbeddedFontRegistry`/SFNT), `BonjourServerBrowserTests`, `HomeCatalogAndDetailViewsTests`, `NavigationAndSettingsViewsTests` (incl. QMS 60 Hz menu/detail `AVDisplayCriteria`), `PlayerFocusAndHandoffTests`, `PlayerLifecycleAndRestoreTests`, `PlayerQuickPanelAndSwitchTests`, `PlayerSeriesAndQoSTests`, `PlayerTimelineAndTrackSyncTests`, `PreviewRenderingAndLaunchTests`. |

---

## 4. Guardrails, Sandbox & CI Workflows

- **`./ops/bin/luna-check --agent`**: Fast (`< 0.3s` local, `--remote` in CI) static gate enforcing `0755`/`0644` permissions, `<= 700 LOC`, sideload safety, `>= 22 pt` typography floor, iOS-API & cold-Material blocks, public-repo hygiene, `Localizable.xcstrings` & `VERSION` parity, test naming hygiene, and `ops/bin/luna-design-tokens --check`.
- **`preview/`**: Local `1920×1080` HTML/CSS/JS Lampelys focus & overscan sandbox (`preview/index.html`, generated `preview/tokens.css`).
- **`.github/workflows/tvos-vision.yml`**: Parallel `luna-check --remote` + `linux-core-tests`, followed by `xcodebuild build` (no XCTest overhead) and rapid Simulator screenshot capture (`6` core screens by default, `31` `PreviewScreenTarget` screens including `person` + `search-focused` via `inputs.screens` or `[vision-all]`).
- **`.github/workflows/build-tvos.yml`**: Parallel `luna-check --remote` + `linux-core-tests`, diff-gated `test-tvos` on tvOS Simulator, `arm64` Release `Luna-unsigned.ipa` packaging, and rolling `latest` GitHub Release upload for ATVLoadly.
