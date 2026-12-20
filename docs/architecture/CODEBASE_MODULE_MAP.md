# Luna (`v4.6.0`) — Codebase Module Map

Domain-level architecture, tri-target build boundary, `/api/tv/v2` surface mapping, and test layout for **Luna** (`tvOS 26.0` & `iOS 26.0`, Swift `6.2`, `AetherEngine 7.84.0`).

---

## 1. Tri-Target Build Topology (`Sources/{Core,Shared,TV,Mobile}`)

| Target | Manifest | Platform | Scope |
| :--- | :--- | :--- | :--- |
| **`LunaCore`** | `Package.swift` + `Packages/LunaEngineCore/` | Linux (`swift:6.2`) & macOS | Pure-Swift networking, `/api/tv/v2` DTOs, `AudioRouteClassifier` & `AudioBinauralPreferenceStore`, `LunaEngineCore` slim playback/track/load types + `LunaRoomProfile` + `LunaSubtitleLuminancePolicy`, `DiskSWRStore`, `ArtworkDiskCache`, `BlurHashDecoder`, `SideloadSafeStorage`, `ServerSessionCore`, `CatalogShelfIndexer`, `SmartTrackRuleEngine`, pure ViewModels, and playback/timeline/scrub/series policies. Zero `SwiftUI`/`UIKit`/`AVFoundation`/`CoreGraphics` dependencies. |
| **`Luna`** | `project.yml` + `Packages/LunaEngine/` + `Packages/LunaEngineCore/` | `tvOS 26.0` (`TARGETED_DEVICE_FAMILY: "3"`) | `Sources/{Core,Shared,TV}` + `Resources/Assets.xcassets`: Lampelys 10-foot `SwiftUI`/`UIKit` app shell, `NWBrowser` Bonjour discovery, `CoreGraphics`/`ImageIO` `ArtworkPipeline`, `TVDisplayCriteriaDriver` QMS display-criteria coordination, and single-instance `@MainActor LunaPlaybackEngine` (`AetherEngine 7.84.0` encapsulated via `internal import AetherEngine`). |
| **`LunaMobile`** | `project.yml` + `Packages/LunaEngine/` + `Packages/LunaEngineCore/` | `iOS 26.0` (`TARGETED_DEVICE_FAMILY: "1,2"`, iPhone + iPad) | `Sources/{Core,Shared,Mobile}` + `Resources/Assets-iOS.xcassets` + `Config/Info-iOS.plist`: Calm Nordic Cinema Lounge touch viewer (`TabView` on iPhone / `NavigationSplitView` on iPad), `mobile-oled-binaural` profile, automatic Sonos Ace (Bluetooth & USB-C) binaural detection with per-`portUID` override (*Auto / På / Av*), `.oldDeviceUnavailable` auto-pause, `X-Luna-Platform: ios` telemetry, and full-screen touch player reusing `PlayerViewModel` and `SubtitleOverlayView`. |

---

## 2. Source Domains (`Sources/` & `Packages/`)

