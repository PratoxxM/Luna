# Luna tvOS: Lampelys 4K v2 komponentstandard (10-foot UI)

> **Gjelder:** Luna `v4.7.0` (`tvOS 26.0`, `1920×1080` / 4K `@2x`) på Apple TV 4K (A19, 8 GB RAM, 128 GB NVMe, Wi-Fi 7) i to låste rom: **`Stua`** (HDR10+ `5.1.2` `living`) og **`Kjellerstua`** (Dolby Vision Profile 7 FEL `7.1.4` `cinema`).
> **Dekning:** `30` skjermer i `PreviewScreenTarget` (`31` opptak inkl. `search-focused`; `6` standard i `.github/workflows/tvos-vision.yml`: `home,catalog,library,details,player-osd,settings`). Kalibrerte paper-white HDR-undertekster (`1.0×`/`0.88×`/`0.78×` + single-pass GPU-skygge), `0-RTT` prewarm (`180 ms`), og mid-stream failover (`10 s`/`14 s`, maks 2 forsøk).
> **Søsterdokument:** `LunaCore` iPhone-PWA-designsystem (eget repo). Samme prinsipper: maks én ramme, én variant per komponenttype, maks én badge, ingen forklarende undertitler.

---

## 1. Kanonisk Lampelys tvOS-komponentstandard

### 1.1 Grunnregler («Én app, én hånd — Nordic Cinema Lounge»)

1. **Dempet fokus uten blending.** Fokusert kontroll løfter med `#292119`-flate, `1.5 pt` `#D6B77A`-kant, varm glød og `#F4EBDD`-tekst (aldri skrikende gullfyll). Primærhandlingen hviler i `#211A14` med `#D6B77A`-ikon og -tekst; valgt men ufokusert segmentpille hviler i `#292119` med `#D6B77A`-tekst og diskret `1.0 pt` `#D6B77A` @ 32 % kontur.
2. **Maks én ramme.** En synlig flate ligger maks ett nivå under siden (`#17130F` lerret › `#211A14` gruppe/ark). Inne i en gruppe skilles rader med rolige skillelinjer (`#F4EBDD` @ 6 %), uten indre kortbokser.
3. **Slanke kino-etiketter (`6 pt`) & maks én kunst-badge.** Formatmerker (`4K DV`, `TrueHD Atmos`) bruker rammeløse `6 pt` micro-rektangler på `#292119`. På kort brukes maks én `LunaArtBadge`, og oppstartsforhenget (`ResolvingCurtainView`) viser kun tittel, `#D6B77A` linje og status uten kildepille.
4. **Ingen forklarende undertitler.** Tittelen bærer meningen; undertekst brukes kun til **data** (verdi, utstyr, språk/format), på én linje (`<= 60` tegn).
5. **Romnavnet vises bare i toppbaren** (`LunaTopBarView`) og i romvelgeren i Innstillinger.
6. **Sidetittel bare når toppbaren er skjult** (undersider som «Drama · Filmer» og «Se alle»). Rotfanene har ingen sidetittel.
7. **Inngang på x = 90.** Pil ned fra toppbaren lander alltid på den første kontrollen ved venstre sidemarg (`LunaTopBarView`). Tomme og feilende tilstander er venstrejusterte slik at inngangen alltid treffer et mål.
8. **Tekst endrer seg aldri ved fokus.** Etikett, bredde og linjebryting er like i hvile og ved fokus; fokus endrer kun farge, fyll, skala og glød.

### 1.2 Rutenett, safe area og rytme (`1920 × 1080 pt`, `4K = @2x`)

