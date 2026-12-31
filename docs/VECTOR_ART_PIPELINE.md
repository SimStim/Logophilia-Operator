# Operator — Inkable vector art pipeline

**Status (2026-12-31):** design guide + base SVG exports under
`art-src/vector/`. Runtime now uses integrated raster vehicles (`VehicleView`),
raster manuscript tourist tokens (`TokenArt`), and Font Awesome Free 7.3.1
Solid UI icons via `src/themes/icons.gd` (`IconArt`); the exported SVGs remain
editable bases/reference art and are not wired into runtime. `GarageFxView`
and UI chrome effects remain code-drawn.

Two authoring/output approaches are documented:

1. **Palette-mode raster (preferred lightweight approach)** — one raster asset
   per object with a small reserved palette header that maps selected colours
   to semantic functions (`background`, `ink_primary`, etc.); all other
   colours stay baked as authored. See the section below.
2. **Layered SVG masks (alternative)** — named vector layers compiled to
   white-on-transparent masks plus manifests. This gives the finest per-region
   control, but is heavier to author/maintain and uses more draw calls per
   object. The exported `art-src/vector/` bases correspond to this approach
   and remain useful as tracing/reference material.

## Preferred lightweight approach: palette-mode raster

A palette-mode raster asset is a single PNG/WebP painted in a controlled
palette. A few palette entries are reserved for semantic functions; everything
else remains fixed artwork exactly as painted.

For example:

- entry 0 = `background` → `Palette.BACKGROUND`
- entry 1 = `ink_primary` → `Palette.ink(color_id)` (inkable logo/roof/shirt)
- entry 2+ = fixed authored colours, left untouched at runtime

This avoids layer stacks, per-layer manifests, and multiple draw calls while
keeping logical recolouring and themes simple. One asset is one texture (or
two with the anti-aliased option below) and one draw call.

### Global reserved palette header

Use a shared reserved palette header so every artist/asset uses the same
function slots (unused slots are simply skipped):

| Entry | Function | Runtime value |
|---:|---|---|
| 0 | `background` | `Palette.BACKGROUND` |
| 1 | `ink_primary` | `Palette.ink(color_id)` |
| 2 | `ink_on` | `Palette.ON_INK` |
| 3 | `neutral_body` | `Palette.NEUTRAL_BODY` |
| 4 | `neutral_dark` | `Palette.NEUTRAL_DARK` |
| 5 | `neutral_mid` | `Palette.NEUTRAL_MID` |
| 6 | `skin` | `Palette.SKIN` |
| 7 | `hair` | `Palette.HAIR` |
| 8 | `white` / foreground | `Palette.WHITE` |
| 9 | `accent` | `Palette.ACCENT` |
| 10 | `gold` | `Palette.GOLD` |
| 11+ | fixed art colours | Exactly as authored |

Ship a shared `art-src/palette/operator.gpl` (GIMP/Aseprite palette) so the
reserved entries are visible and named while painting. A small
`palettes.json` maps entries to roles.

A function may also claim a **set of entries** (for example entries 0–3 all
map to `background`). That allows a small authored preview ramp or anti-alias
variants while retro themes flatten the whole set to one exact palette colour.

Keep the reserved count small. Only assign a slot to something that must vary
by theme or logical colour; bake glass, headlights, trim, texture, etc. as
fixed colours unless a theme needs to override them.

### Godot implementation

Godot does not preserve PNG palette indices after import, so palette mode is
implemented with a tiny build step and/or shader:

**Option A — direct key-colour shader (simplest).**

- Author with exact reserved RGB key colours (or palette entries converted to
  exact keys).
- One texture per asset.
- A shared `ShaderMaterial` compares sampled RGB to reserved keys and replaces
  them with palette uniforms from `Palette`.
- Works best for crisp/pixel-style art or straight-alpha edges where keys are
  only anti-aliased against transparency. Avoid semi-transparent blending
  between a reserved colour and a fixed colour (linear filtering/mipmaps can
  create fringes).

**Option B — build-generated base + function mask (recommended for smooth raster).**

The artist still edits **one** palette-mode raster. A build tool (e.g.
`tools/build_palette_art.py`) reads the indexed/palette image and outputs:

