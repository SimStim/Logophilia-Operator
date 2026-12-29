# Operator — Graphics asset handoff

**Status:** supplied graphics in `art-src/` are integrated under `assets/`: Frank billboard (`better-call-frank.webp`), Frank headshot (`frank-headshot.webp` for Home and app icon), Frank portrait (`frank-portrait.webp` for About/quips/assisted badge), vault door (`vault-door.webp`), official Godot Engine icon (`godot-icon.png`, CC BY 4.0), CRT monitor overlay (`crt-monitor.webp`), bus-platforms terminal background (`bus-platforms.webp`) and terminal-indoors upper background (`terminal-indoors.webp`). **Remaining graphics assets are unfinished / pending offline art** — vehicles, tourists/tokens, HUD/UI icons and some chrome are still rendered by code as temporary placeholders. `art-src/` is the handoff source folder (excluded from exports); do not edit source files directly. Gameplay/logic does not depend on the placeholder style. Inkable vector/palette-mode art design and exported editable bases live in [`VECTOR_ART_PIPELINE.md`](VECTOR_ART_PIPELINE.md) and `art-src/vector/` (46 SVGs: tourists, six logical shapes, five vehicles, UI icons, Frank art, FX/chrome prototypes, wordmark + 6 manifests).

Brand typography is now JetBrains Mono Regular (Nerd Font Mono build subset to Latin-1 U+0000–00FF, no italics/slanted styles) for headings/navigation/labels and body/quips/score/license; its OFL license text is bundled under `assets/fonts/`.

**Header:** the Logophilia wordmark from sibling `../embers/app/src/main/res/drawable/app_logo_ink.xml` is converted to `assets/logophilia-logo.svg` (white paths, runtime-tinted) and drawn by `src/presentation/app_header.gd` as the notch-safe top title line `[Logophilia logo] <short name>` (`Operator` free / `Operator Galore` paid); the persistent top menu sits in a second row beneath it (`BoardLayout.header_metrics`), and the board layout cuts off the top of the queue panel so the lower waiting/parking/garage geometry keeps its original position and scale.

## Godot `.import` sidecar files

Godot creates `<asset>.import` next to every imported asset (e.g. `assets/better-call-frank.webp.import`, `assets/fonts/*.ttf.import`). They are generated import metadata, not source art: `source_file`/`dest_files` remap the asset to compiled files under `.godot/imported/`, `uid` identifies it as a resource, and `[params]` stores import settings. `.godot/` is gitignored cache; the `.import` sidecars belong next to their assets so Godot reimports consistently. `art-src/` has its own untouched sources and sidecars.

## Imported final graphics (`assets/`, derived from `art-src/`)

| Asset | Derived file | Size | Use |
| --- | --- | --- | --- |
| Billboard | `assets/better-call-frank.webp` | 1152×384 (3:1, lossless WebP) | Level-page queue billboard image (tap still calls Frank / hint) |
| Mascot headshot | `assets/frank-headshot.webp` | 541×553 (lossless WebP, alpha) | Home screen portrait; source for the app icon |
| Mascot portrait | `assets/frank-portrait.webp` | 648×864 (3:4, lossless WebP) | About page, Frank quip bubble, win-card assisted badge |
| App splash | `project.godot` (`boot_splash/bg_color`) | — | Plain monochrome background only (`boot_splash/show_image=false`, no image, no logo/text); theme dark background `#20324e`. |
| App icon | `assets/app-icon.png` | 512×512 PNG | Frank headshot on dark radial background; project/app icon (`application/config/icon`) |
| Vault door | `assets/vault-door.webp` | 512×512 (lossless WebP) | Interactive vault-door button in the Level-page queue area; triggers vaulting; confirm-dialog icon; suction target. Hidden on solved levels |
| Godot icon | `assets/godot-icon.png` | 1024×1024 PNG (official press-kit `icon_color.png`) | About page “Made with Godot” logo; CC BY 4.0 attribution in Licenses popover |
| CRT monitor | `assets/crt-monitor.webp` | 780×670 WebP (derived crop of `art-src/crt-monitor.webp`) | Overlay over garage section: opaque bezel/controls/LED + translucent screen glass through which vehicles and CRT scanlines show. BoardLayout maps screen aperture to the clipped vehicle viewport; old code-drawn frame removed |
| Bus platforms | `assets/bus-platforms.webp` | 1262×768 WebP (copied from `art-src/`) | Cover-filled center-section background (concrete upper parking area + lower bus lane). No painted parking boxes or rounded border; buses park on abstract bays over the concrete upper part |
| Terminal indoors | `assets/terminal-indoors.webp` | 1239×832 WebP (copied from `art-src/`) | Continuous cover-filled background behind both feed queues and waiting row (upper section), separated by a small gap from the center bus-platform piece. No rounded panel borders; waiting slots are borderless with no drawn background/border boxes |
| Logophilia wordmark | `assets/logophilia-logo.svg` | 480×480 SVG (source paths from sibling Embers `app_logo_ink.xml`) | Top title line beside the edition short name (`AppHeader.draw_title`, white paths tinted by active theme ink) |

