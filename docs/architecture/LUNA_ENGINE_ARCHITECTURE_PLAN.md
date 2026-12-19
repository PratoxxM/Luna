# Arkitektur- og gjennomføringsplan: `Packages/LunaEngineCore` & `Packages/LunaEngine`

> **Versjons- og miljøavklaring**
> 1. **Faktisk pinnet versjon er `7.83.0`, ikke `7.82.0`:** `Packages/AetherBridge/Package.swift`, `Packages/AetherBridge/Sources/AetherBridge/Exports.swift` og `docs/aether-engine-api.md` pinner `AetherEngine` `exact: "7.83.0"` med 5 traits (`TrueHDObjectAudio`, `DTSXObjectAudio`, `DualLayerDolbyVision`, `DolbyVisionFelCurves`, `DolbyVisionStillReshaping`).
> 2. **Verifisert public API uten lokal DerivedData:** På Linux-verten finnes det ingen utpakket `.build`/`.swiftinterface`. Signaturer og begrensninger i Del B er verifisert direkte mot `AetherEngine 7.83.0` og `docs/aether-engine-api.md`.
> 3. **Innebygde `7.83.0`-optimaliseringer:** `AetherEngine 7.83.0` inkluderer `sourceTailPrefetchBytes`, `boundsResumedHeadFetch`, in-flight prewarm-adopsjon og tidlig MKV `Cues`-oppslag, noe som direkte påvirker Go/No-Go-porten for Fase 3 (`LunaIOReader`).

---

## Del A — Nåsituasjon og koblingsflate

### 1. `Packages/AetherBridge/`, `project.yml`, rot-`Package.swift` og `luna-check`

- `Packages/AetherBridge/Package.swift` (37 LOC) pinner `AetherEngine` `7.83.0` (`.tvOS(.v26)`) med de 5 valgfrie traitene.
- `Packages/AetherBridge/Sources/AetherBridge/Exports.swift` (5 LOC) inneholder kun:
  ```swift
  @_exported import AetherEngine

  public enum AetherBridgeInfo {
      public static let pinnedAetherEngineVersion = "7.83.0"
  }
  ```
  Det finnes ingen kapsling i utgangspunktet: `@_exported import AetherEngine` lekker hele `AetherEngine`-modulen direkte til alle filer som importerer `AetherBridge`.
- `project.yml` deklarerer lokal pakke `AetherBridge: path: Packages/AetherBridge` og lenker den til app-targetet `Luna` (og transitivt til `LunaTests` via `TEST_HOST`).
- Rot-`Package.swift` (`LunaCore`, Linux Swift `6.2`) ekskluderer `Sources/Features/Player` samt Darwin-adaptere, og har `#if canImport(AetherBridge)`-vakter i tre delte kjernefiler.
- `ops/bin/luna-check` håndhever:
  - **Gate 5 (`CLOCK_LEAF_ISOLATION`):** Begrenser observasjon av `PlaybackClock`/`clock.$` og `.$liveTelemetry` til godkjente leaf-filer.
  - **Gate 6 (`AETHER_VERSION_PARITY`):** Sjekker `Packages/AetherBridge/Package.swift`, `Exports.swift`, `docs/aether-engine-api.md` og `README.md`.
  - **Linux-renhetsvakt:** Blokkerer ubeskyttet `import AetherBridge` / `import AetherEngine` i Linux-kompilerte kilder og i `Tests/LunaCoreTests/`.

### 2. Komplett oversikt over koblingsflaten (57 filer utenfor `Packages/AetherBridge`)

Totalt **57 filer** utenfor `Packages/AetherBridge` importerer `AetherBridge` (**47** i `Sources/`, **10** i `Tests/LunaTests/`). Ingen filer skriver `import AetherEngine` direkte før migreringen.

#### A. App, Core, Detail og Settings (12 filer — migreres i Fase 1A)