### `Sources/Core/` — Platform-Agnostic Core, Audio Route Classification & Darwin Adapters
- **`Audio/`**: `AudioRouteClassifier` (Sonos Ace Bluetooth vs USB-C detection, headphone binaural eligibility, wireless compensation exclusion for `.usbAudio`, `AudioBinauralOverrideMode` `.auto`/`.alwaysOn`/`.alwaysOff`) and `AudioBinauralPreferenceStore` (bounded 32-entry LRU per-`portUID` persistence in `UserDefaults`).
- **`Config/`**: Bundle-ID-independent `SideloadSafeStorage` (`luna.v1.*` keys preserved untouched across updates), `DeviceHardwareCapabilities` (`clientPlatform`/`clientDeviceKind`, tvOS A19 profile & iOS Jetsam-safe `DeviceMemoryProfile`), `ComfortPreferenceModels` (`RoomProfileLockMode` preserving `mobile-oled-binaural`, `HDRSubtitlePreset`), `ServerFailoverPolicy` (`HardwareProfilePreset.mobileOledBinaural` excluded from TV `fallbackRooms`), `ServerConfiguration`, `@Observable ServerSessionCore` (`+FailoverAndSync`, `+DeviceEvents`), `ComfortPreferences` (`+DarwinAdapter`), `PlaybackPreferenceStore`, `SmartTrackRuleEngine`, `TabMemoryEvictionPolicy`, and `TabSessionContracts`.
- **`Discovery/`**: Pure-Swift `BonjourServiceParser` and `NWBrowser` `BonjourServerBrowser` (`_lunacore._tcp`).
- **`Cache/`**: `DiskSWRStore`, `ArtworkSubjectKey`, `ArtworkDiskCache`, `InflightTaskCoalescer`, `BlurHashDecoder`, `ArtworkPipeline` (`+DiskAndPermits`), and `BlurHashImageCache`.
- **`Models/`**: `CatalogShelfIndexer`, `/api/tv/v2` `Codable` DTOs (`MediaCardModels`, `HomeShelfModels`, `CatalogAndLibraryModels`, `DetailModels`, `PlaybackModels`, `PlaybackActionModels` incl. `TvPairedDeviceInfo.deviceKind`/`platform`, `PlaybackDrawerModels` `+Candidates`/`+Subtitles`, `TvDeletionModels`), `LunaByteFormatter`, `ChapterModels`, and `EpisodeTitleFormatter` (`+Parsing`).
- **`Networking/`**: `LunaCoreHTTPTransport` (`X-Luna-Platform`, `X-OS-Version`, tvOS-gated `X-tvOS-Version`, `X-Luna-Build`), `ArtworkURLResolver`, `OriginMatcher`, `LunaCoreClient+HomeCatalog` (`deviceKind` on `/pair/request`), `LunaCoreClient+LibraryDetail`, `LunaCoreClient+Playback`, `LunaCoreSessionPool`, `PlaybackResolveSocket`, and `DeviceEventSocket` (`DeviceSocketModels`).
- **`Playback/`**: `PlaybackCoreAbstractions` (`AudioBinauralPolicy`, curtain watchdog, prewarm budgets, stall counter), `PlaybackStartupAndRangePolicies`, `PlaybackFailoverPolicy`, `PlaybackSessionPolicy`, `PlaybackStopReceipt`, `PlayerOSDVisibilityPolicy`, `PlayerStartupState`, `PlayerTimelinePolicy`, `RemoteScrubMath`, `PlaybackTrickplayPolicy`, `PlaybackTrackIntent`, `SubtitleCodecClassifier`, `OriginalLanguageTrackSelector`, `PlaybackSubtitleSyncActionPolicy`, `DolbyVisionFallbackPolicy`, `EmbeddedFontNamePolicy`, `SubtitleOCRPolicy`, `SubtitleOverlayLayout`, and `SeriesFlowPolicy` / `SeriesFlowEligibility`.

### `Sources/Shared/` — Cross-Platform Design Tokens, ViewModels & Player Core
- **`DesignSystem/`**: Generated `Tokens/LunaTokens.swift` (`Typography` `>= 22 pt` tvOS + `MobileTypography` derived from `design/tokens.json` `>= 11 pt`), `LunaTheme` (incl. `calmEaseOut`), `LunaCopy` (`+ErrorsAndHardware`, `+LocalizationMaps`), `LunaGlassSurface`, `LunaSmokedBadge`, `LunaCrescentMarkView`, `LunaViewHelpers`, and `CachedArtworkView`.
- **`App/`**: `LunaNavigationBarVisibility`, `PreviewLaunchConfiguration`, `PreviewMockFixtures`, `PreviewMockCatalogFixtures`, `PreviewMockDetailAndPlayerFixtures`, `PreviewMockURLProtocol`, and `PreviewMockArtworkRenderer`.
- **`ViewModels/`**: `HomeViewModel` (`+Mutations`, `HomeRefreshPolicy`), `CatalogBrowseViewModel` (`+GenresAndNorsk`, `+Mutations`, `CustomRowContextPolicy`), `LibraryViewModel` (`+Operations`, `LibraryFilterSection`), `MediaDetailViewModel` (`+Mutations`, `+PlaybackAndFormatting`, `DetailPreResolveController`), `SourcePickerViewModel`, `PairingViewModel`, and `SearchViewModel`.
- **`Player/`**: `PlayerViewModel`, `PlayerSessionController` (`+Alternatives`, `+Failover`, `+ResolveAndSwitch`, `+SourceSwitch`, `+Teardown`), `PlayerResolvePipeline`, `PlayerColdStartLoader`, `PlayerEngineConfigurator`, `PlayerTransportProtocol`, `PlayerEnginePublishers` (`remoteSkipInterval`, `setNowPlayingCommandObserver`, iOS `.oldDeviceUnavailable` immediate pause), `PlayerAudioSessionCoordinator` (shared route mapping + `DisplayCriteriaDriving` hook), `PlayerTrackController` (`+SubtitleAndHDR`, per-`portUID` binaural override & Sonos Ace badge state), `PlayerScrubController` (`+Trickplay`), `PlayerRestoreController`, `PlayerQoSReporter` (`+Formatting`), `PlayerRemoteCommandHandler`, `PlayerNextEpisodePrewarmer`, `PlayerNowPlayingCoordinator`, `EmbeddedFontRegistry`, `SubtitleCueLabelView`, `SubtitleCueStyling`, and `SubtitleOverlayView`.

