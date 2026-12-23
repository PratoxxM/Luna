<p align="center">
  <img src=".github/banner.png" alt="Luna for Apple TV" width="100%">
</p>

<h1 align="center">Luna</h1>

<p align="center">
  Native Apple TV home-cinema player, with an iPhone and iPad companion, built with SwiftUI and <a href="https://github.com/superuser404notfound/AetherEngine">AetherEngine</a> for <b>LunaCore</b>.
</p>

<p align="center">
  <a href="https://github.com/PratoxxM/Luna/actions/workflows/testflight.yml"><img src="https://github.com/PratoxxM/Luna/actions/workflows/testflight.yml/badge.svg" alt="TestFlight"></a>
  <img src="https://img.shields.io/badge/Distribution-TestFlight-d4a056" alt="TestFlight">
  <img src="https://img.shields.io/badge/tvOS-26%2B-1c1917?logo=appletv&logoColor=white" alt="tvOS 26+">
  <img src="https://img.shields.io/badge/iOS-26%2B-1c1917?logo=apple&logoColor=white" alt="iOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-44403c" alt="MIT License"></a>
</p>

---

## Highlights

- **Reference Picture & Sound (A19 Apple TV 4K)** — Tuned for the A19 8 GB RAM / 128 GB NVMe / Wi-Fi 7 hardware baseline with room-locked profiles (`Stua` HDR10+ 5.1.2 and `Kjellerstua` Dolby Vision Profile 7 FEL 7.1.4) powered by [AetherEngine](https://github.com/superuser404notfound/AetherEngine).
- **Made for the Living Room** — Warm OLED-safe cinema interface, `0-RTT` prewarm (`180 ms` silent black grace), automatic mid-stream failover (`10 s`/`14 s`, max 2 attempts), Siri Remote touch scrubbing with live frame previews, and blink-free HDMI range/frame-rate switching.
- **Viewing Comfort** — Calibrated paper-white HDR subtitles (`1.0×` SDR / `0.88×` HDR10+ / `0.78×` DV with single-pass GPU shadow for SRT, ASS, PGS, DVB), automatic Nordic/English track selection, intro & next-episode prompts, seamless source switching, and optional MetalFX upscaling.
- **iPhone & iPad** — Browse, search and play on `iOS 26`, download films and episodes for offline viewing with progress that syncs back, and hand playback over to a paired Apple TV.
- **Zero-Touch LAN Pairing** — Automatic server discovery via Bonjour (`_lunacore._tcp`) and quick 6-digit TV pairing.

## Install on Apple TV

1. Install **Luna** via **TestFlight** (automated signed builds from `.github/workflows/testflight.yml`; iPhone and iPad from `testflight-ios.yml`).
2. Open **Luna** on Apple TV — your **LunaCore** server is discovered automatically on the local network.
3. Approve the 6-digit code in LunaCore Web.

## Development

`Luna.xcodeproj` is generated from [`project.yml`](project.yml) with [XcodeGen](https://github.com/yonaskolb/XcodeGen), and `AetherEngine` (`7.85.0`) traits are configured in [`Packages/LunaEngine`](Packages/LunaEngine/Package.swift). See [`CODEBASE_MODULE_MAP.md`](docs/architecture/CODEBASE_MODULE_MAP.md) for the module and `/api/tv/v2` endpoint overview, and [`LAN_TLS_AND_ATS.md`](docs/security/LAN_TLS_AND_ATS.md) for the local-network TLS and App Transport Security threat model.

## License

[MIT](LICENSE)