| Lag | Fil | Direkte Aether-typer / API-kall |
| :--- | :--- | :--- |
| **App** | `Sources/App/LunaApp.swift` | `AetherEngine()`, `prewarmDualLayerDolbyVision()`, `discardPrewarmedSources()`, `discardRetainedSessionCache()`, subtitle-vindu & audio-session-flagg |
| **App** | `Sources/App/MainNavigationShell.swift` | `AetherEngine` (videresendt), `AetherEngine.displayCapabilities` |
| **Core (Darwin)** | `Sources/Core/Config/ComfortPreferences+DarwinAdapter.swift` | `VideoFormat`, `VideoDynamicRangeState`, `UpscaleScaler`, `AudioShaping` |
| **Core (Darwin)** | `Sources/Core/Config/ServerConfiguration.swift` | `EngineLog`, `EngineTLS.serverTrustEvaluator`, `AetherEngine.displayCapabilities`, `discardPrewarmedSources`/`discardRetainedSessionCache` |
| **Core (delt `#if`)** | `Sources/Core/Models/ChapterModels.swift` | `ChapterInfo` (`#if canImport(AetherBridge)`) |
| **Core (delt `#if`)** | `Sources/Core/Playback/PlaybackTrackIntent.swift` | `TrackInfo` (`#if canImport(AetherBridge)`) |
| **Core (delt `#if`)** | `Sources/Core/Playback/PlayerOSDVisibilityPolicy.swift` | `PlaybackPhase` (`#if canImport(AetherBridge)`) |
| **Detail** | `Sources/Features/Detail/MediaDetailView.swift` | `EngineLog`, `AetherEngine.isPrewarmed(url:)`, `AetherEngine.prewarm(...)` via `DetailStreamPrewarming` |
| **Detail** | `Sources/Features/Detail/DetailDeleteSheetView.swift` | `AetherEngine.discardRetainedSessionCache()` |
| **Settings** | `Sources/Features/Settings/SettingsView.swift` | `AetherEngine.displayCapabilities`, `DisplayCapabilities` |
| **Settings** | `Sources/Features/Settings/SettingsComfortSectionView.swift` | `DisplayCapabilities` |
| **Settings** | `Sources/Features/Settings/SettingsServerDiagnosticsSectionView.swift` | `AetherEngine.version`, `AetherEngine.displayCapabilities`, `discardPrewarmedSources`/`discardRetainedSessionCache` |

*(Merknad: `Sources/Features/Detail/DetailPreResolveController.swift` er allerede avkoblet via `DetailStreamPrewarming` og importerer ikke `AetherBridge`.)*

#### B. `Sources/Features/Player/` (35 av 44 filer — migreres i Fase 1B)

- **Transport, konfigurasjon og publisher-bro (4):**
  - `PlayerTransportProtocol.swift`
  - `PlayerEngineConfigurator.swift`
  - `PlayerEnginePublishers.swift`
  - `PlayerColdStartLoader.swift`
- **Spillerkontrollere og livssyklus (12):**
  - `PlayerViewModel.swift`
  - `PlayerSessionController.swift`, `PlayerSessionController+ResolveAndSwitch.swift`, `PlayerSessionController+SourceSwitch.swift`, `PlayerSessionController+Failover.swift`, `PlayerSessionController+Teardown.swift`
  - `PlayerTrackController.swift`, `PlayerTrackController+SubtitleAndHDR.swift`
  - `PlayerScrubController.swift`, `PlayerRestoreController.swift`, `PlayerResolvePipeline.swift`, `PlayerRemoteCommandHandler.swift`
- **Koordinatorer, prewarm, QoS og fonter (7):**
  - `PlayerAudioSessionCoordinator.swift`, `PlayerNowPlayingCoordinator.swift`, `PlayerNextEpisodePrewarmer.swift`
  - `PlayerQoSReporter.swift`, `PlayerQoSReporter+Formatting.swift`
  - `EmbeddedFontRegistry.swift`, `PlayerOSDCoordinator.swift`
- **Visninger og leaf-overlegg (12):**
  - `PlayerContainerView.swift`, `SubtitleOverlayView.swift`, `SubtitleCueStyling.swift`, `NerdHUDView.swift`
  - `PlayerBottomBarView.swift`, `PlayerTimelineScrubberView.swift`, `ScrubPreviewBubbleView.swift`, `SeriesFlowOverlays.swift`
  - `PlayerContainerOverlayHelpers.swift`, `PlayerQuickPanelView.swift`, `PlayerQuickPanelSections.swift`, `PlayerQuickPanelTrackSections.swift`

#### C. `Tests/LunaTests/` (10 filer — migreres i Fase 1B)

- `ArtworkPipelineAndThemeTests.swift`, `DesignSystemControlsTests.swift`, `NavigationAndSettingsViewsTests.swift`
- `PlayerFocusAndHandoffTests.swift`, `PlayerLifecycleAndRestoreTests.swift`, `PlayerQuickPanelAndSwitchTests.swift`
- `PlayerSeriesAndQoSTests.swift`, `PlayerTestDoubles.swift`, `PlayerTimelineAndTrackSyncTests.swift`, `PreviewRenderingAndLaunchTests.swift`