| Token (`platform.tvos.dimensions`) | Verdi | Bruk |
| --- | ---: | --- |
| `gutter` | 90 | Action-safe horisontalt |
| `safeTop` / `safeBottom` | 60 / 60 | Topp-/bunnmarg (`LunaTopBarView` fra `top: 60`) |
| `contentTop` / `subpageTop` | 162 / 60 | Innholdsstart under toppbar (60 + 56 + 14 + 32) / undersider |
| `sectionGap` / `headerGap` / `blockGap` / `gridRowGap` | 32 / 16 / 24 / 32 | Vertikal rytme mellom hyller, hoder, filtre og rutenett |
| `gridPosterW × H` (`gridCardGap`) | 260 × 390 (40) | 6-kolonners rutenett (6 × 260 + 5 × 40 = 1760) |
| `posterW × H` (`cardGap`) | 280 × 420 (40) | Horisontal plakatrad (sjette plakat stikker frem); hylle = rolig kunst (`showRestingTitle: false`), rutenett = titler |
| `backdropW × H` / `episodeW × H` | 520 × 293 / 420 × 236 | Landskapskort og episodekort |
| `controlH` / `compactControlH` / `iconButton` | 56 / 48 / 56 | `.regular`, `.compact` (filter, sesong, spillerstripe) og ikonsirkel |
| `listRowPadX` / `listRowPadY` / `listRowMinH` | 24 / 16 / 72 | Kanonisk listepadding og minstehøyde |
| `sheetPadding` / `sheetNarrowW` / `sheetWideW` | 48 / 880 / 1240 | Arkpadding og to arkbredder |
| `quickPanelW` / `quickPanelWideW` | 740 / 920 | Hurtigpanel i spiller (Tekst/Lyd/Utgave/Bilde) |

Fokusskala `1.03` på et `260 pt`-kort gir `3.9 pt` vekst per side (`x = 86.1 > 60`), innenfor `40 pt` kortmellomrom og `90 pt` sidemarg. Alle horisontale rader beholder `.scrollClipDisabled()`.

### 1.3 Typografi (`>= 22 pt` gulv, 9 tekstroller)

| Rolle | Størrelse / vekt | Design | Bruk |
| --- | --- | --- | --- |
| `heroSerif` | 64 semibold | serif | Innholdstittel i detalj-hero, ordmerket «Luna» på paring |
| `titleSerif` | 46 semibold | serif | Tittel i avspillingsteppet og i Handling-arket |
| `pageTitle` | 40 semibold | sans | Sidetittel på undersider, arktitler, overskrift i tom tilstand |
| `sectionTitle` | 34 semibold | sans | Hyllehoder, seksjoner i Innstillinger, tittel i spiller-OSD |
| `cardTitle` | 29 semibold | sans | Kort-, rad- og panelradtitler |
| `body` | 29 regular | sans | Handling og lengre tekst |
| `subtitle` | 25 medium | sans | Metadata, radundertekst, tider |
| `caption` | 23 medium | sans | Tellere, «Ferdig kl.», hint |
| `badge` | 22 semibold | sans | Kunst-badge, panel-badge |

- Ikonroller (`tabIcon` 24, `pillIcon` 22, `primaryPlayIcon` 24, `largeStatusIcon` 52, `pairingCode` 88) og pilleetiketter (`pillLabel` 25, `compactPillLabel` 23) holdes i `LunaThemeTypography.swift`, og `allFixedPointSizes` håndhever `22 pt`-gulvet (låst i `ArtworkPipelineAndThemeTests`).
- **Forbudt:** `.uppercased()` og `.tracking(...)` på synlig UI-tekst. Tall bruker `.monospacedDigit()`. Serif brukes **kun** til navn på innhold, ordmerket og seksjonstitler (`sectionSerif`); all annen chrome er sans.

### 1.4 Flater, kanter og fokusstil (`Nordic Cinema Lounge` / `LunaFocusStyle`)