- `base.png` — fixed colours and silhouette alpha.
- `functions.png` — packed coverage channels for up to 4 reserved functions.
- `asset.json` — channel → function/role mapping if it differs from the global
  header.

Runtime uses one shared `ShaderMaterial` sampling both textures:

```glsl
// concept
vec4 base = texture(base_tex, UV);
vec4 mask = texture(function_tex, UV);
vec3 rgb = base.rgb;
rgb = mix(rgb, palette_color_for_channel_0, mask.r);
rgb = mix(rgb, palette_color_for_channel_1, mask.g);
// ...
// output rgb with base.a / silhouette alpha
```

This keeps anti-aliasing clean and still uses one draw call per asset. Assets
with more than four reserved functions can use a second mask texture or keep
neutral details fixed. Simple single-role UI icons need no shader: export a
white mask/single-channel alpha texture and tint with `Palette.WHITE`.

### Logical shapes, themes, and constraints

- **Logical shapes stay separate.** A palette slot makes a region inkable with
  the logical colour, but does not encode shape. Keep the small shared shape
  overlay (existing vector shapes, or six tiny palette masks) drawn at the
  asset anchor, so colour is never the only cue.
- **Retro themes stay exact.** Reserved slots pull directly from `Palette`;
  C64/ZX use exact hex values and never shade/lighten/alpha-blend them. Fixed
  colours deliberately stay as painted in every theme — if a fixed detail
  should be hidden or remapped in a retro theme, give it a function slot or
  mark it optional in the asset mapping.
- **One raster = one draw call** (or two texture samples with Option B), which
  is better for battery than drawing 5–15 layer masks per vehicle/tourist.
- The exported `art-src/vector/` SVGs remain useful as tracing/reference bases
  for painting the first raster pass; they do not have to become the runtime
  pipeline.
- **No per-layer manifest** is needed — only the global reserved palette table
  plus optional per-asset mapping for special cases.
- Source masters stay under `art-src/palette/` (excluded from exports);
  generated runtime textures/manifests live under `assets/art/` (shipped).

## Goal and core rule (layered SVG alternative)

The goal is to replace the current code-drawn placeholder designs with
editable **vector SVG masters** that offer better artistic control while
remaining **inkable**:

- Gameplay supplies a generic logical `color_id` (`color-1`…`color-6`); visible hues are assigned centrally in `Palette.COLOR_VISUALS`.
- Art provides neutral layers, ink regions, and optional logical-shape anchors.
- Themes remap a neutral palette and logical ink colours without changing
  gameplay or level data.

Godot's SVG importer rasterizes an SVG into a single `Texture2D` and does not
expose named SVG layers at runtime. Do **not** rely on importing one SVG and
recoloring subpaths directly. True runtime vector rendering would require
custom SVG-path/mesh rendering or a third-party renderer and is not recommended
for battery/simplicity. Keep editable SVG sources separate, and let a build
step derive inkable layers/masks.

Recommended model:

1. **Authoring master**: layered SVG in `art-src/vector/` (excluded from
   exports). Layers are named and carry semantic palette roles.
2. **Build output**: flat white-on-transparent masks (PNG/WebP) plus a manifest
   in `assets/art/` (shipped).
3. **Runtime**: draw each mask tinted with the palette colour for its role,
   then overlay the logical shape at the manifest anchor.

## 1. Authoring model

For each inkable asset, the source SVG contains **flat, named layers/groups**.
Their visual fill colour is only a preview; the layer role decides the runtime
palette colour. Avoid gradients, blur, soft shadows, or semi-transparent shading
inside inkable layers.

Recommended role vocabulary:

| Role | Runtime colour |
|---|---|
| `neutral_body` | `Palette.NEUTRAL_BODY` |
| `neutral_dark` | `Palette.NEUTRAL_DARK` |
| `neutral_mid` | `Palette.NEUTRAL_MID` |
| `skin` | `Palette.SKIN` |
| `hair` | `Palette.HAIR` |
| `ink_primary` | `Palette.ink(color_id)` |
| `ink_on` | `Palette.ON_INK` for symbols/details on ink |
| `white` / `accent` / `gold` | Corresponding palette token |
| `glass`, `headlight`, `taillight`, `exhaust`, `sign` | Fixed detail roles, mapped per theme |