### 3. Hvor tett spillerkontrollerne er bundet i dag

1. **`PlayerTransportControlling` lekker rå Aether-typer:** Protokollen i `PlayerTransportProtocol.swift` refererer direkte til `PlaybackState`, `PlaybackPhase`, `LoadOptions`, `AudioShaping` og `AetherStillView`.
2. **Omkjøring av `transport`:** `PlayerViewModel`, `PlayerSessionController`, `PlayerTrackController`, `PlayerScrubController`, `PlayerColdStartLoader`, `PlayerNowPlayingCoordinator`, `PlayerAudioSessionCoordinator` og 5 leaf-views holder direkte `let engine: AetherEngine`-referanser.
3. **Sterkt fundament:** Rene politikk- og tilstandsmaskiner (`PlaybackFailoverPolicy`, `PlaybackCurtainWatchdog`, `ColdStartLoadPolicy`, `DolbyVisionFallbackPolicy`, `SubtitleOverlayLayout`, `SubtitleCueIndex`, `ComfortPreferenceModels`, `DeviceMemoryProfile`) ligger allerede plattformuavhengig i `Sources/Core/`.

---

## Del B — Faktisk mulighetsrom i `AetherEngine` (`7.83.0`)

### 1. Custom nettverkstransport / `IOReader`

`AetherEngine` eksponerer custom byte-source via `MediaSource.custom`:

```swift
public enum MediaSource: Sendable {
    case url(URL)
    case custom(IOReader, formatHint: String? = nil)
}

public protocol IOReader: AnyObject, Sendable {
    func read(_ buffer: UnsafeMutablePointer<UInt8>?, size: Int32) -> Int32
    func seek(offset: Int64, whence: Int32) -> Int64
    func close()
    func cancel()
    func makeIndependentReader() -> IOReader?
    var discImageProbeEnabled: Bool { get } // MÅ være false for HTTP/Debrid
}
```

- **Vilkårlig `seek`:** `CustomIOReaderBridge` oppretter en `AVIOContext` med **256 KiB** intern buffer og sender `SEEK_SET` (`0`), `SEEK_CUR` (`1`), `SEEK_END` (`2`) samt `AVSEEK_SIZE` (`65536`). `discImageProbeEnabled` må være `false` for å unngå ISO/UDF-signaturlesinger over HTTP.
- **Tråd- og blokkeringskrav:** `read` og `seek` er synkrone C-callbacks på FFmpegs demux-/pumpetråd (aldri `MainActor` eller Swift cooperative thread pool). Hvert kall pakkes i `autoreleasepool` (`AE#445`). `cancel()` kalles fra en annen tråd/actor og må umiddelbart vekke en blokkert `read`/`seek` via `NSCondition` uten race.
- **Livssyklus:** `close()` kalles én gang ved endelig teardown. `cancel()` på en reloadbar `IOReader` må kun avbryte pågående venting (`unblock only`), ikke invalidere instansen permanent — interne reopens starter med `seek(0, SEEK_SET)`.

### 2. Undertekster (`SubtitleCue`, tekst vs. PGS-bitmaps og Lampelys HDR-demping)

- **Eksponering:** Alle overleggsundertekster publiseres i `@Published subtitleCues: [SubtitleCue]` synkronisert mot `engine.clock.$sourceTime`: `.text(String)`, `.richText([SubtitleTextRun])` og `.image(SubtitleImage)` (med valgfri Vision OCR `recognizedText`).
- **PGS-fargerom:** `SubtitleImage.cgImage` leveres alltid som 8-bit premultiplied RGBA i `CGColorSpace.sRGB` (BT.2100 PQ-paletter konverteres internt av `PQSubtitlePalette` mot 203 nits grafikk-hvit).
- **Ingen bildepipeline-påvirkning:** `SubtitleFrameCompositor` brukes kun ved system-PiP. På fullskjerm tvOS rendres undertekster i vertens overleggslag over `AetherPlayerSurface`:
  1. **Tekst/`richText`:** To-pass CoreText i `SubtitleCueLabelView` (sort outline + `NSShadow` bak 100 % opak varm Lampelys-fyll).
  2. **PGS/DVB-bitmaps:** GPU-basert `.colorMultiply(tint)` uten CPU-pikselkopiering.

### 3. Dynamisk område, Dolby Vision og `7.83.0`-bufferspaker

