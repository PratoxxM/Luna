# AGENTS.md — Luna (tvOS)

## 1. Purpose & Public-Repository Security Rules

`Luna` (`v4.6.0`, pure `tvOS 26.0` / Swift `6.2`) is a public, standalone tvOS client powered by `AetherEngine` (`7.84.0`) and backed by the native LunaCore TV API (`/api/tv/v2` on `:8090` / `:8920`).

Because this repository is **public on GitHub**, these rules are hard invariants:

- **Zero private infrastructure details**: Never commit private IP addresses (`10.x`, `100.64-127.x`, `172.16-31.x`, `192.168.x`), internal hostnames/domains, API keys, Bearer tokens, Apple IDs, UDIDs, or local NAS filesystem paths.
- All server discovery happens at runtime on the Apple TV via Bonjour/mDNS (`_lunacore._tcp`) or manual URL input, authenticated via a 6-digit Device Flow pairing code approved in LunaCore Web.
- Signed stream tokens must be registered with `LunaEngineSecurity.registerSecret(...)` before loading a stream and unregistered on stop so playback logs never leak URL credentials.

## 2. Storage Namespace & Bundle-ID Safety

`Luna` is distributed via **TestFlight** (`.github/workflows/testflight.yml`) and may also be re-signed across provisioning profiles or bundle identifiers.

- **NEVER** read, assert on, or key storage by `Bundle.main.bundleIdentifier`.
- Always use the fixed storage namespace in `Sources/Core/Config/SideloadSafeStorage.swift` (`luna.v1.*` keys in `UserDefaults.standard` and static Keychain `kSecAttrService = "luna.v1.credentials"` without bundle-tied access groups). Preserve these exact `"luna.v1.*"` key strings across major/minor releases so already-paired Apple TV devices never lose their pairing tokens or comfort settings across updates.

## 3. Code Organization & Naming Rules

- **Domain naming only**: Use `LunaCoreClient` / `LunaCoreError` / `LunaCoreSessionPool` for `/api/tv/v2` networking (`Sources/Core/Networking/`) and `DiscoveredLunaCoreServer` in `Sources/Core/Discovery/BonjourServiceParser.swift`. Never reintroduce retired legacy client names, `BFF*` typealiases, `*FixesTests`, or `*ForTesting` closures.
- **File size & permission budget**: Keep every `.swift` source/test file and `.md` document strictly `<= 700 LOC` (`0644` permissions; `0755` for directories, `ops/bin/*`, and `scripts/*.sh`), enforced locally in `< 0.3s` by `./ops/bin/luna-check --agent` (and with `--remote` tag verification in CI).
- **Shared networking & caching**: Reuse pooled `URLSession` lanes via `LunaCoreSessionPool`, decode images off the main actor via `ArtworkPipeline`, and persist `/api/tv/v2` ETag/JSON snapshots in `DiskSWRStore` (`.cachesDirectory`).

## 4. Test Hygiene & Anti-Bloat Rules

To keep local Linux loops under a few seconds and tvOS Simulator builds lean, enforce these rules strictly:

1. **Max 1 canonical test file per domain/feature (`<= 700 LOC`)**: Add new assertions into the existing domain test file and delete obsolete assertions when behavior changes. **Never** create milestone, round, or bugfix-named files (`Etappe*`, `M1*..M9*`, `Round*`, `*FixesTests`, `*RegressionTests` — blocked by `ops/bin/luna-check`).
2. **Sharp boundary between `Tests/LunaCoreTests/` and `Tests/LunaTests/` (zero duplication)**:
   - `Tests/LunaCoreTests/` (`Package.swift` -> `./scripts/test-core.sh --agent` on Linux Swift 6.2) owns **all** platform-independent logic (`LunaCoreClient`, `LunaCoreHTTPTransport`, `LunaCoreSessionPool`, `PlaybackResolveSocket`, `/api/tv/v2` models, `DiskSWRStore`, `SideloadSafeStorage`, `SmartTrackRuleEngine`, `EpisodeTitleFormatter`, `ChapterModels`, pure ViewModels, and timeline/scrub/track/series policies), sharing `LunaCoreTestSupport.swift`.
   - `Tests/LunaTests/` (`project.yml` -> tvOS Simulator XCTest) is reserved **strictly** for tvOS-specific UI (`SwiftUI`/`UIKit`), `NWBrowser` `BonjourServerBrowser`, `CoreGraphics`/`ImageIO` `ArtworkPipeline`/`BlurHashImageCache`, `PreviewRenderingAndLaunchTests`, and `PlayerViewModel`/`PlayerSessionController` integration against `AetherEngine`, sharing `PlayerTestDoubles.swift`. Never duplicate Linux-testable `LunaCore` tests inside `Tests/LunaTests/`.
