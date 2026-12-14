# Luna tvOS: Lampelys 4K v2 komponentstandard (10-foot UI)

> **Gjelder:** Luna `v4.5.0` (`tvOS 26.0`, `1920×1080` / 4K `@2x`) på Apple TV 4K (A19, 8 GB RAM, 128 GB NVMe, Wi-Fi 7) i to låste rom: **`Stua`** (HDR10+ `5.1.2` `living`) og **`Kjellerstua`** (Dolby Vision Profile 7 FEL `7.1.4` `cinema`).
> **Dekning:** `30` skjermer i `PreviewScreenTarget` (`31` opptak inkl. `search-focused`; `6` standard i `.github/workflows/tvos-vision.yml`: `home,catalog,library,details,player-osd,settings`). Kalibrerte paper-white HDR-undertekster (`1.0×`/`0.88×`/`0.78×` + single-pass GPU-skygge), `0-RTT` prewarm (`180 ms`), og mid-stream failover (`10 s`/`14 s`, maks 2 forsøk).
> **Søsterdokument:** `LunaCore` iPhone-PWA-designsystem (eget repo). Samme prinsipper: maks én ramme, én variant per komponenttype, maks én badge, ingen forklarende undertitler.

---

## 1. Kanonisk Lampelys tvOS-komponentstandard

### 1.1 Grunnregler («Én app, én hånd»)

1. **Gull betyr fokus.** Bronsefyll (`playFocusGradient`) er forbeholdt kontrollen som har Siri Remote-fokus. Primærhandlingen skiller seg ut i hvile med gullikon, semibold-etikett og plassering først, ikke med gullfyll.
2. **Maks én ramme.** En synlig flate ligger maks ett nivå under siden: side › gruppe/ark. Inne i en gruppe tegnes ingen nye flater eller kanter (unntak: kunst, fokus og tekstfelt).
3. **Maks én badge per kort eller rad**, og bare for unntak («I kveld», «Fra iPhone», «Neste», dato for kommende). Tekniske formater og lagring er tekst, ikke piller.
4. **Ingen forklarende undertitler.** Tittelen bærer meningen; undertekst brukes kun til **data** (verdi, utstyr, språk/format), på én linje (`<= 60` tegn).
5. **Romnavnet vises bare i toppbaren** (`LunaTopBarView`) og i romvelgeren i Innstillinger.
6. **Sidetittel bare når toppbaren er skjult** (undersider som «Drama · Filmer» og «Se alle»). Rotfanene har ingen sidetittel.
7. **Inngang på x = 90.** Pil ned fra toppbaren lander alltid på den første kontrollen ved venstre sidemarg (`LunaTopBarView`). Tomme og feilende tilstander er venstrejusterte slik at inngangen alltid treffer et mål.
8. **Tekst endrer seg aldri ved fokus.** Etikett, bredde og linjebryting er like i hvile og ved fokus; fokus endrer kun farge, fyll, skala og glød.

### 1.2 Rutenett, safe area og rytme (`1920 × 1080 pt`, `4K = @2x`)

| Token (`platform.tvos.dimensions`) | Verdi | Bruk |
| --- | ---: | --- |
| `gutter` | 90 | Action-safe horisontalt (6 × 260 + 5 × 36 = 1740) |
| `safeTop` / `safeBottom` | 60 / 60 | Topp-/bunnmarg (`LunaTopBarView` fra `top: 60`) |
| `contentTop` / `subpageTop` | 162 / 60 | Innholdsstart under toppbar (60 + 56 + 14 + 32) / undersider |
| `sectionGap` / `headerGap` / `blockGap` / `gridRowGap` | 32 / 16 / 24 / 32 | Vertikal rytme mellom hyller, hoder, filtre og rutenett |
| `gridPosterW × H` (`gridCardGap`) | 260 × 390 (36) | 6-kolonners rutenett |
| `posterW × H` (`cardGap`) | 280 × 420 (40) | Horisontal plakatrad (sjette plakat stikker frem); hylle = rolig kunst (`showRestingTitle: false`), rutenett = titler |
| `backdropW × H` / `episodeW × H` | 520 × 293 / 420 × 236 | Landskapskort og episodekort |
| `controlH` / `compactControlH` / `iconButton` | 56 / 48 / 56 | `.regular`, `.compact` (filter, sesong, spillerstripe) og ikonsirkel |
| `listRowPadX` / `listRowPadY` / `listRowMinH` | 24 / 16 / 72 | Kanonisk listepadding og minstehøyde |
| `sheetPadding` / `sheetNarrowW` / `sheetWideW` | 48 / 880 / 1240 | Arkpadding og to arkbredder |
| `quickPanelW` / `quickPanelWideW` | 740 / 920 | Hurtigpanel i spiller (Tekst/Lyd/Utgave/Bilde) |