## Brand fonts (`assets/fonts/`)

| Font | Files | Use |
| --- | --- | --- |
| JetBrains Mono Regular (Nerd Font Mono build, Latin-1 subset) | `jetbrains_mono_nerd_font_mono_regular_latin1.ttf` (+ `OFL-JetBrainsMono.txt`) | All UI text: headings/navigation/buttons/toggles/tier tabs/cards/badges/settings labels and body/quips/score/license text; upright regular only (no italic/slanted styles) |

The subset was extracted without modifying the source `/home/Ed/Downloads/JetBrainsMono/JetBrainsMonoNerdFontMono-Regular.ttf` (Nerd Fonts v3.5.0 archived JetBrains Mono v2.304): only Unicode `U+0000..U+00FF` (Latin-1 code page; ~88 KB) is retained. About → Licenses lists the JetBrains Mono attribution and Open Font License notice (full OFL text bundled). `src/themes/fonts.gd` centralizes font loading/access.

## Recommended Godot file formats

| Use | Best format | Notes |
| --- | --- | --- |
| UI icons, buttons, bunny/quip face, tokens, sprites needing transparency/crisp edges | **PNG** (lossless, sRGB, straight alpha) | Godot imports natively; keep lossless/import default for small UI; 2×–3× target display resolution. |
| Large opaque or semi-transparent art (billboards, backgrounds, panels, tourist/vehicle sprites) | **WebP** (lossless for crisp art/text, lossy high quality for photos/backgrounds) | Smaller than PNG; native Godot 4 import, supports alpha. Good default for larger images. |
| Opaque full-bleed photos/illustrations with no transparency | **JPEG** (quality ≥ 90) | Fine for opaque billboard/background art; avoid JPEG for icons/text/UI because of edge ringing and no alpha. |
| Simple vector icons/logo | **SVG** | Godot imports/rasterizes; verify at target size. Not ideal for complex painted art. |
| Fonts | **TTF/OTF** with OFL/license text beside them | Import as FontFile resources; bundle license files and expose attribution/license text in About. |

General: provide 2×–3× the logical placement size (logical viewport is 720 wide; target phones ~1080×2400), do not premultiply alpha, and keep text as a separate localization overlay when possible (or provide generous clear space for localized text). If an asset is intended to be recolored by logical colour, prefer the palette-mode raster workflow (reserved semantic palette entries, all other colours baked) or neutral art + separate ink-mask layer over baking per-colour whole sprites; see [`VECTOR_ART_PIPELINE.md`](VECTOR_ART_PIPELINE.md).

## Current code-drawn placeholders and placement contract