- **Dynamisk område & DV:** `displayCapabilities`, `$dynamicRangeState` (`.confirmed`/`.unconfirmedSent`), `$videoFormat`, `$sourceDVProfile`, `$dolbyVisionConversion` og `$dolbyVisionFoldState`.
- **DV/HDR10+-spaker:** `preferDualLayerDolbyVision`, `foldsDolbyVisionFEL`, `dolbyVisionHandling` (`.automatic`, `.baseLayerOnly`, `.baseLayerOnlyForProfile7` fra `AE#1157`), `preferHDR10PlusOverForcedDolbyVision`, `hdr10PlusHandling`.
- **Bufferspaker i `7.83.0`:**
  - Eksisterende: `forwardBufferSegments`, `sessionCacheByteBudget`, `sessionCacheFreeReserveBytes`, `progressiveSegmentDelivery`, `maxConcurrentSourceRequests`, `sourceOpenPolicy`.
  - Nye spaker i `7.83.0`: `sessionCacheHardLimitBytes`, **`sourceTailPrefetchBytes = 1_048_576` (1 MiB)** (dekker MKV `Cues`-indeksen også på 3–4 timers 4K-remuxer i én rundtur), og **`boundsResumedHeadFetch = true`** (avgrenser head-fetch til 4 MB ved resume for HTTP/1.1-gjenbruk ved første seek).

### 4. Verifiserte begrensninger og fallgruver i `AetherEngine 7.83.0`

| # | Fallgruve i `7.83.0` | Konsekvens | Mottiltak |
| :--- | :--- | :--- | :--- |
| **1** | `reloadAtCurrentPosition` nekter ruteendringer på `.custom(IOReader)` | Endring av DV-rute, oppskalering eller `untaggedVideoColor` kaster `sessionNotReloadable` | Kontrollerert `stop(resetDisplayCriteria: false)` + ny `load(source: .custom(...))` med `holdOutgoingPicture()` |
| **2** | `SourceTransferCounting` er `internal` | `LiveTelemetry.networkThroughputMbps` og byte-teller blir `0` for custom IO | Egen `LunaTransportMetrics` flettet inn i `LunaTelemetrySnapshot` |
| **3** | Custom IO ignorerer `retainsSessionCacheAfterStop` og `AetherEngine.prewarm(url:)` | Eksisterende prewarm adopteres ikke av `.custom(IOReader)` | Egen `LunaPrewarmPool` (hode + 1 MiB hale) kun dersom Fase 3 får Go |
| **4** | `makeIndependentReader()` kreves for lokale scrub-stills | `nil` deaktiverer `scrubThumbnail` / `showScrubPreview` i stillhet | `LunaSideIOReader` med delt immutable hode/hale-cache og egne range-oppslag |
| **5** | `AVIOReader` i `7.83.0` er allerede kraftig | En naiv Swift-ringbuffer kan bli treigere enn innebygd `AVIOReader` på 80–120 Mbps 4K-remuxer | Fase 3 er en eksplisitt Go/No-Go-port bak fysiske A/B-målinger |
| **6** | Linux SwiftPM vs. tvOS XCFrameworks | Rot-`Package.swift` kan ikke importere en pakke som avhenger av `AetherEngine` | To lokale pakker: `Packages/LunaEngineCore` (ren Swift 6.2) + `Packages/LunaEngine` (tvOS 26.0) |

---

## Del C — Gjennomføringsplan i isolerte faser

### Overordnet to-pakke-arkitektur og slanke domene-typer