Fokusskala `1.03` på et `260 pt`-kort gir `3.9 pt` vekst per side (`x = 86.1 > 60`), innenfor `36 pt` kortmellomrom og `90 pt` sidemarg. Alle horisontale rader beholder `.scrollClipDisabled()`.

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
- **Forbudt:** `.uppercased()` og `.tracking(...)` på synlig UI-tekst. Tall bruker `.monospacedDigit()`. Serif brukes **kun** til navn på innhold og ordmerket; all chrome er sans.

### 1.4 Flater, kanter og fokusstil (`LunaFocusStyle` / `lunaFocusSurface`)

| Nivå / Type | Hvile | Fokus / Radius / Kant | Skala & Glød |
| --- | --- | --- | --- |
| `Surface.canvas` + `AmbientBackdropView` | Lerret | – | – |
| `Surface.lv1` (listegrupper) | r18 (`card`), toppkant `Edge.top1` | Skillelinjer `1 pt` `Edge.divider` innrykket `listRowPadX` | – |
| `Surface.sheet` (ark) | r24 (`panel`), toppkant `Edge.top1` | Flate rader på arket uten indre flater | – |
| `Surface.glass` (spilleroverlegg) | r24 / pill, toppkant + `pureBlack` 0,6-skygge | Hurtigpanel, neste episode, statuspille (ingen 1 pt kant) | – |
| `.card` (plakat, backdrop, episode, «Se alle») | Kunst 90 %, r16 plakat / r18 landskap, ingen kant | Kunst 100 %, **`2.5 pt` `amber`** innvendig kant (`glowBlur: 0`) | `1.03`, ren kant uten ytre glød |
| `.control` (pille, fane, ikonsirkel, primær) | `surfaceRaised`, `moonlight` (fane: transparent, `muted`) | **`playFocusGradient`-fyll**, `Text.onAccent`, ingen kant | `1.02`, ren fyllflate (`glowBlur: 0`) |
| `.control` destruktiv | `surfaceRaised`, `coral`, ingen kant | `Status.dangerBg`, 2 pt `coral` 85 % | `1.04`, ingen glød |
| `.listRow` (rader, felt, sidemeny) | Ingen fyll (felt: `surfaceRaised`) | `surfaceSelected` + 3 pt gull venstremarkør, ingen ramme | `1.0`, ingen glød |

- **Ingen `strokeBorder` i hvile** på flater, piller, badges, paneler eller rader (kun fokus, primærknappens hårstrek og tekstfelt).
- **Valgt-tilstand (ikke fokusert):** Pille i gruppe bruker `surfaceSelected` + `linen` (ingen `Accent.soft`/kant); liste valg bruker ett høyrestilt `checkmark` (24 pt SF Symbol i `amber`); toppfane/sidemeny bruker `linen` + 22×2,5 gull understrek eller gullikon; av/på bruker høyrestilt «På» (`linen`) / «Av» (`muted`) i `caption` bold.
- **Bevegelse:** `focusSpringResponse` `0.32` / `damping` `0.86`, `focusSelectDebounceMs` `180`.

### 1.5 Knapper, badges, lister, ark og tilstander