### `Sources/TV/` — tvOS 26 10-Foot App & Player Host
- **`App/`**: `LunaApp`, `MainNavigationShell`, `LunaTopBarView`, `LunaNavigationBarVisibilityModifier`.
- **`DesignSystem/`**: `LunaThemeTypography` (`>= 22 pt`), `LunaFocusStyle`, `LunaFocusHandoff`, `LunaBadges`, `LunaButtonStyles`, `LunaControls`, `LunaFilterBarControls`, `LunaFormControls`, `LunaInlineStateViews`, `LunaListRow`, `LunaPillButton`, `LunaSelectableRow`, `LunaSheetContainer`, `LunaSortPickerSheetView`, `LunaTextField`, `AmbientBackdropView`, and `Cards/` (`PosterCardView`, `BackdropCardView`).
- **`Player/`**: `PlayerAudioSessionCoordinator+TVDisplayCriteria` (`TVDisplayCriteriaDriver` QMS/60 Hz HDR criteria).
- **`Features/`**: tvOS focus-driven views under `Browse/`, `Detail/`, `Home/`, `Library/`, `Onboarding/`, `Player/` (incl. `SeriesFlowOverlays+Evaluation`), `Search/`, `Settings/`, and `Shared/`.

### `Sources/Mobile/` — iOS/iPadOS 26 Touch Viewer
- **`DesignSystem/`**: `LunaThemeTypography` (`>= 11 pt`), `MobileChrome` (`MobileAmbientBackground`, `MobileAudioRouteBadge`, `MobileFilterPill`, buttons, state views), and `MobileCardViews` (`MobilePosterCard`, `MobileContinueCard`, `MobileShelfSection`).
- **`App/`**: `LunaMobileApp` (`@main`, `.playback`/`.moviePlayback`/`.longFormVideo`) and `MobileNavigationShell` (`TabView` iPhone / `NavigationSplitView` iPad, `.fullScreenCover` player).
- **`Views/`**: `MobilePairingView`, `MobileHomeView`, `MobileBrowseView`, `MobileLibraryView`, `MobileSearchView`, `MobileDetailView`, `MobileSourcePickerSheet`, and `MobileSettingsView`.
- **`Player/`**: `MobilePlayerView`, `MobilePlayerControlsOverlay`, `MobilePlayerScrubberView`, and `MobilePlayerTrackSheet`.

### `Packages/LunaEngineCore/` & `Packages/LunaEngine/`
- **`Packages/LunaEngineCore/`**: Pure-Swift contract types (`LunaLoadConfiguration`, `LunaMediaTrackTypes`, `LunaPlaybackTypes` incl. `LunaAudioShapingState`/`LunaNowPlayingRemoteCommand`, `LunaRoomProfile`, `LunaRoomProfileResolver` preserving 7.1.4/5.1.2 object audio on binaural headphone routes & `mobile-oled-binaural`, `LunaSubtitleLuminancePolicy`).
- **`Packages/LunaEngine/`**: Pins `AetherEngine 7.84.0` behind `internal import AetherEngine` with 5 traits (`TrueHDObjectAudio`, `DTSXObjectAudio`, `DualLayerDolbyVision`, `DolbyVisionFelCurves`, `DolbyVisionStillReshaping`), supporting both `tvOS 26.0` and `iOS 26.0` (background playback grace window `#127`, `remoteSkipInterval`, `nowPlayingCommandInterceptor`, `audioShapingState`).

