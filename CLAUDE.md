# CLAUDE.md — Luna (tvOS & iOS)

## 1. Purpose & Public-Repository Security Rules

`Luna` (`v4.7.0`, pure `tvOS 26.0` / Swift `6.2`) is a public, standalone tvOS client powered by `AetherEngine` (`7.86.0`) and backed by LunaCore TV API (`/api/tv/v2` on `:8090` / `:8920`).

- **Zero private infrastructure details**: Never commit private IP addresses (`10.x`, `100.64-127.x`, `172.16-31.x`, `192.168.x`), internal hostnames/domains, API keys, Bearer tokens, Apple IDs, UDIDs, or local NAS filesystem paths.
- Runtime discovery uses Bonjour/mDNS (`_lunacore._tcp`) or manual URL input with a 6-digit Device Flow pairing code.
- Register signed stream tokens with `LunaEngineSecurity.registerSecret(...)` before load and unregister on stop.

## 2. Storage Namespace & Bundle-ID Safety

`Luna` ships via **TestFlight** (`.github/workflows/testflight.yml`) and may be re-signed across provisioning profiles or bundle IDs.

- **NEVER** read, assert on, or key storage by `Bundle.main.bundleIdentifier`.
- Preserve the fixed namespace in `Sources/Core/Config/SideloadSafeStorage.swift` (`"luna.v1.*"` `UserDefaults.standard` keys and Keychain `kSecAttrService = "luna.v1.credentials"` without bundle-tied access groups) so paired Apple TVs keep pairing and comfort settings across updates.

## 3. Code Organization & Naming Rules

- Use `LunaCoreClient` / `LunaCoreError` / `LunaCoreSessionPool` (`Sources/Core/Networking/`) and `DiscoveredLunaCoreServer` (`Sources/Core/Discovery/BonjourServiceParser.swift`). Never reintroduce retired legacy names, `BFF*` typealiases, `*FixesTests`, or `*ForTesting` closures.
- Keep every `.swift` and `.md` file `<= 700 LOC` (`0644` regular files; `0755` dirs, `ops/bin/*`, `scripts/*.sh`), enforced by `./ops/bin/luna-check --agent`.
- Reuse `LunaCoreSessionPool`, off-main-actor `ArtworkPipeline`, and `DiskSWRStore` (`.cachesDirectory`).

## 4. Test Hygiene & Anti-Bloat Rules

1. **Max 1 canonical test file per domain/feature (`<= 700 LOC`)**: No milestone/round/bugfix names (`Etappe*`, `M1*..M9*`, `Round*`, `*FixesTests`, `*RegressionTests`).
2. **Strict target boundary**:
   - `Tests/LunaCoreTests/` (`Package.swift` -> `./scripts/test-core.sh --agent`, Linux `swift:6.2`): all pure logic, models, caching, networking, ViewModels, and policies (plus `Packages/LunaEngineCore/Tests/`).
   - `Tests/LunaTests/` (`project.yml` -> tvOS Simulator XCTest): strictly `SwiftUI`/`UIKit`, `NWBrowser`, `CoreGraphics`/`ImageIO`, preview launch, and `PlayerViewModel`/`PlayerSessionController` integration.
3. **Test behavior, not source text**: Assert outputs, state transitions, and wire payloads — never regex-grep `.swift` files.

## 5. Reference Docs & Key Entry Points

- **Module & test map**: [`docs/architecture/CODEBASE_MODULE_MAP.md`](docs/architecture/CODEBASE_MODULE_MAP.md)
- **Nordic Cinema Lounge UI spec**: [`docs/LUNA_TVOS_LAMPELYS_REVIEW.md`](docs/LUNA_TVOS_LAMPELYS_REVIEW.md) + `design/tokens.json` (`preview/index.html` + `preview/tokens.css`)
- **`AetherEngine` (`7.86.0`) API (never guess signatures)**: [`docs/aether-engine-api.md`](docs/aether-engine-api.md)
- **Key areas**: `Sources/App/` (single `@MainActor LunaPlaybackEngine`, `MainNavigationShell`, `--preview-screen`), `Sources/Core/` (`Config/`, `Discovery/`, `Cache/`, `Models/`, `Networking/`, `Playback/`), `Sources/DesignSystem/`, `Sources/Features/` (`Home`, `Browse`, `Library`, `Search`, `Detail`, `Onboarding`, `Settings`, `Player`), `Packages/LunaEngineCore/`, `Packages/LunaEngine/`.

## 6. Linux / Docker Development & SPM Encapsulation

