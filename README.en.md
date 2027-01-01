# Foot Aesthetics

[日本語](README.md)

A real-time artwork that draws feet, skin, nails, hosiery, shoes and jewelry using only mathematics, shaders and GPU physics. It uses no 3D models, no image textures and no canned animation.

**[Try it in your browser](https://kumi0708.github.io/foot-aesthetics/)** (needs a browser with WebGPU; checked in Chrome on an M2 Mac)

![Luxury Fashion](docs/images/luxury.jpg)

| Natural Beauty | Silk Elegance |
|---|---|
| ![](docs/images/natural.jpg) | ![](docs/images/silk.jpg) |
| **Motion Beauty** | **Sculptural Beauty** |
| ![](docs/images/motion.jpg) | ![](docs/images/sculpture.jpg) |
| **Nail and skin macro** | **Fishnet tights** |
| ![](docs/images/macro.jpg) | ![](docs/images/textile.jpg) |
| **Gemstone anklet** | **Interface** |
| ![](docs/images/jewelry.jpg) | ![](docs/images/ui.jpg) |

Every picture is real output, taken with the app's own save function or as a screenshot, then converted to JPEG for this document.

## Running it

Tested with Node.js 24.

```bash
npm install
```

```bash
npm run dev
```

Open the printed URL in a browser that supports WebGPU. `npm run build` writes a static site to `dist/`, and `npm run preview` serves it. The interface is in Japanese.

## Requirements

- A browser with WebGPU. Only Chrome 159 on macOS 27 (Apple M2) has been tested. Windows, Android and Safari have not.
- A GPU that allows at least 10 storage buffers and 5 storage textures per compute stage.
- On unsupported systems the app explains the reason and what to do instead of drawing.

## Controls

| Input | Action |
|---|---|
| Drag / wheel / right-drag | Orbit / zoom / pan |
| Shift + drag, or long press | Pinch the foot and pull it |
| List on the left | Switch between the nine studios |
| H / Esc | Hide / show the interface |
| Space | Pause the physics |
| ⌘Z, ⇧⌘Z (Ctrl+Z, Ctrl+Y) | Undo / redo |

The toolbar offers before/after comparison, presets (with JSON import and export), image export at screen size or 4K (3840×2160), and a full reset. The automatic shoot in Photo moves the camera for about 40 seconds and also saves a video where the browser supports it.

While something moves, the internal resolution drops to keep motion smooth. Once everything is still, the image refines to full detail. Still images are sent to the GPU in small parts, so new motion never waits for a whole one.

## How it works

```mermaid
flowchart LR
  UI[Settings, input, camera] --> P[GPU physics]
  P --> V[Deformed distance field written to 3D textures]
  V --> R[Ray marching]
  R --> L[Area lights, bounce light, transmission, subsurface scattering]
  L --> T[Temporal accumulation and grading]
```

| Part | Method |
|---|---|
| Foot shape | A distance field built from anatomical cross-sections, with toes, nails, ankle bones and tendons modelled separately |
| Skeleton | 26 foot bones plus the tibia as rigid bodies, with ligaments, joints and muscle-tendon units solved by XPBD. Poses are reached through actuator forces, never set directly |
| Soft tissue | Tetrahedral edge, volume, attachment and contact constraints. The compressed shape feeds back into the distance field |
| Hosiery | A separate XPBD cloth layer. Tension changes the knit and its transparency |
| Shoes | A last is taken from the settled foot, then the upper, sole and heel are built around it. When a shoe comes off, the foot follows the path with the least overlap, while the leather flexes, the opening widens and the unbuckled strap swings open |
| Jewelry | Inextensible chains, rigid bangles and pendulum charms. Gems trace refraction, total internal reflection and dispersion |
| Light | Four rectangular area lights, one-bounce indirect light, layered materials, AgX tone mapping and depth of field |

The CPU handles the interface, input, camera, settings and GPU resources. It also builds the table of shape coefficients when a setting changes. Three.js supplies camera control and matrix math; all drawing calls WebGPU directly.

- `src/shaders/`: WGSL
- `src/gpu/`: rendering and physics passes
- `src/anatomy/`: skeleton and cross-section coefficients
- `src/core/`, `src/ui/`: settings, presets and interface

## Measurements

MacBook Air (Apple M2, 10-core GPU), macOS 27.0.1, headless Chrome 159, 1920×1080 output. GPU time is a moving average over 48 frames from timestamp queries.

| Condition | Internal resolution | GPU time | Wall time per frame |
|---|---|---|---|
| Bare feet, moving | 768×432 | 13.3 ms | 14.9 ms |
| Jewelry, moving | 768×432 | 14.6 ms | 16.7 ms |
| Tights, moving | 768×432 | 14.6 ms | 16.7 ms |
| Stilettos, moving | 768×432 | 15.4 ms | 17.7 ms |
| Shoes, stockings and anklets, moving | 768×432 | 17.9 ms | 20.3 ms |
| Bare feet, physics at rest | 1920×1080 | 52.4 ms | 54.9 ms |

In the full interface, with the internal resolution adjusted automatically, the display rate was as follows (60 Hz; readings vary by a few fps between runs).

| Condition | Internal resolution | Display rate |
|---|---|---|
| Bare feet, toe curl and walking | 768×432 | 58 to 60 fps |
| Stilettos, walking | 691×389 | about 56 fps |
| Shoes, stockings and anklets, walking | 691×389 | 47 to 50 fps |

Saving a 4K image of bare feet took about 24 seconds.

Outline reconstruction in motion, and jewelry reflected in the floor:

![Outlines in motion, before and after](docs/images/edge-compare.jpg)

![Jewelry reflected in the floor, before and after](docs/images/reflection-compare.jpg)

## Tests

```bash
npm test
```

```bash
npm run test:gpu
```

- `npm test` (16 tests): saving and validating settings, undo, shape coefficients, presets and size checks.
- `npm run test:gpu` (74 tests): uses your installed Chrome to check joint error and NaN across all motions, fitting and removing shoes, overlap between foot and shoe while they come on and off, chips in the rim of an empty shoe, still images staying identical when drawn in parts, slipping and lifting of tights, toes sinking into the sole, chain stretch and penetration, reproducibility, and rendered output. It needs a GPU, so GitHub Actions does not run it.

The worst values seen in the GPU tests were a joint error of 4.3 mm in motion (5.8 mm with physics settings at their limits), 0.1% stretch in total chain length, and 0 mm penetration of the anklet's core into the skin.

## Unmet goals and limitations

- **60 fps with a full 1080p internal resolution is not met on the M2 that was measured.** With reduced internal resolution, bare feet in motion run at 58 to 60 fps, and shoes, stockings and jewelry together at 47 to 50 fps.
- In motion, outlines are rebuilt by accumulating low-resolution frames over time. Fast-moving parts and newly uncovered surfaces have too few frames to draw on, so some roughness or blur remains there until movement stops.
- In motion, reflected jewelry is drawn as a thin tube without individual links or stones, and jewelry is left out of indirect light. Still images compute both in full detail.
- In wide shots, the top of the shin is dissolved into the background.
- While a shoe goes on or comes off, the foot and shoe shapes overlap by up to about 1 cm (about 1.3 cm for low booties). The skin is pressed to the inside of the leather when drawn, so it does not show outside. No hands are drawn, and undoing the laces or buckle is not shown.
- In close-ups of an empty ankle boot from above, a few stray pixels can remain deep inside.
- While walking, the toes can sink up to about 5 mm into the insole for a moment. Skin is drawn no lower than the insole, so it never shows outside the shoe.
- The two strands of a double chain do not collide with each other.
- Sinking into the floor stands in for tissue compression and reaches 1 cm in strong motions.
- Skeleton, tendon and load models are visual approximations with no medical accuracy.
- "Beyond AAA games" is an aspiration. No third party has made that comparison.

## Publishing

`.github/workflows/pages.yml` runs the tests and the build on every push to `main`, then deploys to GitHub Pages. To use it, set Source to "GitHub Actions" under Settings → Pages.

## License

[MIT](LICENSE). The notice for the bundled three.js is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The specification is in [MASTER_SPEC.md](MASTER_SPEC.md) (Japanese).