- **“Better Call Frank” billboard** — final art `AssetArt.FRANK_BILLBOARD` drawn by `FrankArt.draw_billboard` in `BoardLayout.queue_billboard_rect(queue_rect)` beside the vault door; queue columns/tokens fill the whole queue panel behind it. Pointer hit rect stays `BoardView.frank_billboard_rect()`.
- **Vault door** — final art `AssetArt.VAULT_DOOR` drawn by `BoardView._draw_vault_door` in `BoardLayout.queue_vault_door_rect(queue_rect)` (hidden when solved), also used in the vault confirmation dialog.
- **Frank mascot headshot/portrait** — final art `AssetArt.FRANK_HEADSHOT` on Home and (composed on a dark radial background) `assets/app-icon.png` as the app icon; `AssetArt.FRANK_PORTRAIT` is shown on About, Frank quip bubble, and win-card assisted badge. Startup splash is a plain monochrome background only (no Frank image, logo or text).
- **Godot icon** — `assets/godot-icon.png` shown on About; MIT + CC BY 4.0 attribution in Licenses.
- **CRT monitor** — final art `AssetArt.CRT_MONITOR` drawn by `CrtMonitorView` above the garage vehicle layer and `GarageFxView`; `BoardLayout.garage_monitor_source_rect`/`garage_screen_rect` cover-fit the cropped 780×670 art into `garage_rect` and map its translucent screen aperture into board space for vehicle clipping/scaling. Old code-drawn bezel/screen/LED/vent frame removed; `GarageFxView` still draws code-drawn scanlines/vignette/glass sheen (placeholder).
- **Board upper & center backgrounds** — final art `AssetArt.TERMINAL_INDOORS` covers the combined feed/waiting upper region (`_draw_upper_background`), and `AssetArt.BUS_PLATFORMS` covers the center `parking_rect` (`_draw_terminal_panel`) with a small separation gap. No rounded panel borders, no parking-box polygons/lane markings, no per-column queue guide boxes, no waiting-slot boxes; buses/tourists stand directly on the art.
- **Vehicles (all 5 types, all colours, arbitrary rotation)** — `VehicleView` top-down placeholder; core footprint proportions: car 170×75, minibus 210×85, coaster 250×95, long_bus 290×100, double_decker 330×110. Garage and terminal display scales are independent; terminal approach lane height targets widest bus width 110 +25% =137.5 logical px with platform zone unchanged. Final sprites need unambiguous front/rear cues.
- **Tourists** — `TokenArt.draw_tourist` / `draw_ink_shape`: neutral head/body/hair plus logical-colour ink shape; theme-aware ink colours/shapes in `src/themes/default_palette.gd`. Queue token diameter is 44 logical px; waiting-row tokens scale to slot height/width. Refill animation: the feed queue has no slide animation — a feed request immediately removes the queue front and shifts the queue down one step, while that front token flies (concurrently with other tourist flights) into the waiting slot.
- **UI chrome/icons** — `OverlayView` (HUD icons, win/fail/settings/about/confirm/vault icons, result panel, star/restart icons), `level_select_view.gd` (star-only tier tabs, scrollable cards/loading spinner/locks/vault emblem), `GarageFxView` (scanlines/vignette/reflection), `VehicleView` hint ring, `CrtMonitorView` wrapper remain code-drawn placeholders except integrated art above.
- **Themes** — Light (Pearled Ivory), Dark (Bright Cobalt), C=64 (exact Pepto palette: blue BASIC background/light-blue border/exact accents) and ZX Spectrum (exact palette: black ink on bright white/exact accents) are implemented in `src/themes/default_palette.gd` with System/Light/Dark/C=64/ZX Spectrum selection; retro themes never shade/lighten/alpha-blend palette colours. Accessibility Font size (5 TeX-like levels via `Fonts.FONT_SCALE`) scales all UI text. Themes change colours/text, not gameplay or level data.
- **Import location:** derived/final imported graphics live under `assets/` with Godot `.import` sidecars; untouched originals remain in `art-src/` (excluded from exports).