3. **Test runtime behavior, not source text**: Assert outputs, state transitions, and wire payloads rather than grepping `.swift` files with regexes or asserting that long-retired files remain absent.

## 5. Where to Look First

- **Domain architecture & target map**: [`docs/architecture/CODEBASE_MODULE_MAP.md`](docs/architecture/CODEBASE_MODULE_MAP.md)
- **Canonical Lampelys 10-foot tvOS UI/UX specification**: [`docs/LUNA_TVOS_LAMPELYS_REVIEW.md`](docs/LUNA_TVOS_LAMPELYS_REVIEW.md)
- **Canonical `AetherEngine` (`7.84.0`) API signatures (never guess signatures)**: [`docs/aether-engine-api.md`](docs/aether-engine-api.md)
- **App lifecycle, `--preview-screen` launch mode & single `@MainActor` engine**: `Sources/App/LunaApp.swift`, `Sources/App/PreviewLaunchConfiguration.swift`, `Sources/App/PreviewMockFixtures.swift`, `Sources/App/MainNavigationShell.swift`, `Sources/App/LunaTopBarView.swift`
- **Discovery, pairing, A19 room lock & config**: `Sources/Core/Discovery/BonjourServerBrowser.swift`, `Sources/Core/Config/DeviceHardwareCapabilities.swift` (A19 8 GB RAM / 128 GB NVMe / Wi-Fi 7), `Sources/Core/Config/ComfortPreferenceModels.swift` (room lock: `Stua` HDR10+ 5.1.2 & `Kjellerstua` DV P7 FEL 7.1.4; calibrated paper-white HDR subtitles `1.0×`/`0.88×`/`0.78×`), `Sources/Core/Config/ServerFailoverPolicy.swift`, `Sources/Core/Config/ServerConfiguration.swift`, `Sources/Core/Config/ServerSessionCore.swift`, `Sources/Core/Config/SideloadSafeStorage.swift`
- **Linux-testable core (`Package.swift` -> `LunaCore`)**: `Sources/Core/Networking/*`, `Sources/Core/Models/*`, `Sources/Core/Catalog/CatalogShelfIndexer.swift`, `Sources/Core/Playback/{PlaybackCoreAbstractions,PlaybackFailoverPolicy,PlaybackTrickplayPolicy,SubtitleOverlayLayout}.swift`, `Sources/Core/Cache/{DiskSWRStore,ArtworkDiskCache,BlurHashDecoder,InflightTaskCoalescer}.swift`, `Tests/LunaCoreTests/*`
- **Player shell & `LunaEngine` encapsulation**: `Packages/LunaEngine/Package.swift`, `Packages/LunaEngineCore/Package.swift`, `Sources/Features/Player/PlayerViewModel.swift`, `Sources/Features/Player/PlayerSessionController.swift`, `Sources/Features/Player/PlayerResolvePipeline.swift`, `Sources/Features/Player/PlayerTransportProtocol.swift`, `Sources/Features/Player/SubtitleOverlayView.swift` (single-pass GPU subtitle shadow), `Sources/Features/Player/PlayerContainerView.swift`
- **Local 1920×1080 Lampelys Focus Sandbox**: `preview/index.html`, `preview/tokens.css`, `design/tokens.json`

## 6. PC / Linux Development Without a Mac

Development happens on Linux/Docker without a local macOS SDK:

1. **Ignore local SDK diagnostics**: Any local LSP/compiler errors complaining about missing `SwiftUI`, `UIKit`, `AVFoundation`, `Network`, `tvOS` SDKs, or `AetherEngine` binaries on Linux are expected and **must be ignored**.
2. **Keep pure business logic Linux-native (`LunaCore`)**: Non-UI networking, models, shelf indexing, SWR caching, pure ViewModels, and playback/scrub/track policies live in `Package.swift` -> `LunaCore` (`#if canImport(FoundationNetworking)` where needed) with zero `UIKit`, `SwiftUI`, `TVUIKit`, or `AVFoundation` imports so `./scripts/test-core.sh --agent` compiles and tests them locally in Docker (`swift:6.2`).
3. **Run `./ops/bin/luna-check --agent` locally**: Completes in `< 0.3s` without network calls (`--remote` runs in CI) and validates `0644`/`0755` permissions, `<= 700 LOC`, `>= 22 pt` tvOS typography floor, sideload safety, public-repo hygiene, `VERSION` parity, and `luna-design-tokens --check`.
4. **`project.yml` is the single source of truth for tvOS**: Never hand-edit or commit `Luna.xcodeproj` or `*.xcworkspace`. XcodeGen generates `Luna.xcodeproj` fresh inside GitHub Actions on every build.
5. **SPM Traits via `Packages/LunaEngine` (`internal import AetherEngine`)**: All `AetherEngine` version pinning (`exact: "7.84.0"`) and optional traits (`TrueHDObjectAudio`, `DTSXObjectAudio`, `DualLayerDolbyVision`, `DolbyVisionFelCurves`, `DolbyVisionStillReshaping`) MUST stay in `Packages/LunaEngine/Package.swift`. `Packages/LunaEngine` uses `internal import AetherEngine` exclusively so zero raw `AetherEngine` symbols leak outside it (enforced by Gate 7 `NO_AETHER_LEAK`).

## 7. Strict tvOS Guardrails & `AetherEngine` Host Rules

### tvOS UI & Siri Remote Guardrails
- **Nordic Cinema Lounge Palette & HDR**: Use `LunaTheme` (`espressoBase` `#17130F`, `surfacePanel`/`walnutGlow` `#211A14`, `surfaceCard` `#292119`, `segmentedWellFill` `#14100C`, `segmentSelectedFill` `#261D15`, `champagneLight` `#D6B77A`, `champagneDeep` `#B59254`, `primaryRestingIconColor` `#C8AC78`, `pairingDigitChampagne` `#D2B47E`, `linenPrimary` `#F4EBDD`, `sandMuted` `#B8A997`, `terracottaAlert` `#D97757`, `rowSeparator` `#F4EBDD` @ 6%) and `LunaTheme.hdrSafeTextPrimary` (`#F4EBDD` @ 86%) + `hdrSafe: true` across `Sources/Features/Player/`; never use raw `#FFFFFF`, `Color.white`, `LunaTheme.linen`, or `LunaTheme.linenPrimary` in player overlays.
- **Non-Glaring Dark Controls & 60 fps Two-Tier Glass**: Focused CTAs, rows, sidebar categories (`13 pt` continuous radius), and pills never paint bright yellow/gold fills or leading vertical `|` bars — focused controls use a vertical mahogany/espresso gradient (`#2E2319` -> `#1D1610`), directional top-lit `Specular Rim` edge (`#C2A36E` -> `#7A603E` -> `#3D2F1F`, `1.25 pt`), warm under-glow, and `#F4EBDD` text (unfocused `.primary` rests in `#251C15` with `#C8AC78` icon and `#E8DECE` label). Both `LunaSegmentedControl` and `LunaSyncStepperControl` share one recessed dark capsule rail (`#14100C` well with subtle inner bevel): selected unfocused pills rest quietly in `#261D15` with `#C8AC78` ink and zero glow. ON switches use deep patinated antique-bronze (`#6E5638` resting / `#7D6240` focused) with a soft warm ivory thumb (`#E6DACA` / HDR-safe ivory). Editorial `sectionSerif` headings anchor Home shelves, Search sections, and Settings groups; Onboarding renders twin dark bronze pairing plaques (`#211A14` -> `#18130E`, `#D2B47E` digits) over the moonlight/starry `AmbientBackdropView`. Restrict Tier-1 `LunaGlassSurface` (`.ultraThinMaterial` layered underneath `#211A14` `surfacePanel` with directional top-lit specular gradients: `settingsGroupRimGradient`, `playerOverlayRimGradient`, `pairingTileRimGradient`) to modals, popovers, settings cards, onboarding code plaques, and OSD; use zero-blur `LunaSmokedBadge` (`6 pt` frameless cinema tags on `#292119`) inside scrolling surfaces and title metadata. Keep `ResolvingCurtainView` clean without technical source/storage pills. All other system `Material` blurs (and `.ultraThinMaterial` outside `Sources/DesignSystem/LunaGlassSurface.swift`) are blocked by `ops/bin/luna-check`.
- **tvOS Focus, Margins & Strictly Forbidden iOS APIs**: Never use `.navigationBarTitleDisplayMode`, bare `.onTapGesture` without focusable `Button` wrappers, `Slider`, iOS-only `Picker` `.wheel` / `.menu` styles, or `UIScreen.main` (`>= 22 pt` `LunaTheme.Font.*` typography only — raw `.font(.caption/.body/...)` is blocked by `luna-check`). For custom focusable controls/cards, disable the native halo with `.focusEffectDisabled(true)`, read `@Environment(\.isFocused)` in an inner subview, and apply the two-layer focus lift (`LunaFocusStyle` / `LunaTwoLayerFocusLiftModifier`). Manage focus explicitly with `@FocusState`, `.focusSection()`, `.prefersDefaultFocus(..., in:)`, `LunaChromelessButtonStyle`, and Siri Remote command handlers (`.onExitCommand`, `.onPlayPauseCommand`, `.onMoveCommand`, `SiriRemoteTouchSurface`). Use `LunaTheme.horizontalGutter` (`80 pt`) with `.scrollClipDisabled()` on horizontal shelves/grids (`60 pt` vertical safe margin).
- **tvOS Search Safe-Area, Field Curation & Hairline Cleanup**: Keep `resultsHostingController.safeAreaRegions = [.container, .keyboard]` in `Sources/Features/Search/NativeTVSearchHost.swift` paired with `.ignoresSafeArea(.container, edges: [.horizontal, .bottom])` in `Sources/Features/Search/SearchView.swift`. Public-API UIKit/QuartzCore curation (`NativeTVSearchChromeStyler.swift`) styles the search field (`#1D1611`, curated max width `1140 pt`, `30 pt` font, subtle bronze specular rim on focus), tones down unfocused special keys (`123`, `SPACE`, `⌫`) to warm `#261E17`, and strips `CALayer` / `CAShapeLayer` hairlines under the keyboard after layout and focus updates.