```text
Packages/LunaEngineCore/          ← Ren Swift 6.2 (kun Foundation — ZERO Apple-SDK / ZERO CoreGraphics)
                                    Egne enhetstester i Packages/LunaEngineCore/Tests/LunaEngineCoreTests/
  ├── LunaPlaybackTypes.swift     (slanke typer: kun felter og enum-caser Luna konsumerer)
  ├── LunaMediaTrackTypes.swift   (LunaTrackInfo uten assHeader, skalar Double-plassering/OCR)
  ├── LunaLoadConfiguration.swift (inkl. .baseLayerOnlyForProfile7, tail-prefetch & resume-bounds)
  ├── LunaRoomProfile.swift       (Fase 2: datadrevet policy med .stua & .kjellerstua presets)
  ├── LunaSubtitleLuminance.swift (Fase 2: rom- og DR-kalibrerte Lampelys-kurver)
  └── LunaByteRingBuffer.swift    (Fase 3, kun ved Go: ringbuffer + range-reconnect-policy)

Packages/LunaEngine/              ← tvOS 26.0, pinner AetherEngine 7.83.0 (5 traits)
                                    @_exported import LunaEngineCore
                                    internal import AetherEngine (etter Fase 1B: null lekkasje)
  ├── LunaEngineInfo.swift        (pinnedAetherEngineVersion = "7.83.0", LunaEngineSecurity)
  ├── LunaPrewarmService.swift    (prewarm, shader warmup, cache-rydding)
  ├── LunaSubtitleTypes.swift     (CoreGraphics/CGImage: LunaSubtitleImage & LunaSubtitleCue)
  ├── LunaTypeMappers.swift       (intern oversettelse AetherEngine ↔ LunaEngineCore)
  ├── LunaLoadOptionsBuilder.swift
  ├── LunaPlaybackClock.swift     (isolert leaf ObservableObject)
  ├── LunaEngineDiagnostics.swift (isolert 1 Hz leaf ObservableObject)
  ├── LunaPlayerSurfaces.swift    (LunaPlayerSurface, LunaStillView, LunaScrubPreviewView)
  ├── LunaPlaybackEngine.swift    (eier én @MainActor AetherEngine-instans)
  ├── LunaPhase1ABridge.swift     (midlertidig 1A-bro — SLETTES i Fase 1B)
  └── Transport/                  (Fase 3, kun ved Go: LunaIOReader, LunaHTTPRangeTransport, LunaPrewarmPool)
```

**Prinsipp for slanke domene-typer i `LunaEngineCore`:**
- Eksponer **kun** felter og enum-caser Luna faktisk konsumerer — ingen blind 1:1-speiling av ubrukte Aether-felter:
  - `LunaDolbyVisionFoldState` uten ubrukte associated payloads (`.notBuilt`, `.notApplicable`, `.off`, `.active`, `.paused`, `.failed`).
  - `LunaTelemetrySnapshot` med 9 felter (med `Int64? readerWindowAheadBytes`) i stedet for 24-felts `LiveTelemetry`.
  - `LunaSessionCacheSnapshot` med 2 felter (`isActive`, `currentForwardBytes: Int64`) i stedet for 22-felts `SessionCacheStatus`.
  - `LunaStartupProgress` med `fraction` og `isComplete`.
  - `LunaTrackInfo` uten ubrukt `assHeader`.
  - `LunaObjectAudioActivity` uten ubrukt `heightChannels`.
  - `LunaUpscaleStatus` med `Int`-dimensjoner og `usesEWA: Bool`.
  - Skalar `Double`-geometri i `LunaSubtitleTextPlacement` (`normalizedY`) og `LunaSubtitleRecognizedLine` (`minX`, `minY`, `width`, `height`).
- Alt som bruker `CoreGraphics` / `CGImage` (`LunaSubtitleImage`, `LunaSubtitleCue`, `LunaPlayerSurface`, `LunaStillView`, `LunaScrubPreviewView`) holdes strengt inne i tvOS-pakken `Packages/LunaEngine`, slik at Linux `swift:6.2`-bygget forblir 100 % rent.

---

### Fase 1A — Nye pakker + migrering av 12 kjerne-/app-/detail-/settings-filer *(denne økten)*

**Mål:** Opprette `Packages/LunaEngineCore` (med egne Linux-enhetstester) og `Packages/LunaEngine`, koble dem inn i rot-`Package.swift` og `project.yml` parallelt med `AetherBridge`, og migrere de 12 filene i `App`, `Core`, `Detail` og `Settings` (fjerne `#if canImport(AetherBridge)` i `Core`) **uten** å røre `Sources/Features/Player/` eller `Tests/LunaTests/`.

**Enkelt-instans-garanti i overgangen 1A → 1B:**
- `LunaApp` eier nøyaktig **én** `LunaPlaybackEngine`-instans (som igjen eier én `@MainActor AetherEngine` konfigurert med alle 7 vertsinvarianter).
- `MainNavigationShell` tar primært `playbackEngine: LunaPlaybackEngine` og sender `playbackEngine.legacyAetherEngine` videre til urørt `PlayerContainerView` / `PlayerAudioSessionCoordinator` via den isolerte `LunaPhase1ABridge.swift`.
- Urørte `Tests/LunaTests/`-kall til `MainNavigationShell(engine:)` pakker eksisterende instans inn via `LunaPlaybackEngine(wrappingLegacyAetherEngine:)` uten å allokere noen ny `AetherEngine`.