| Nivå / Type | Hvile | Fokus / Radius / Kant | Skala & Glød |
| --- | --- | --- | --- |
| `espressoBase` (`#17130F`) + `AmbientBackdropView` | Lerret | – | – |
| `LunaListGroup` (`#211A14` `surfacePanel`) | r18 (`card`), `linenPrimary` 8 % kant | Skillelinjer `1 pt` `linenPrimary` 6 % innrykket `listRowPadX` | – |
| `LunaSheetContainer` (`#211A14`) | r24 (`panel`), `#D6B77A` 14 % kant | Flate rader på arket uten indre flater | – |
| Spilleroverlegg (`#211A14`) | r24 / r16 / pill, `#D6B77A` 14–16 % kant | Hurtigpanel, neste episode, error-ark, scrub-kort, statuspille | – |
| `.card` (plakat, backdrop, episode, «Se alle») | Kunst, r14, `warmSpecular` 8 % kant | Kunst 100 %, **`1.5 pt` `#D6B77A`** kant (`cardScale` `1.048`) | To-lags varm glød |
| `.control` (pille, fane, ikonsirkel, primær) | `#211A14`, `#B8A997` (primær: `#D6B77A`) | **`#292119`-flate + `1.5 pt` `#D6B77A`**, `#F4EBDD` (`hdrSafe`: 86 %) | `1.045`, varm glød (`glowBlur` 22) |
| `.control` destruktiv | `#211A14`, `terracottaAlert` (`#D97757`) | `#31221C`, `1.5 pt` `terracottaAlert`, `#F4EBDD` | `1.045`, terracotta-glød |
| `.listRow` & sidemeny | Ingen fyll (valgt sidemeny `#211A14`) | `#292119` (`#31221C` destruktiv) + 3 pt `#D6B77A`/`#D97757` venstrebjelke | `1.015`, varm glød |

- **OLED-skånsomme brytere (`LunaToggleSwitch`):** Påslått bryter bruker dempet bronse (`#705A38` hvile / `#866C44` fokus) med `#D6B77A` knapp; avslått bruker `#292119`-spor og `#B8A997`-knapp. Fokusert rad markerer med `#D6B77A`-glød/kant.
- **Valgt-tilstand (ikke fokusert):** Segmentpille bruker `#292119` + `1.0 pt` `#D6B77A` @ 32 % kontur + `#D6B77A`-tekst; listevalg bruker `champagneLight` @ 7 % + høyrestilt `checkmark`; toppfane bruker `#D6B77A`-prikk/understrek.
- **Bevegelse:** `LunaFocusStyle` `springResponse` `0.26` / `damping` `0.80`, `focusSelectDebounceMs` `180`.

### 1.5 Knapper, badges, lister, ark og tilstander

| Komponent | Spesifikasjon | Regel |
| --- | --- | --- |
| Primær (`.primary`) | Kapsel, 56 pt, `#211A14` hvile med `#D6B77A`-tekst/ikon (`#292119` + `1.5 pt` `#D6B77A` ved fokus) | **Maks én per skjerm eller ark; alltid `hdrSafe: true` i spiller** |
| Sekundær (`.glassPill`) | Kapsel, 56 / 48 pt, `#211A14` hvile / `#292119` fokus | Maks tre tekstknapper + ett `⋯` på handlingsrad; `badgeText` kun tall |
| `LunaIconButton` / `.subtleChip` | 56 pt sirkel (SF Symbol) / 48 pt flatefri teksthandling (`sandMuted`) | `⋯`, tøm søk, toppbar / «Tøm», «Nullstill filtre» |
| `LunaArtBadge` & formatmerker | Rammeløs `6 pt` micro-rektangel (`#292119` @ 88–92 %) | **Maks én `LunaArtBadge` per kort**; slanke formatmerker ved tittel |
| Lagringsnivå & NAS-bars | 8 pt prikk (`tierNvme` / `tierArchive`); Innstillinger bruker `#D6B77A` (NVMe) & `#B8A997` (Arkiv) | Ingen skive oppå kunst; maks tre formater |
| Fremdrift | 5 pt kapsel (`7 pt` / `9 pt` i spiller-tidslinje), spor `warmSpecular`, fyll `#D6B77A` | Kort viser kun når `2 % < p < 95 %`; spillerforheng uten kildepille |
| `LunaListGroup` & `LunaListRow` | `#211A14` r18-flate, min. 72 pt rad (24×16), `#F4EBDD` @ 6 % skillelinje | Seksjonshode `sectionTitle` `linenPrimary` + én metaverdi |
| `LunaSheetContainer` & Hurtigpanel | Ark `sheetPadding` 48 (`880` / `1240`), `#211A14` + `#D6B77A` @ 14 % kant; Hurtigpanel `960 pt` | Flate rader (`10 pt` radius); `hdrSafe: true` i spiller |
| `LunaInlineStateViews.swift` | `LunaLoadingRow`, `LunaEmptyState`, `LunaInlineError`, `LunaToast`, `PlayerStatusPill` (`#211A14`) | Venstrejustert fra `x = 80`; ingen forklarende avsnitt |

