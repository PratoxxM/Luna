---
name: luna-dev
description: >-
  Architecture, Jump-Map, and tvOS 26 / iOS 26 / Swift 6.2 / AetherEngine 7.85.0 safety rules
  for standalone Luna (`Luna`). Use when editing Sources/, Tests/,
  Packages/LunaEngine/, Packages/LunaEngineCore/, design/tokens.json, ops/bin/luna-check,
  or scripts/test-core.sh.
---

# Luna 4.6.0 (``Luna``)

**Baseline**: `tvOS 26.0` (`Luna`) & `iOS/iPadOS 26.0` (`LunaMobile`, `TARGETED_DEVICE_FAMILY: "1,2"`), `Swift 6.2`, `AetherEngine 7.85.0`, `TestFlight` (shared bundle ID `local.lunacore.luna`), `<= 700 LOC`, `gates=7/7`. Contracts: `X-Luna-Build`, `X-Luna-Platform` (`ios|tvos`), `device_kind` (`mobile|tv`), `mobile-oled-binaural`, server-authoritative `TvAetherConfig`, `POST /api/tv/v2/nvme/stage`, QoS `averageBitrateMbps`.

Read `references/models-and-player-map.md` before source files (`Sources/{Core,Shared,TV,Mobile}`, `"luna.v1.*"` keys, 39 test suites). For `AetherEngine`/player edits also read `docs/aether-engine-api.md`.

## Commands (`--agent`)
- Static + parity + hygiene: `./ops/bin/luna-check --agent`
- Every HTTP request in `Sources/Core/Networking/` uses `session.lunaData(for:)`, never `data(for:)` (corelibs `URLSession` crashes on cancel races on Linux).
- Linux Swift 6.2 tests (`LunaEngineCoreTests` + `LunaCoreTests`): `./scripts/test-core.sh --agent [--filter <Suite>]`

## Seven Hard Traps

1. **`AETHER_VERSION_PARITY` (`7.85.0`, Gate 6)**: Keep `Packages/LunaEngine/Package.swift`, `LunaEngineInfo.swift`, `README.md`, and `docs/aether-engine-api.md` locked to `7.85.0`; keep `internal import AetherEngine` exclusive to `Packages/LunaEngine` (Gate 7).
2. **AV1 & Mobile Binaural**: `DeviceHardwareCapabilities.supportsHardwareAV1` is `false` on `#if os(tvOS)` (`dav1d`). `AudioRouteClassifier` detects Sonos Ace (Bluetooth & `.usbAudio`) and headphones; `AudioBinauralPreferenceStore` persists per-`portUID` override (*Auto / På / Av*) with max 32 LRU entries; `.oldDeviceUnavailable` auto-pauses on iOS. `RoomProfileLockMode` preserves `mobile-oled-binaural` even when `supportsDolbyVision == true`.
3. **HDR/DV Subtitles & Modals**: Use single-pass `UILabel` (`SubtitleCueLabelView`) + CoreText outline (`strokeWidth: -2.6`) for HDR/DV cues. On tvOS use `.fullScreenCover` + `.presentationBackground(.clear)` via `LunaSheetContainer.swift` (`0` `.sheet(` calls).
4. **Swift Concurrency, `EXT_VISIBILITY` & SDK Rules**: Explicitly return `Void` in `Task { @MainActor [weak self] in ... }`. Never mark cross-file extension members `private`/`fileprivate`. Observe `engine.clock` only in approved leaves (`PlayerBottomBarView`, `PlayerTimelineScrubberView`, `MobilePlayerScrubberView`, `MobilePlayerControlsOverlay`, `SubtitleOverlayView`, `SeriesFlowOverlays`); `engine.diagnostics` only in `NerdHUDView`. Never read `AVDisplayCriteria.{refreshRate,videoDynamicRange}` or use `UIScreen.main`. tvOS-only SwiftUI traps stay scoped outside `Sources/Mobile/`.
5. **Sequential Mac CI & Sideload Safety**: Mac jobs run on `avrea-macos-27-8-vcpu` (`vars.MACOS_RUNNER` / input `runner` override), Linux jobs on `ubuntu-latest`. `testflight.yml` and `testflight-ios.yml` share `concurrency.group: xcode-27-testflight-upload` (`cancel-in-progress: false`); `build-tvos.yml`, `build-ios.yml`, `tvos-vision.yml`, and `ui-screenshots.yml` have one group each per ref, so start them one at a time. Keep `ci/asc_sync_profile.py --platform {tvos,ios}` / `--target {Luna,LunaMobile}`. Preserve all `"luna.v1.*"` keys and `kSecAttrService = "luna.v1.credentials"` in `Sources/Core/Config/SideloadSafeStorage.swift`. Zero NAS-local IPs/paths/domains/tokens in the `Luna` repository.
6. **Nordic Cinema Lounge UI & Two-Tier Glass**: Use `LunaTheme` (`espressoBase` `#17130F`, `surfacePanel` `#211A14`, `champagneLight`/`champagneDeep`, `linenPrimary`, `sandMuted`, `terracottaAlert`) and `hdrSafeTextPrimary` in players. Restrict `.ultraThinMaterial` strictly to `Sources/Shared/DesignSystem/LunaGlassSurface.swift`. Keep `design/tokens.json` SHA-256 synced with `LunaCore` (`MobileTypography` derives from `platform.web.typography`).
7. **tvOS Search Safe-Area**: Search is a full-screen `UISearchContainerViewController` (`NativeTVSearchHost` + `ObsidianSearchContainerViewController`) with `SearchResultsContentView` hosted as its `searchResultsController` (tvOS rejects `nil`). Never put it in a fixed top frame beside sibling results: that breaks keyboard, dictation, and focus hand-off.

## Ceilings
- `<= 700 LOC` (`.swift`, `.md`), `0644` regular files, `0755` `ops/bin/*` & `scripts/*.sh`.
- Max 1 canonical test file per domain; register every `Sources/` file in `Package.swift` (`sources:` XOR `exclude:`) and every test suite (incl. `Packages/LunaEngineCore/Tests/` & `Tests/LunaMobileTests/`) in `docs/architecture/CODEBASE_MODULE_MAP.md`.