#### Opprettede filer (Fase 1A)
- `Packages/LunaEngineCore/Package.swift`
- `Packages/LunaEngineCore/Sources/LunaEngineCore/{LunaPlaybackTypes,LunaMediaTrackTypes,LunaLoadConfiguration}.swift`
- `Packages/LunaEngineCore/Tests/LunaEngineCoreTests/LunaEngineCoreTypesTests.swift`
- `Packages/LunaEngine/Package.swift`
- `Packages/LunaEngine/Sources/LunaEngine/{LunaEngineInfo,LunaPrewarmService,LunaSubtitleTypes,LunaTypeMappers,LunaLoadOptionsBuilder,LunaPlaybackClock,LunaEngineDiagnostics,LunaPlayerSurfaces,LunaPlaybackEngine,LunaPhase1ABridge}.swift`

#### Endrede filer (Fase 1A)
- `Package.swift`, `project.yml`, `scripts/test-core.sh`, `.github/workflows/build-tvos.yml`, `.github/workflows/tvos-vision.yml`
- De 12 filene i `Sources/`: `ChapterModels.swift`, `PlaybackTrackIntent.swift`, `PlayerOSDVisibilityPolicy.swift`, `ComfortPreferences+DarwinAdapter.swift`, `ServerConfiguration.swift`, `LunaApp.swift`, `MainNavigationShell.swift`, `DetailDeleteSheetView.swift`, `MediaDetailView.swift`, `SettingsView.swift`, `SettingsComfortSectionView.swift`, `SettingsServerDiagnosticsSectionView.swift`
- Nye Linux-adaptertester i eksisterende kanoniske suiter: `Tests/LunaCoreTests/{EpisodeAndChapterModelsTests,PlaybackTrackAndLanguageTests,SeriesFlowAndCurtainPolicyTests}.swift`

#### Urørt i Fase 1A
- `Sources/Features/Player/` (35 importerende filer), `Tests/LunaTests/` (10 filer), `Packages/AetherBridge/`, `ops/bin/luna-check`.

#### Verifikasjon før Fase 1B
1. `./ops/bin/luna-check --agent` grønn (`gates=6/6`, alle filer `<= 700 LOC`, `0644`/`0755`).
2. `./scripts/test-core.sh --agent` grønn (kjører både `LunaEngineCoreTests` og `LunaCoreTests` i Linux `swift:6.2`).
3. `swift package --package-path Packages/LunaEngine dump-package` og `swiftc -parse` på alle endrede/nye tvOS-filer i `swift:6.2`.
4. CI `build-tvos.yml` (`test-tvos` + `build-ipa`) grønn før Fase 1B starter.

---

### Fase 1B — Full kapsling av Player & Tester + Gate 7 (`NO_AETHER_LEAK`)

**Mål:** Fullføre isolasjonen ved å migrere de gjenværende 45 filene, fjerne `Packages/AetherBridge/` og all midlertidig 1A-brokode, og låse arkitekturen i `ops/bin/luna-check`. **Null endring i avspillingsoppførsel.**

#### Omfang
- Migrer de 35 filene i `Sources/Features/Player/` (`PlayerTransportControlling` bruker utelukkende `Luna*`-typer; `AetherEngineTransport` erstattes av `LunaEngineTransport`).
- Migrer de 10 filene i `Tests/LunaTests/` (`PlayerTestDoubles.swift`, `PreviewRenderingAndLaunchTests.swift` m.fl. importerer `LunaEngine` og sjekker `LunaEngineInfo.pinnedAetherEngineVersion`).
- **Fjern:** `Packages/AetherBridge/`, `Packages/LunaEngine/Sources/LunaEngine/LunaPhase1ABridge.swift`, `LegacyAether*`-overloads i `ComfortPreferences+DarwinAdapter.swift`, `LunaApp.makeSharedEngine()` og `MainNavigationShell.init(engine:)`.
- Fjern `AetherBridge` fra `project.yml` og CI cache-nøkler.
- Bytt `import AetherEngine` til `internal import AetherEngine` i hele `Packages/LunaEngine/`.
- **Oppdater `ops/bin/luna-check`:**
  - **Gate 5 (`CLOCK_LEAF_ISOLATION`):** Dekk både `LunaPlaybackClock` og `LunaEngineDiagnostics`.
  - **Gate 6 (`AETHER_VERSION_PARITY`):** Pek til `Packages/LunaEngine/Package.swift` og `LunaEngineInfo.swift`.
  - **Ny Gate 7 (`NO_AETHER_LEAK`):** Blokker `import AetherEngine`, `@_exported import AetherEngine` og `AetherBridge` overalt utenfor `Packages/LunaEngine/`.
- Oppdater `docs/aether-engine-api.md`, `docs/architecture/CODEBASE_MODULE_MAP.md` og `AGENTS.md`.