The fixed-detail roles matter for C64 and ZX Spectrum: each theme should map or
hide them using only its exact palette colours. No baked `#13212e` glass
colours should leak into retro themes.

### Legacy derived roles in the exported placeholder bases

The current `VehicleView` placeholder uses a few derived shades in non-retro
themes. The exported vehicle SVGs record these as distinct optional roles so
that they can be mapped safely without violating the exact-palette retro rule:

| Role | Normal Light/Dark themes | Retro themes |
|---|---|---|
| `ink_outline` | `ink.darkened(0.32)` | `Palette.NEUTRAL_DARK` (no shading) |
| `ink_highlight` | `ink.lightened(0.08)` | `Palette.ink(color_id)` (flat) |
| `neutral_body_shade` | `NEUTRAL_BODY.darkened(0.12)` | `Palette.NEUTRAL_BODY` (flat) |
| `neutral_mid_shade` | `NEUTRAL_MID.darkened(0.28)` | `Palette.NEUTRAL_MID` (flat) |
| `neutral_body_highlight` | `NEUTRAL_BODY.lightened(0.08)` | `Palette.NEUTRAL_BODY` (flat) |

New retro-safe art should prefer the flat roles above and avoid derived shades
altogether; the extra roles exist to reproduce the current placeholder art
faithfully and can be retired as art is redrawn.

### Layer IDs, `data-role`, and draw order

Each top-level `<g>` is one draw-order layer. The exporter uses:

- `id`: unique layer ID used by manifests/tools.
- `data-role`: palette role name from the tables above.
- `data-dynamic="logical_shape"`: replaced or overlaid at runtime by the
  selected logical shape.
- `data-preview-opacity`: documents that the placeholder used alpha in normal
  themes and the preview opacity should not be baked into retro masks.

A role may be split across multiple layers when needed to preserve z-order
(for example body fill, roof ink, pods in `neutral_body_shade`, then outline
details). A manifest maps each layer ID to its role in order.

Author in the same design coordinates as gameplay:

- **Vehicles**: `viewBox="0 0 <length> <width>"` using exact footprint sizes,
  origin centre, **front pointing +X**.
- **Tourists**: `viewBox="0 0 100 100"`, token centred at `(50,50)`, circular
  safe area.
- **Icons**: a consistent grid such as `0 0 24 24` or `0 0 64 64` (current
  exported UI icons use `0 0 64 64`).

Vehicle example:

```xml
<svg viewBox="0 0 330 110">
  <g id="neutral_body" data-role="neutral_body">...</g>
  <g id="ink_primary" data-role="ink_primary">...</g>
  <g id="neutral_dark" data-role="neutral_dark">...</g>
  <g id="glass" data-role="glass">...</g>
  <g id="headlight" data-role="headlight">...</g>
  <g id="taillight" data-role="taillight">...</g>
  <g id="sign" data-role="sign">...</g>
</svg>
```

Layer order is draw order. The artist can paint these using Light theme colours
for visual clarity, but the build ignores RGB values and converts each named
layer into a **white-on-transparent mask**. Runtime then multiplies each mask
by the current palette role:

```gdscript
draw_texture_rect(mask, rect, false, role_color)
```

Because the mask is white and only carries alpha, the output is the exact
palette colour with clean antialiased edges and no hidden lightening or
mixing — including C64/ZX.

## 2. Keep logical shapes separate

A vehicle roof or tourist shirt should not bake in six symbol variants. Instead,
reserve an **ink symbol anchor** in the manifest:

```json
"anchors": {
  "ink_symbol": {
    "center": [0.42, 0.18],
    "size": [0.12, 0.64],
    "role": "ink_on"
  }
}
```

At runtime an `InkArt` helper draws the neutral and ink masks, then draws the
current `Palette.shape(color_id)` at that anchor — currently the procedural
shape helper, later optionally replaced by vector symbol masks
(`shapes/circle.svg`, `shapes/square.svg`, …).

For tourists, you can either:

- keep the current convention where the **ink garment itself takes the
  logical shape** (circle/square/triangle/etc.), or
- make `ink_primary` an arbitrary shirt patch and reserve an `ink_symbol`
  anchor for the shape overlay.

Either way, every logical colour must still carry its distinct shape, not just
its hue.

## 3. Suggested file layout

Keep masters in `art-src/` (already excluded from exports), generated runtime
art in `assets/art/`:

```text
art-src/vector/
  tourists/tourist.ink.svg
  vehicles/car.ink.svg
  vehicles/minibus.ink.svg
  vehicles/coaster.ink.svg
  vehicles/long_bus.ink.svg
  vehicles/double_decker.ink.svg
  shapes/circle.svg
  shapes/square.svg
  ...
  manifests/
    tourist.json
    vehicle_car.json
    ...

assets/art/
  tourists/tourist/
    neutral_body.png
    skin.png
    hair.png
    ink_primary.png
    manifest.json
  vehicles/double_decker/
    neutral_body.png
    glass.png
    ...
    manifest.json
```

A manifest describes the layers and anchors:

```json
{
  "id": "tourist",
  "source": "tourists/tourist.ink.svg",
  "designSize": [100, 100],
  "viewBox": [0, 0, 100, 100],
  "exportScale": 4,
  "layers": [
    {"svgId": "neutral_body", "role": "neutral_body"},
    {"svgId": "skin", "role": "skin"},
    {"svgId": "hair", "role": "hair"},
    {"svgId": "ink_primary", "role": "ink_primary", "dynamic": "logical_shape"}
  ],
  "anchors": {
    "ink_symbol": {
      "center": [50, 70],
      "size": [48.4, 48.4],
      "role": "ink_on"
    }
  }
}
```

`exportScale` is relative to design units: for example a tourist at `4×` is a
`400×400` mask, a car at `3×` is `510×225`. Choose enough to cover the largest
physical display size; pre-rasterized masks stay cheap and battery-friendly.

## 4. Build pipeline

A small `tools/build_art.py` (or headless Godot tool) can:

1. Read each SVG and manifest.
2. Export each named layer via Inkscape CLI or `resvg`/`cairosvg` using
   `export-id-only`.
3. Normalize the exported layer to white RGB while preserving alpha.
4. Write mask PNGs + manifest into `assets/art/`.
5. Optionally generate a contact sheet showing every asset under Light, Dark,
   C64 and ZX.

Use PNG or lossless WebP for masks. Since masks are mostly single-colour
silhouettes, they compress very well.

Add a validation pass that checks:

- every manifest role exists in the palette role registry;
- every SVG layer is either mapped or intentionally ignored;
- inkable layers contain no gradients/filters/unexpected opacity;
- masks are non-empty and stay inside the design box;
- ink coverage and symbol size remain legible at the smallest on-screen size
  (`44` logical px for queue tourists).

## 5. Runtime integration

Introduce one helper, e.g. `InkArt`:

```gdscript
InkArt.draw_asset(canvas, "vehicle.double_decker", body_rect, color_id)
InkArt.draw_asset(canvas, "tourist", token_rect, color_id)
```

`Palette.role_color(role, color_id)` centralizes the mapping:

- `ink_primary` → `Palette.ink(color_id)`
- `ink_on` → `Palette.ON_INK`
- neutral roles → existing palette tokens
- fixed detail roles → theme-specific tokens/overrides
- legacy derived roles → shaded in normal themes, flat/exact in retro themes

Then replace `TokenArt.draw_tourist()` and the body portion of
`VehicleView._draw()` incrementally. Keep the current procedural drawing as the
fallback whenever a manifest/mask is missing, so one asset can be migrated at a
time without breaking tests or gameplay.

The `VehicleView` sizing, hint ring, garage/terminal fitting and pose rotation
can stay exactly as they are — it just draws the asset into its existing `body`
rect.

## 6. Theme exactness (C64 / ZX Spectrum)

- Inkable layers must resolve through palette roles, never hardcoded colours.
- In retro themes (`Palette.is_retro()`), fixed-detail roles must map to exact
  palette values or be hidden via manifest/theme flags; no shading, alpha
  blending, or luminosity changes are applied to palette colours.
- Optional detail/shade layers should be marked optional in the manifest so
  retro themes can omit or flatten them.
- The logical shape overlay remains mandatory in every theme so colour is
  never the only carrier of meaning.

## 7. One important performance note

For the first version, drawing one mask per layer is the simplest and cleanest.
A tourist with 4–5 layers means 4–5 draw calls per token. If profiling ever
shows that matters on low-end phones, pack up to four masks into the RGBA
channels of one texture and add a tiny shader that composites them with palette
uniforms. Do not start there — get the vector authoring and mask pipeline right
first.