**Låste tvOS-tokendimensjoner (`design/tokens.json` → `platform.tvos`, regenereres med `./ops/bin/luna-design-tokens --sync`):**
`typography`: `heroSerif: 64`, `titleSerif: 46`, `pageTitle: 40`, `sectionTitle: 34`, `cardTitle: 29`, `body: 29`, `subtitle: 25`, `caption: 23`, `badge: 22` · `radius`: `chip: 12`, `poster: 16`, `card: 18`, `panel: 24`, `pill: 999` · `motion`: `focusSelectDebounceMs: 180`.

---

## 2. Siri Remote-fokuskart (invarianter)

| Fra | Handling | Til | Invariant |
| --- | --- | --- | --- |
| Toppbar | ↓ | Første kontroll ved `x = 90`: Hjem → første kort, Filmer/Serier → valgt sortering, Huskeliste → valgt fane, Søk → feltet, Innstillinger → valgt kategori | Fast |
| Første rad/kontroll | ↑ | Valgt fane (fokusbro) | Fast |
| Toppbar | → / ← | Bytter fane etter `180 ms` | Fast |
| Filterstripe | ↓ | Første kort i rutenettet; ved tomt rutenett → «Nullstill filtre» eller ingen bevegelse | Aldri dødt mål |
| Detalj: handlingsrad | ↑ / ↓ | ↑ ingen bevegelse / ↓ valgt sesong-pille → neste episode | Fast |
| Spiller (lerret) | ↓ / klikk | Viser OSD og fokuserer «Tekst» | Fast |
| Hurtigstripe | ↑ | Tilbake til lerret | Fast |
| Ark (`LunaSheetContainer`) | Meny | Lukker ark, fokus tilbake til utløser | Fast |
| Overalt | Spill/pause på kort | Spiller av (snarvei) | Fast |

**Fokusprinsipp:** Et fokusert element har aldri lavere visuell vekt enn et ufokusert element i samme synsfelt, tekst endrer seg ikke ved fokus, og ingen fokusmål klipper mot `90/60`-safe area etter skalering.

---

## 3. Akseptanseinvarianter (`31` opptak / `30` `PreviewScreenTarget`)

1. **Fokus:** Kun `LunaFocusStyle` (`1.048` / `1.045` / `1.015`) eller trykk-skala i `LunaChromelessButtonStyle` bruker `scaleEffect`.
2. **Dempet fokus & HDR-sikkerhet:** Ingen knapp eller påslått bryter bruker skrikende gult/hvitt fyll; fokusert kontroll bruker `#292119` + `1.5 pt` `#D6B77A`, og `Sources/Features/Player/` bruker aldri `#FFFFFF`, `Color.white` eller rå `linenPrimary` (kun `hdrSafeTextPrimary` / `hdrSafe: true`).
3. **Ren kinoscene:** `ResolvingCurtainView` viser ingen kilde-/lagringspille, og formatmerker bruker `6 pt` rammeløse rektangler.
4. **Typografi:** 9 tekstroller + ikonroller i `allFixedPointSizes` (`>= 22 pt`). Ingen `.uppercased()` eller `.tracking(` på synlig tekst.
5. **Størrelser:** To arkbredder (`880`/`1240`), to panelbredder (`740`/`920`), og vertikal rytme fra `sectionGap`/`headerGap`/`blockGap`/`gridRowGap`.
6. **Romnavn:** `roomName` forekommer i `Text(...)` bare i toppbaren og romvelgeren.
7. **Fokusflyt:** Fokuskartet i §2 holder på alle seks faner; ingen etikett endrer tekst ved fokus, og ingen tom tilstand mangler fokusmål.
8. **Porter & skjermparitet:** `./ops/bin/luna-check --agent` (`<= 700 LOC`, `0644`/`0755`) og `./scripts/test-core.sh --agent` passerer. Preview-sandkassen (`1920 × 1080`, `?guides=1`) og alle `30` `PreviewScreenTarget`-skjermer (+ `search-focused`, `tvos-vision`) rendrer uten clipping mot `90/60`-guidene.