#### Risiko & Verifikasjon (Fase 1B)
- **Risiko:** Dobbel Combine-viderekobling på 10 Hz `clock` eller 1 Hz `diagnostics` må ikke trigge `@Observable`-invalidering i `PlayerViewModel`/`PlayerContainerView`. Bevar `LunaPlaybackClock` og `LunaEngineDiagnostics` som egne leaf-`ObservableObject`.
- **Verifikasjon:** `./ops/bin/luna-check --agent` (`gates=7/7`), `./scripts/test-core.sh --agent`, CI `build-tvos.yml` (`test-tvos` + `build-ipa`) og 6-skjerms `tvos-vision.yml` uten visuell regresjon i `player-osd` eller `settings`.

---

### Fase 2 — Datadrevne romprofiler (`LunaRoomProfile`) og HDR-undertekster

**Mål:** Samle spredt rom-, DV/HDR10+-, lyd- og bufferpolitikk inn i én datadrevet `LunaRoomProfile`, aktivere `7.83.0`-spakene (`DolbyVisionHandling.baseLayerOnlyForProfile7`, `sourceTailPrefetchBytes = 1_048_576`, `boundsResumedHeadFetch = true`), og levere enhetlig rom- og DR-kalibrert Lampelys HDR-luminansdemping for tekst, `richText` og PGS.

#### Designprinsipper (datadrevet, uten spredte `switch roomKind`)
- `Packages/LunaEngineCore/Sources/LunaEngineCore/LunaRoomProfile.swift`:
  - `LunaRoomProfile` styrer oppførsel via eksplisitte policy-felter: `videoPolicy`, `audioPolicy`, `bufferPolicy` og `subtitleLuminanceCurve`.
  - **`.stua`** og **`.kjellerstua`** (samt `.standard`) deklareres som statiske **presets** — motorkode og `LunaLoadOptionsBuilder` leser alltid feltene direkte uten spredte `switch roomKind`-forgreninger.
  - **`videoPolicy`:**
    - Preset `.stua`: `dolbyVisionHandling = .baseLayerOnly`, `preferDualLayerDolbyVision = false`, `foldsDolbyVisionFEL = false`, `preferHDR10PlusOverForcedDolbyVision = true`, `hdr10PlusHandling = .keep`.
    - Preset `.kjellerstua`: `dolbyVisionHandling = .automatic` (og `.baseLayerOnlyForProfile7` ved HDR10-baselag-overstyring eller FEL-fallback slik at DV P8.1/P5 bevares), `preferDualLayerDolbyVision = true`, `foldsDolbyVisionFEL = true`, `preferHDR10PlusOverForcedDolbyVision = false`.
  - **`audioPolicy`:** Standard layout (`5.1.2` / `7.1.4` / `2.0`), objektlydmodus, binaural og Atmos-bevaring (`maxChannels == nil && !binaural`).
  - **`bufferPolicy`:** `forwardBufferSegments`, `sessionCacheByteBudget`, `sessionCacheHardLimitBytes`, `maxConcurrentSourceRequests`, **`sourceTailPrefetchBytes = 1_048_576` (1 MiB)** (dekker MKV `Cues` også på 3–4 timers 4K-remuxer), **`boundsResumedHeadFetch = true`** (4 MB head-fetch ved resume), og `LunaSourceOpenPolicy`-tidsfrister.
  - **`LunaRoomProfileResolver.resolve(...)`:** Deterministisk, Linux-testbar funksjon fra `(roomLock, displayCapabilities, hdmiAudioCapabilities, serverSessionProfile, overrides, memoryProfile, availableMemoryBytes)` → `LunaRoomProfile`.
- `Packages/LunaEngineCore/Sources/LunaEngineCore/LunaSubtitleLuminancePolicy.swift`:
  - Separate, kalibrerte RGB-multiplikatorer for plain text fill, `richText`, CoreText outline/shadow og PGS `.colorMultiply`, med rom-differensiert kurve og nedre luminansgulv for eldre, dimme Blu-ray PGS-paletter.
- `Packages/LunaEngine/Sources/LunaEngine/LunaSubtitlePresentation.swift`:
  - SwiftUI/UIKit-hjelpere som eksponerer `fillColor`, `bitmapMultiplyColor` og `outlineStyle`.