### tvOS 26 & `LunaPlaybackEngine` (`AetherEngine 7.84.0`) Rules
- Reuse a **single** `@MainActor` `LunaPlaybackEngine` instance across the app lifetime (`LunaApp.swift`), which enforces `maximumSubtitleAdvanceSeconds = 0` and `maximumSubtitleDelaySeconds = 10` at initialization and before `load(...)` / `reloadAtCurrentPosition(...)` so active subtitles never open a second parallel 4K HTTP stream.
- Call `engine.prepareForItemReplacement()` for prewarmed back-to-back episode transitions (`HeldStillPresenter`), explicit `engine.stop(resetDisplayCriteria: false, finalTeardown: false)` before switching editions or failing over (to prevent I/O and decoder contention), and `engine.stop(resetDisplayCriteria: true)` when dismissing the player.
- Observe `engine.$dynamicRangeState` (`LunaDynamicRangeState`) and `engine.$dolbyVisionFoldState` alongside `$sourceDVProfile` and `$dolbyVisionConversion` so UI badges and HDR subtitle dimming reflect actual HDMI output rather than only source metadata.
- Hold `ResolvingCurtainView` visible until `hasFirstFrameReadyForDisplay && !isAwaitingDisplaySwitch` (with a `180 ms` `0-RTT` silent black grace via `PlaybackCurtainPresentationPolicy` and a `5.0 s` fallback watchdog via `PlaybackCurtainWatchdog`) so prewarmed launches never flash and HDMI range/frame-rate switches never blink.
- Use `PlaybackFailoverPolicy` (`10 s` stalled / `14 s` rebuffering, max `2` automatic attempts) for mid-stream source failover without exiting playback.
- Observe `engine.clock` (`LunaPlaybackClock`: `$currentTime`, `$sourceTime`, `$bufferedPosition`) **only** in approved leaf views (`PlayerBottomBarView`, `PlayerTimelineScrubberView`, `SubtitleOverlayView`, `SeriesFlowOverlays`), and `engine.diagnostics` (`LunaEngineDiagnostics`: `$liveTelemetry`, `$sessionCacheStatus`) **only** in `NerdHUDView` (1 Hz), so high-frequency ticks never re-render the player hierarchy.
- **Never** use SwiftUI `Menu` inside tvOS 26 player overlays or a halo-enabled full-screen SwiftUI `Button` above `LunaPlayerSurface`. Always use `SiriRemoteTouchSurface` (`UIView` + `.focusEffectDisabled()`), `PlayerBottomBarView`, `PlayerQuickPanelView`, or focusable modal sheets (`SourcePickerSheetView`).
- Explicitly manage `UIApplication.shared.isIdleTimerDisabled` while playing/loading/rebuffering/resolving so tvOS never starts the screensaver on `.softwareHost` (Dolby Vision Profile 7 FEL / AV1).