## 8. Validation and tests

When the pipeline is wired in:

- Automated export validation for role coverage, missing layers, empty masks,
  bounds and prohibited SVG features on inkable layers.
- Unit/UI tests draw each asset under Light, Dark, C64 and ZX for all logical
  colours; verify only ink roles change with `color_id`, neutral roles never
  become tinted by logical colour, and retro outputs contain only exact palette
  hex values.
- Check readability at the smallest display sizes, especially queue tourists
  (`44` logical px) and garage vehicles.
- Visual contact sheet auto-generated under `art-src/` or `/tmp` for review; not
  shipped in exports.

## 9. Current exported vector bases (`art-src/vector/`)

These files were exported on 2026-12-26 from the current code-drawn
placeholders (and the existing vector logo). Preview colours use Light theme
tokens; `data-role` / `data-dynamic` attributes carry the inkable metadata.
They are editable bases/reference art, not wired to runtime.

| Location | Contents | Notes |
|---|---|---|
| `tourists/tourist.ink.svg` | Neutral body, skin, hair, dynamic ink shirt | `viewBox 0 0 100 100`; circle is a placeholder for the logical shape |
| `shapes/*.svg` | `circle`, `square`, `triangle`, `diamond`, `hexagon`, `cross` | `viewBox 0 0 100 100`, role `ink_primary`, `data-dynamic="logical_shape"` |
| `vehicles/*.ink.svg` | `car`, `minibus`, `coaster`, `long_bus`, `double_decker` | Exact footprint viewBoxes (`170×75` … `330×110`), front = +X, full direction features and ink roofs/bands, dynamic `ink_symbol` anchor |
| `manifests/*.json` | Tourist + 5 vehicle manifests | Layer roles/order and ink symbol anchors; references `data-dynamic` |
| `icons/*.svg` | Legacy UI icon export set (reference) | `viewBox 0 0 64 64`; single-role masks (`white`, `gold`); runtime UI icons now use Font Awesome Free 7.3.1 Solid via `IconArt` |
| `frank/bunny-face.svg` | Line-art Frank face (`FrankArt.draw_bunny_face`) | Tintable single-role line art |
| `frank/bunny-billboard.legacy.svg` | Legacy code-drawn billboard sketch | Superseded by raster `art-src/better-call-frank.webp`; kept as a vector reference |
| `fx/crt-glass-overlay.svg` | `GarageFxView` scanlines/vignette/reflection/border | `viewBox 0 0 699 529`, CRT aperture proportions |
| `fx/hint-ring.svg` | Representative `VehicleView` hint ring (pulse 0.5) | Dynamic pulse/state overlay reference |
| `ui/chrome/*.svg` | Reference panel, button, tier-tab, level-card, slider, toggle-button | Style prototypes matching current `StyleBoxFlat` geometry; responsive chrome stays code-driven until redesigned |
| `branding/logophilia-logo.svg` | Copy of `assets/logophilia-logo.svg` | Existing vector wordmark, white paths for runtime tinting |

Existing raster artwork is intentionally **not** converted to vector here:
`art-src/better-call-frank.webp`, `frank-headshot.webp`, `frank-portrait.webp`,
`vault-door.webp`, `crt-monitor.webp`, `bus-platforms.webp`,
`terminal-indoors.webp` (plus the derived icon PNG) remain editable raster
masters in `art-src/` and can be used as tracing/reference material where
desired. Fonts remain in `assets/fonts/` with OFL licences.

### Manual editing notes

- Inkscape/Illustrator: open any SVG, edit paths inside the named role groups,
  preserve `id`/`data-role` attributes or update the matching manifest.
- Preview colours are disposable; only the role matters to runtime. When
  redrawing, replace derived-shade layers with flat palette roles where possible.
- Keep the design box and front direction intact for vehicles: garage/terminal
  fitting rotates the unrotated asset around its centre; do not bake rotation,
  shadow bleed, or extra margins into the footprint viewBox.
- For the tourist, keep all features inside the circular token bounds and keep
  the ink shape large enough to read at 44 logical px.
- If adding a new asset, add its manifest/layer roles under
  `art-src/vector/manifests/` and validate roles before generating runtime masks.