#### Endrede filer (Fase 2)
- `PlayerEngineConfigurator.swift` (delegerer til `LunaRoomProfileResolver.resolve(...)` → `LunaLoadConfiguration`), `ComfortPreferences+DarwinAdapter.swift`, `SubtitleOverlayView.swift` & `SubtitleCueStyling.swift` (inkl. romprofil-hash i `StyledCueCacheKey`), `PlayerTrackController+SubtitleAndHDR.swift` (`.baseLayerOnlyForProfile7` i `Kjellerstua`), `SettingsComfortSectionView.swift` & `SettingsSubtitlePreviewStripView.swift`.
- Alle eksisterende `"luna.v1.*"`-nøkler i `SideloadSafeStorage.swift` bevares urørt.

#### Verifikasjon & A/B-baseline før Fase 3
1. `./ops/bin/luna-check --agent` og `./scripts/test-core.sh --agent` (fulle matrisetester for `.stua` vs. `.kjellerstua`, transient tvOS `DisplayCapabilities == false`, og SDR/HDR10/DV tekst+PGS).
2. CI `build-tvos.yml` + `tvos-vision.yml` (`inputs.screens: player-osd,player-subtitles,settings`).
3. **Fysisk A/B-baseline på Apple TV (`Stua` + `Kjellerstua`):** Mål kald oppstartstid, resume-tid, spolingstid (±30 s / ±10 min) og CDN-/Debrid-stabilitet med `AetherEngine 7.83.0` `.url` + `sourceTailPrefetchBytes = 1_048_576` (1 MiB) + `boundsResumedHeadFetch = true`.

---

### Fase 3 — `LunaIOReader` og byte pre-warming *(eksplisitt Go/No-Go-port)*

> **Betinget fase — kun Go ved dokumentert behov etter Fase 2.**
> Fase 3 **bygges IKKE** automatisk. Beslutningen tas utelukkende etter fysiske A/B-målinger på Apple TV i `Stua` og `Kjellerstua` etter Fase 2:
> - **Go:** Kun dersom `AetherEngine 7.83.0` `.url` med `sourceTailPrefetchBytes = 1_048_576` (1 MiB) og `boundsResumedHeadFetch = true` fortsatt viser målbar oppstarts-, resume- eller spolingstreghet **eller** gjentatt Debrid/CDN-ustabilitet i praksis.
> - **No-Go:** Dersom `7.83.0` `.url` med Fase 2-innstillingene møter ønsket respons og stabilitet, lukkes initiativet etter Fase 2 og vi unngår unødig transportkompleksitet og Jetsam-risiko.

#### Teknisk design (aktiveres kun ved Go, bak `useCustomIOReader = false` default)
- **`Packages/LunaEngineCore/Sources/LunaEngineCore/`:**
  - `LunaByteRingBuffer.swift`: sammenhengende ringbuffer + pinnet hode- og **1 MiB** hale-cache (MKV-header, `SeekHead`, `Cues` og MP4 `moov` evikteres aldri), Jetsam-kvote mot `availableMemoryBytes()`.
  - `LunaRangeReconnectPolicy.swift`: retry/backoff ved `429`/`503`/`509`/drop, `Content-Range`-validering og terskel for gjenbruk vs. ny `Range`-forespørsel ved kort framover-seek.
- **`Packages/LunaEngine/Sources/LunaEngine/Transport/`:**
  - `LunaHTTPRangeTransport.swift`: persistent `URLSession`-strøm med LAN TLS-evaluator via `LunaEngineSecurity` og `EngineLog`-redaksjon.
  - `LunaPrewarmPool.swift`: hode + 1 MiB hale prewarm i RAM med in-flight adopsjon og eksplisitte `bytes=start-end`-ranges (unngår suffiks-range-feil).
  - `LunaIOReader.swift`: synkrone C-callbacks på FFmpeg-pthread med `NSCondition`, ikke-destruktiv `cancel()`, `discImageProbeEnabled = false`, `makeIndependentReader()` (`LunaSideIOReader`) og `LunaTransportMetrics`.
- **Integrasjon ved Go:** Feature-flagg `"luna.v1.use_custom_io_reader"` (default `false`), kontrollert reload-fallback for DV/oppskalering på `.custom`, ruting i `LunaPrewarmService`, og transportmodus (`AVIO` vs. `LunaIO`) + målt Mbps/fyllgrad i `NerdHUDView`.
- **Risiko:** Høy (deadlock ved `cancel()`/`read()`-race, Jetsam på 4K DV P7 FEL + 80–120 Mbps remux, Debrid/CDN rate-limits). Krever stresstest med samtidige `read`/`seek`/`cancel`-sykluser og fysisk A/B-måling som faktisk slår Fase 2-baselinen før standardaktivering.