1. Ignore local Linux LSP/compiler complaints about missing Apple SDKs (`SwiftUI`, `UIKit`, `AVFoundation`, `Network`, `tvOS`, `AetherEngine`).
2. Keep non-UI logic Linux-native in `LunaCore` (`#if canImport(FoundationNetworking)` where needed); verify with `./scripts/test-core.sh --agent` and `./ops/bin/luna-check --agent`.
3. `project.yml` is the single source of truth for tvOS (never commit `Luna.xcodeproj` or `*.xcworkspace`).
4. Pin `AetherEngine` (`exact: "7.86.0"`) and its 5 traits strictly inside `Packages/LunaEngine/Package.swift` with `internal import AetherEngine` (Gate 7 `NO_AETHER_LEAK`).

## 7. Strict tvOS UI & `AetherEngine` Rules

- **Nordic Cinema Lounge & HDR**: Use `LunaTheme` semantic tokens (`espressoBase` `#17130F`, `surfacePanel`, `champagneLight`/`champagneDeep`, `linenPrimary`, `sandMuted`, `terracottaAlert`) and `LunaTheme.hdrSafeTextPrimary` in `Sources/Features/Player/` (no raw `#FFFFFF` or `Color.white`). See [`docs/LUNA_TVOS_LAMPELYS_REVIEW.md`](docs/LUNA_TVOS_LAMPELYS_REVIEW.md) for full surface/rim/control specs.
- **Two-tier glass & typography**: Restrict `.ultraThinMaterial` strictly to `Sources/Shared/DesignSystem/LunaGlassSurface.swift`; use zero-blur `LunaSmokedBadge` in scrolling surfaces. Enforce `>= 22 pt` `LunaTheme.Font.*` (no raw `.font(.caption/.body/...)`, `.navigationBarTitleDisplayMode`, `UIScreen.main`, `Slider`, iOS `Picker` styles, or bare `.onTapGesture`).
- **Focus & search safe-area**: Disable native halo with `.focusEffectDisabled(true)` + inner `@Environment(\.isFocused)` + `LunaFocusStyle`, `80 pt` gutter + `.scrollClipDisabled()`. Search is a full-screen `UISearchContainerViewController` (`NativeTVSearchHost` + `ObsidianSearchContainerViewController`) with the SwiftUI results hosted as its `searchResultsController` (tvOS rejects `nil`). Never constrain it to a fixed top frame beside sibling results: that breaks keyboard, dictation and focus hand-off.
- **Single `LunaPlaybackEngine` lifecycle**: Enforce `maximumSubtitleAdvanceSeconds = 0` and `maximumSubtitleDelaySeconds = 10` before load/reload. Call `prepareForItemReplacement()` for prewarmed episodes, `stop(resetDisplayCriteria: false, finalTeardown: false)` before switches/failover, and `stop(resetDisplayCriteria: true)` on dismiss. Observe `$dynamicRangeState` + `$dolbyVisionFoldState`, hold `ResolvingCurtainView` until `hasFirstFrameReadyForDisplay && !isAwaitingDisplaySwitch`, and manage `UIApplication.shared.isIdleTimerDisabled` while active.
- **Clock & overlay isolation**: Observe `engine.clock` only in `PlayerBottomBarView`, `PlayerTimelineScrubberView`, `SubtitleOverlayView`, and `SeriesFlowOverlays`; `engine.diagnostics` only in `NerdHUDView`. Never use SwiftUI `Menu` in player overlays.

## 8. Verification & Sequential Mac CI (`gh`)

```bash
./ops/bin/luna-check --agent                                # < 1.5s local gates (--remote in CI)
./scripts/test-core.sh --agent [--filter <Suite>]           # Linux Swift 6.2 LunaEngineCore + LunaCore tests
gh workflow list                                            # inspect configured workflows
gh run list -L 5                                            # inspect recent runs before triggering CI
gh run watch <run-id>                                       # wait for active Mac runs
```

- **UI iterations**: Inspect `preview/index.html` at `1920x1080` (`?guides=1`) before pushing.
- **Workflows**: `tvos-vision.yml` (`push: agent/**`, `11` core screens default or `inputs.screens=all` / `[vision-all]`), `ui-screenshots.yml` (manual, iPhone `393×852` + iPad portrait/landscape via `-uiSnapshotState`), `build-tvos.yml` (`PR`/`workflow_dispatch`, diff-gated `test-tvos`), `testflight.yml` (`push: main`, `cancel-in-progress: false`), `build-ios.yml`, `testflight-ios.yml`.
- **Mac runner**: `avrea-macos-27-8-vcpu` by default (repo variable `MACOS_RUNNER` overrides it for pushes, input `runner` for manual runs; `xcode-27` is the GitHub-hosted fallback). Linux jobs stay on `ubuntu-latest`.
- **Sequential Mac rule**: Wait for any active `testflight*.yml` or `build-*.yml` run to finish before triggering `tvos-vision.yml` or `ui-screenshots.yml`. Never push or trigger TestFlight without explicit user approval.