## 8. Mandatory Autonomous Self-Verification Loop

1. **Local Guardrails & Linux `LunaCore` Unit Tests (after every Swift logic change)**:
   ```bash
   ./ops/bin/luna-check --agent
   ./scripts/test-core.sh --agent
   ./scripts/test-core.sh --agent --filter PlaybackTimelineAndScrubTests
   ```
   Default verbose output without `--agent` is preserved (`AGENT_COMPACT=1` also enables compact output), and `./ops/bin/luna-check` continues to support `--local` and `--remote`.
2. **Local 1920×1080 Focus Sandbox (for UI, layout, token & focus iterations)**:
   Render `preview/index.html` in a headless browser / Playwright at `1920x1080`, toggle overscan safe-zones (`G` or `?guides=1`), test keyboard/remote focus transitions, and inspect screenshots before pushing to CI.
3. **Cloud tvOS Simulator Vision & Release Build (`gh` CLI)**:
   - **Visual Simulator verification (`.github/workflows/tvos-vision.yml`)**: Triggered on `push` (`agent/**`) or `workflow_dispatch` (`concurrency.group: tvos-vision-${{ github.ref }}`, `cancel-in-progress: true`, `xcode-27`), runs `luna-check --remote` and `linux-core-tests` in parallel, builds `Luna.app` via `xcodebuild build` (without running XCTest), and captures the fast **6-screen default** (`home,catalog,library,details,player-osd,settings`) in ~15–20s. Pass `inputs.screens` (e.g. `detail-source-picker,player-subtitles` or `all`) via `workflow_dispatch` or include `[vision-all]` in the commit message on an `agent/*` push when full 31-screen coverage is needed:
     ```bash
     git push origin HEAD:agent/<feature-name>
     gh run watch
     rm -rf .ci-screenshots && gh run download -n tvos-screenshots -D .ci-screenshots
     ```
   - **PR/manual CI verification (`.github/workflows/build-tvos.yml`)**: Triggered only on `pull_request` (`main`) or `workflow_dispatch` (`concurrency.group: luna-tvos-ci-${{ github.ref }}`, `cancel-in-progress: true`), runs `luna-check --remote`, `linux-core-tests`, and diff-gated `test-tvos` on `xcode-27` (no unsigned IPA / ATVLoadly release job).
   - **Production TestFlight delivery (`.github/workflows/testflight.yml`)**: Triggered on `push` (`main`, `paths-ignore: ['**.md', 'docs/**']`) or `workflow_dispatch` (`concurrency.group: testflight-tvos-upload`, `cancel-in-progress: false`), runs `static-guardrails` (`luna-check --remote`) and `linux-core-tests` as `needs:` before archiving, signing, and uploading to TestFlight on `xcode-27`:
     ```bash
     ./ops/bin/luna-check --agent
     git push origin main
     gh run list --limit 5
     gh run watch
     ```
   - **Sequential `xcode-27` CI queue rule**: Wait for any active `.github/workflows/testflight.yml` or `build-tvos.yml` run to complete (`gh run list --limit 5` / `gh run watch`) before triggering `.github/workflows/tvos-vision.yml`, and avoid overlapping pushes to the same `agent/**` branch while `tvos-vision.yml` is active (`cancel-in-progress: true` cancels the in-flight run), preventing ~15-minute `xcode-27` macOS runner queues and cancellations.