| Komponent | Spesifikasjon | Regel |
| --- | --- | --- |
| Primær (`.primary`) | Kapsel, 56 pt, `play.fill` i `amber` + `linen` semibold, hårstrek `Accent.border` | **Maks én per skjerm eller ark** |
| Sekundær (`.glassPill`) | Kapsel, 56 / 48 pt, valgfritt ikon + etikett | Maks tre tekstknapper + ett `⋯` på handlingsrad; `badgeText` kun tall |
| `LunaIconButton` / `.subtleChip` | 56 pt sirkel (SF Symbol) / 48 pt flatefri teksthandling (`moonlight`) | `⋯`, tøm søk, toppbar / «Tøm», «Nullstill filtre» |
| `LunaArtBadge` | Kapsel, `Surface.badgeScrim`, ingen kant, `badge` 22 `linen`, 12×6 padding, øverst v. 14 pt | **Maks én per kort**; sett = kun `checkmark` i `emerald` |
| Lagringsnivå & formater | 8 pt prikk (`tierNvme` fylt / `tierArchive` ring) foran undertekstlinjen; formater i `subtitle` `muted` (` · `) | Ingen skive oppå kunst; maks tre formater |
| Fremdrift | 6 pt kapsel, spor `Edge.progressTrack`, fyll `amber`, 14 pt fra kant | Vises kun når `2 % < p < 95 %` |
| `LunaListGroup` & `LunaListRow` | Nivå 1-flate r18, min. 72 pt rad (24×16), ledende 24 pt SF Symbol + tittel + dataundertekst + én høyreverdi | Seksjonshode `sectionTitle` `linen` (`headerGap` 16) + én metaverdi eller «Tøm» |
| `LunaSheetContainer` & Hurtigpanel | Ark `sheetPadding` 48 (`sheetNarrowW` 880 / `sheetWideW` 1240), `pageTitle` + maks én metalinje, `onExitCommand`; Hurtigpanel `Surface.glass` (740 / 920) | Flate rader uten egen bakgrunn; grupper skilt med `caption` `muted` |
| `LunaInlineStateViews.swift` | `LunaLoadingRow` (48 pt, gutter-justert), `LunaEmptyState` (64 pt maskot + `pageTitle` + maks én sekundær), `LunaInlineError` (8 pt `coral` + `body` `linen` + «Prøv igjen»), `LunaToast` (nederst v. 90/60, 4 s), `PlayerStatusPill` (øverst midt y 60, kø) | Venstrejustert fra `x = 90`; ingen forklarende avsnitt |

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

1. **Fokus:** Kun `LunaFocusStyle` eller trykk-skala i `LunaChromelessButtonStyle` bruker `scaleEffect` (`1.0` / `1.02` / `1.03`).
2. **Gull = fokus:** Ingen ufokusert kontroll har `playFocusGradient`- eller `primaryAmberGradient`-fyll; `amber` brukes kun til fokus, primærikon, valgt-hake, fremdrift og scrubbing.
3. **Én ramme:** Ingen `strokeBorder` på flater i hvile i `Sources/Features/**`, unntatt primærens hårstrek og tekstfeltet.
4. **Typografi:** 9 tekstroller + ikonroller i `allFixedPointSizes` (`>= 22 pt`). Ingen `.uppercased()` eller `.tracking(` på synlig tekst.
5. **Størrelser:** To arkbredder (`880`/`1240`), to panelbredder (`740`/`920`), og vertikal rytme fra `sectionGap`/`headerGap`/`blockGap`/`gridRowGap`.
6. **Romnavn:** `roomName` forekommer i `Text(...)` bare i toppbaren og romvelgeren.
7. **Fokusflyt:** Fokuskartet i §2 holder på alle seks faner; ingen etikett endrer tekst ved fokus, og ingen tom tilstand mangler fokusmål.
8. **Porter & skjermparitet:** `./ops/bin/luna-check --agent` (`<= 700 LOC`, `0644`/`0755`) og `./scripts/test-core.sh --agent` passerer. Preview-sandkassen (`1920 × 1080`, `?guides=1`) og alle `30` `PreviewScreenTarget`-skjermer (+ `search-focused`, `tvos-vision`) rendrer uten clipping mot `90/60`-guidene.