---

## 3. Test Architecture (`Tests/` & `Packages/LunaEngineCore/Tests/`)

| Suite Directory | Runner | Responsibility |
| :--- | :--- | :--- |
| **`Packages/LunaEngineCore/Tests/`** | `./scripts/test-core.sh --agent` (`swift test`) | 3 Linux suites (`<= 700 LOC`): `LunaEngineCoreTypesTests`, `LunaRoomProfileTests`, `LunaSubtitleLuminanceTests`. |
| **`Tests/LunaCoreTests/`** | `./scripts/test-core.sh --agent` (`swift test` in `swift:6.2`) | 17 canonical suites + `LunaCoreTestSupport.swift` (`<= 700 LOC`): `AudioRouteAndBinauralTests`, `CatalogAndLibraryViewModelsTests`, `DetailAndSourcePickerViewModelsTests`, `DeviceSyncAndHandoffTests`, `DiskSWRAndArtworkCacheTests`, `EpisodeAndChapterModelsTests`, `HomeAndShelfViewModelsTests`, `LunaCoreClientAndTransportTests`, `ModelDecodingAndContractsTests`, `PlaybackDiagnosticsAndSubtitlePoliciesTests`, `PlaybackTimelineAndScrubTests`, `PlaybackTrackAndLanguageTests`, `PreviewFixturesAndRoutesTests`, `SearchAndPairingViewModelsTests`, `SeriesFlowAndCurtainPolicyTests`, `SideloadStorageAndSessionTests`, `SourcePickerAndPreResolveTests`. |
| **`Tests/LunaTests/`** | `xcodebuild test -scheme Luna` (`build-tvos.yml`) | 12 canonical tvOS suites + `PlayerTestDoubles.swift` & `ColorAssertionSupport.swift` (`<= 700 LOC`): `ArtworkPipelineAndThemeTests`, `BonjourServerBrowserTests`, `DesignSystemControlsTests`, `DetailAndSheetsViewsTests`, `HomeAndBrowseViewsTests`, `NavigationAndSettingsViewsTests`, `PlayerFocusAndHandoffTests`, `PlayerLifecycleAndRestoreTests`, `PlayerQuickPanelAndSwitchTests`, `PlayerSeriesAndQoSTests`, `PlayerTimelineAndTrackSyncTests`, `PreviewRenderingAndLaunchTests`. |
| **`Tests/LunaMobileTests/`** | `xcodebuild test -scheme LunaMobile` (`build-ios.yml`) | 1 canonical iOS suite (`<= 700 LOC`): `MobileShellAndAudioRouteTests` (`@testable import LunaMobile`). |

---

## 4. Guardrails, Sandbox & CI Workflows

- **`./ops/bin/luna-check --agent`**: Static gate enforcing `0755`/`0644`, `<= 700 LOC`, sideload safety, `>= 22 pt` tvOS & `>= 11 pt` mobile typography floors, platform-scoped API traps, public-repo hygiene, `Localizable.xcstrings` & `VERSION` parity, test naming hygiene, and `ops/bin/luna-design-tokens --check`.
- **`ci/asc_sync_profile.py`**: Supports `--platform {tvos,ios}` (`TVOS_APP_STORE`/`IOS_APP_STORE`) and `--target {Luna,LunaMobile}` under shared bundle ID `local.lunacore.luna`.
- **`.github/workflows/build-tvos.yml`** / **`build-ios.yml`**: Path-scoped PR & manual Simulator XCTest CI (`LunaTests` / `LunaMobileTests`).
- **`.github/workflows/testflight.yml`** / **`testflight-ios.yml`**: Path-scoped `main` TestFlight uploads sharing `concurrency.group: xcode-27-testflight-upload` (`cancel-in-progress: false`).
- **`.github/workflows/tvos-vision.yml`**: Rapid tvOS Simulator screenshot capture pipeline.
