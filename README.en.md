# Foot Aesthetics

[日本語](README.md) | English

A real-time artwork that draws feet, skin, nails, hosiery, shoes and jewelry using only mathematics, shaders and GPU physics. It uses no 3D models, no image textures and no canned animation.

**[Try it in your browser](https://kumi0708.github.io/foot-aesthetics/)** (needs a browser with WebGPU; checked in Chrome on an M2 Mac)

![Luxury Fashion](docs/images/luxury.jpg)

| ![Natural Beauty](docs/images/natural.jpg) | ![Silk Elegance](docs/images/silk.jpg) |
|:---:|:---:|
| Natural Beauty | Silk Elegance |
| ![Motion Beauty](docs/images/motion.jpg) | ![Sculptural Beauty](docs/images/sculpture.jpg) |
| Motion Beauty | Sculptural Beauty |

Every picture on this page is real output from this program, or data read straight from the GPU and plotted (converted to JPEG).

**Contents**: [Overview](#technology-overview) · [Shape](#shape-a-foot-as-a-distance-field) · [Physics](#physics-from-bones-to-cloth-on-the-gpu) · [Rendering](#rendering-how-one-frame-is-made) · [Materials](#materials-surfaces-from-formulas) · [Shoes](#shoes-a-last-made-from-the-foot) · [Light and floors](#light-and-floors) · [Running it](#running-it) · [Measurements](#measurements) · [Limits](#unmet-goals-and-limitations)

## Technology overview

```mermaid
flowchart TB
  subgraph S1["Motion and shape"]
    direction LR
    A["Settings, input, camera<br>(CPU)"]
    B["Physics<br>bones, tissue, cloth, shoes, chains"]
    C["Distance field update<br>3D texture on a 1 mm grid"]
    A --> B --> C
  end
  subgraph S2["Rendering"]
    direction LR
    D["Ray marching<br>visible surface, material"]
    E["Lighting<br>area, indirect, subsurface"]
    F["Denoising and<br>accumulation"]
    G["Develop<br>depth of field, AgX"]
    D --> E --> F --> G
  end
  S1 --> S2
```

| Area | Techniques |
|---|---|
| Base | WebGPU (WGSL compute shaders), TypeScript, Vite. Three.js is used only for camera control and matrix math |
| Shape | Signed distance fields (SDF), B-spline lofted cross-sections, a sparse 3D field updated only near the surface |
| Physics | XPBD (bones, soft tissue, cloth, chains), rigid bodies, shape matching. All of it runs on the GPU |
| Light | Rectangular area lights, GGX, clear coat, one-bounce indirect light, Burley subsurface scattering, refraction, total reflection and dispersion in gems |
| Noise and resolution | Temporal accumulation, à-trous filter, temporal upscaling. A still view accumulates up to 700 frames |
| Finish | Depth of field by lens integration, bloom, AgX tone curve |

The CPU handles the page, input, camera, settings and GPU resources. It also rebuilds the coefficient tables behind the shape when a setting changes.

## Shape: a foot as a distance field

The foot is not a polygon mesh. It is a function that returns the distance from any point to the surface. Anatomical cross-sections are lofted together, and toes, nails, ankle bones and tendons are modeled separately. After physics deforms it, only the blocks near the surface are written to a 128×336×288 3D texture per foot (1 mm grid). The calf up to just below the knee does not deform, so it is baked once to a 2 mm grid whenever the body shape changes.

| ![Section through a foot. Lines are 2.5 mm apart](docs/images/tech/sdf-foot.jpg) | ![The same section in pumps. Black is the shoe](docs/images/tech/sdf-shoe.jpg) |
|:---:|:---:|
| Section through a foot. Lines are 2.5 mm apart | The same section in pumps. Black is the shoe |

### Body shape

![From left: slender, standard, toned, full](docs/images/bodies.jpg)

From left: slender, standard, toned and full. Pick one of six body types, then adjust each part.

| Part | Settings |
|---|---|
| Overall | Fullness. As it rises, tendons, ankle bones and the hollow of the arch soften |
| Calf | Thickness, fullness at the back, inner and outer bulge, height of the bulge, thickness below the knee |
| Knee and thigh | Thigh thickness, fullness at the front, back, inside and outside, knee thickness, kneecap definition, bone and muscle relief (shin ridge, calf and thigh muscles, tendons behind the knee) |
| Ankle | Thickness, Achilles definition, ankle bone prominence |
| Foot | Length, width, instep, arch, ball, outer edge, heel padding and roundness |
| Toes | Thickness, pad fullness, length, second toe length, spread |

Each setting changes the cross-section coefficients of one part and blends smoothly into its neighbors. The shoe last, tights and anklet are rebuilt to fit. When several settings add up to too much, thickness eases toward a limit, and the stance widens to help keep the legs from overlapping.

Red is inside the foot and blue is outside. The outer lines look irregular because distances far from the surface are estimated conservatively to save work.

## Physics: from bones to cloth on the GPU

No prepared animation is played back. Muscle and tendon forces pull the bones toward a target pose, and soft tissue, cloth, shoes and chains follow. When the motion changes, the previous pose and its speed carry over and blend out in about half a second.

**Walking**: a planted foot rolls over the floor on two rounded surfaces, the heel and the ball. The tilt stops changing while the sole is flat, so the speed does not jump when the pivot moves from heel to ball. The swinging foot follows a fifth-degree curve that matches position, speed and acceleration at lift-off and landing, so it already moves with the floor when it touches down. It stays within 4 cm of the floor and comes down early in the second half of the swing. Both feet land close to a single line, and the pelvis shifts slightly toward the leg that carries the weight.

**Knees and thighs**: both legs hang from one pelvis. The hips sit at the height where the supporting leg is almost straight, and each thigh points from its knee to its hip. Knee angles therefore follow from the motion of the shins instead of being set for each motion. In the walk they range from about 4 to 44 degrees.

**Standing**: one leg carries the weight and stays straight, while the other knee relaxes and its heel lifts. In the weight shift motion, the supporting leg changes over a 7-second cycle.

**Sitting**: choose 座る (sit on a block), 正座 (kneel on the heels) or 体育座り (sit hugging the knees). The way down is animated too: lowering onto the block, kneeling one knee at a time, or squatting to the floor. Each key moment sets the pelvis and both feet, and the knees are solved so that ankle and hip stay connected. Choosing another motion, or changing shoes, stands up along the same path first. With heels on, the pose allows for the slope and height of the sole.

**Contact shadows**: the distance from the feet, legs and shoes to the floor or block is measured directly, and the surface darkens as they get closer. Ray-sampled shadows are smoothed out during motion, so this restores the thin dark line where the body touches.

| ![Sitting](docs/images/tech/seat-sit.jpg) | ![Kneeling](docs/images/tech/seat-seiza.jpg) | ![Hugging the knees](docs/images/tech/seat-hugKnees.jpg) |
|:---:|:---:|:---:|
| Sitting, with skirt | Kneeling | Hugging the knees |

**Shape of a bent knee**: bending evenly around the joint makes a knee look like a round hose, so the front and back bend differently. At the front, the kneecap is treated as tied to the shin by its ligament: the skin from the kneecap down barely stretches, and the skin above it does. As the bend deepens, the bone forms a firmer corner, and the outline of the kneecap and the hollows beside it appear. At the back, flesh pushed out of the crease swells at the top of the calf and the underside of the thigh.

**Thighs pressing together**: when you sit with the legs together, the thighs touch and push each other apart. Every frame, the app measures how deep the flesh would overlap at each height along the legs. It then opens the thighs to the angle where that push balances the force holding the legs closed, about 1.1 degrees per leg for the default body. What remains is drawn as contact: both sides flatten by the same depth, and the flesh beside the contact swells slightly. Fuller thighs open further, and tall boots touch at the outside of the leather.

**Own view** (自分視点): the camera looks down at the feet from eye height. Switching to a sitting motion moves it to the eye position of that pose.

| ![Own view, standing](docs/images/tech/own-stand.jpg) | ![Own view, sitting in over-the-knee boots and fishnets](docs/images/tech/own-sit.jpg) | ![Own view, hugging the knees](docs/images/tech/own-hugKnees.jpg) |
|:---:|:---:|:---:|
| Standing | Sitting, with skirt, over-the-knee boots and fishnets | Hugging the knees |

**Skirt** (スカート): turn it on or off with the button in the toolbar or in the Textile settings. It is off by default. On phones the button is in the menu at the top right. The legs are modeled up to mid-thigh, so without the skirt their top edge fades into the background.

| ![Skeleton, standing](docs/images/tech/bones-stand.jpg) | ![Skeleton, on tiptoe](docs/images/tech/bones-tiptoe.jpg) |
|:---:|:---:|
| Skeleton, standing | Skeleton, on tiptoe |
| ![Soft tissue lattice. Redder points moved more (full color at 3 mm)](docs/images/tech/soft-tissue.jpg) | ![Cloth grid of the tights](docs/images/tech/cloth-grid.jpg) |
| Soft tissue lattice. Redder points moved more (full color at 3 mm) | Cloth grid of the tights |

In the skeleton pictures, white lines join body centers to joints, blue dots are moving joints, gray dots are ligaments, yellow is the plantar fascia, red is the Achilles tendon and orange is the tibialis anterior.

| Part | Size per foot | Method |
|---|---|---|
| Skeleton | 26 bones plus the tibia, 34 joints and ligaments, 7 tendons, 13 contact points | Rigid-body XPBD. Each 1/60 s is split into 10 substeps (default) |
| Soft tissue | 1,284 nodes | Tetrahedral edge length, volume, attachment to bone, and contact |
| Tights | 3,120 nodes (78×40) | Cloth XPBD: stretch, shear, bending, contact and friction with the foot |
| Shoe | 1 rigid body | Held by the foot while worn. When taken off, the foot leaves along a path with little overlap |
| Chain | 64 points each | Inextensible loop. Charms are pendulums, bangles are rigid |

| ![Tiptoe](docs/images/tech/motion-tiptoe.jpg) | ![Pointe](docs/images/tech/motion-pointe.jpg) | ![Toe curl](docs/images/tech/motion-curl.jpg) |
|:---:|:---:|:---:|
| Tiptoe | Pointe | Toe curl |
| ![Toe spread](docs/images/tech/motion-spread.jpg) | ![Walking](docs/images/tech/motion-walk.jpg) | ![Ankle circle](docs/images/tech/motion-circle.jpg) |
| Toe spread | Walking | Ankle circle |

## Rendering: how one frame is made

These are the intermediate results of a single frame in motion, in order.

| ![1. Depth](docs/images/tech/pass-depth.jpg) | ![2. Object type](docs/images/tech/pass-id.jpg) | ![3. Surface normal](docs/images/tech/pass-normal.jpg) |
|:---:|:---:|:---:|
| 1. Depth | 2. Object type | 3. Surface normal |
| ![4. Base color](docs/images/tech/pass-albedo.jpg) | ![5. Direct light (1 sample per pixel)](docs/images/tech/pass-direct.jpg) | ![6. Indirect light](docs/images/tech/pass-indirect.jpg) |
| 4. Base color | 5. Direct light (1 sample per pixel) | 6. Indirect light |
| ![7. Specular reflection](docs/images/tech/pass-spec.jpg) | ![8. After denoising and subsurface scattering](docs/images/tech/pass-filtered.jpg) | ![9. Composited and developed](docs/images/tech/pass-final.jpg) |
| 7. Specular reflection | 8. After denoising and subsurface scattering | 9. Composited and developed |

- **Rays**: each pixel marches through the distance field to the first surface it hits. Coarse fields let rays skip the empty space around shoes.
- **Lighting**: in motion, one light is picked per pixel in proportion to its contribution. Still images evaluate all four.
- **Denoising**: past frames are reprojected along the motion, then smoothed by a filter that respects shape edges.
- **Specialized shaders**: scenes without shoes or cloth switch to versions with that work removed. Safari stops drawing while it prepares shaders, so there the full version is used throughout.

### In motion, and after it stops

| ![One frame at 40% internal resolution (before tone mapping)](docs/images/tech/refine-raw.jpg) | ![Shown in motion (after accumulation)](docs/images/tech/refine-live.jpg) | ![After it stops](docs/images/tech/refine-still.jpg) |
|:---:|:---:|:---:|
| One frame at 40% internal resolution (before tone mapping) | Shown in motion (after accumulation) | After it stops |

While something moves, the internal resolution drops to keep motion smooth. Once everything is still, the image refines to full detail. When the resolution has to drop, it drops once to the level needed, and it rises only after there has been room to spare. Motion advances by the same time as the display interval, so each frame moves evenly even below 60 fps. Still images are sent to the GPU in small parts, so new motion never waits for a whole one.

## Materials: surfaces from formulas

### Skin

Color comes from the amounts of melanin and hemoglobin. Skin furrows, pores, joint creases and veins are computed, and so is the paling where weight presses on the skin.

| ![Melanin 0.05](docs/images/tech/skin-0.jpg) | ![Melanin 0.27](docs/images/tech/skin-1.jpg) | ![Melanin 0.55](docs/images/tech/skin-2.jpg) | ![Melanin 0.90](docs/images/tech/skin-3.jpg) | ![Melanin 1.35](docs/images/tech/skin-4.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| Melanin 0.05 | Melanin 0.27 | Melanin 0.55 | Melanin 0.90 | Melanin 1.35 |

| ![No subsurface scattering](docs/images/tech/sss-0.jpg) | ![With subsurface scattering (maximum setting)](docs/images/tech/sss-1.jpg) |
|:---:|:---:|
| No subsurface scattering | With subsurface scattering (maximum setting) |

![Nail and skin macro](docs/images/macro.jpg)

### Nails

Three layers: nail plate, pigmented film and top coat. Pearl uses thin-film interference in mica flakes, and glitter is made of tiny mirrors facing different ways. The patterns are formulas too.

| ![Gel](docs/images/tech/nail-gel.jpg) | ![Matte](docs/images/tech/nail-matte.jpg) | ![Pearl](docs/images/tech/nail-pearl.jpg) | ![Metallic](docs/images/tech/nail-metallic.jpg) |
|:---:|:---:|:---:|:---:|
| Gel | Matte | Pearl | Metallic |
| ![Glitter](docs/images/tech/nail-glitter.jpg) | ![French](docs/images/tech/nail-french.jpg) | ![Marble art](docs/images/tech/nail-marble.jpg) | ![Flower art](docs/images/tech/nail-flower.jpg) |
| Glitter | French | Marble art | Flower art |

### Tights and stockings

The fabric is treated as a thin layer of light-absorbing yarn. Denier, knit density, fiber thickness and stretch give the amount of yarn, and that sets how sheer it looks.

- **Darker outlines**: at grazing angles the view crosses more of the layer, so skin shows through at the center and the outline deepens.
- **Stretch**: the calf, kneecap and thigh stretch the fabric and look lighter; the slim ankle and the back of the knee look darker.
- **Toes**: the fabric spans from toe to toe instead of wrapping each one. Gaps with no skin behind them are drawn as fabric too. Choose sheer toes that show the nails or a reinforced toe; a fine seam crosses the tips.
- **Sheen**: the yarn runs around the leg, so highlights stretch along it. Thin knits shine more, thick ones less.
- **Finishing**: a back seam and heel patch can be chosen. Stockings also get a folded welt at the top.

| ![Sheer toe](docs/images/tech/textile-toe.jpg) | ![Reinforced toe](docs/images/tech/textile-toecap.jpg) |
|:---:|:---:|
| Sheer toe | Reinforced toe |

| ![Stockings, 10 den](docs/images/tech/textile-d10.jpg) | ![Tights, 30 den](docs/images/tech/textile-d30.jpg) | ![Tights, 80 den](docs/images/tech/textile-d80.jpg) |
|:---:|:---:|:---:|
| Stockings, 10 den | Tights, 30 den | Tights, 80 den |
| ![Fishnet](docs/images/tech/textile-fishnet.jpg) | ![Dots](docs/images/tech/textile-dots.jpg) | ![Lace](docs/images/tech/textile-lace.jpg) |
| Fishnet | Dots | Lace |

### Jewelry

Rays are traced inside a 65-facet cut, with a different refractive index for red, green and blue to produce the colored fire.

| ![Slim chain with charm](docs/images/tech/jewel-slim.jpg) | ![Double](docs/images/tech/jewel-double.jpg) | ![Rope](docs/images/tech/jewel-rope.jpg) |
|:---:|:---:|:---:|
| Slim chain with charm | Double | Rope |
| ![Diamond](docs/images/tech/jewel-diamond.jpg) | ![Pearl](docs/images/tech/jewel-pearl.jpg) | ![Bangle](docs/images/tech/jewel-bangle.jpg) |
| Diamond | Pearl | Bangle |

![Gemstone anklet](docs/images/jewelry.jpg)

## Shoes: a last made from the foot

A last is built from the outline of the foot once it has settled at the heel height. The upper, sole, heel and straps are then assembled around it. Change the foot or the heel height and the shoe is rebuilt.

| ![Stiletto, patent](docs/images/tech/shoe-stiletto.jpg) | ![Pumps, patent](docs/images/tech/shoe-pumps.jpg) | ![Heeled sandal, satin](docs/images/tech/shoe-heelSandal.jpg) | ![Open toe, leather](docs/images/tech/shoe-openToe.jpg) | ![Ballet flat, satin](docs/images/tech/shoe-ballet.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| Stiletto, patent | Pumps, patent | Heeled sandal, satin | Open toe, leather | Ballet flat, satin |
| ![Sneaker, leather](docs/images/tech/shoe-sneaker.jpg) | ![Bootie, suede](docs/images/tech/shoe-bootie.jpg) | ![Wedge, leather](docs/images/tech/shoe-wedge.jpg) | ![Clear heel, resin](docs/images/tech/shoe-clearHeel.jpg) | ![Flat sandal, leather](docs/images/tech/shoe-flatSandal.jpg) |
| Sneaker, leather | Bootie, suede | Wedge, leather | Clear heel, resin | Flat sandal, leather |

### Boots

Nine styles, from ankle height to thigh height. Up to the ankle they use the same distance field as the other shoes. Above it, the shaft stands off the leg surface by a set ease, so it follows the shin and knee, and the leather creases behind a bent knee. Sliders adjust the shaft height and ease.

| ![Heeled ankle boots, leather](docs/images/tech/boot-heelBoot.jpg) | ![Mid-calf boots, leather](docs/images/tech/boot-midBoot.jpg) | ![Knee-high boots, leather](docs/images/tech/boot-kneeBoot.jpg) |
|:---:|:---:|:---:|
| Heeled ankle boots, leather | Mid-calf boots, leather | Knee-high boots, leather |
| ![Riding boots, leather](docs/images/tech/boot-ridingBoot.jpg) | ![Lace-up boots, leather](docs/images/tech/boot-laceBoot.jpg) | ![Western boots, leather](docs/images/tech/boot-westernBoot.jpg) |
| Riding boots, leather | Lace-up boots, leather | Western boots, leather |
| ![Slouch boots, suede](docs/images/tech/boot-slouchBoot.jpg) | ![Over-the-knee boots, suede](docs/images/tech/boot-overKnee.jpg) | ![Thigh-high boots, patent](docs/images/tech/boot-thighBoot.jpg) |
| Slouch boots, suede | Over-the-knee boots, suede | Thigh-high boots, patent |

Tall boots go on and off through a zipper at the back.

### Taking shoes off

Shoes come off one foot at a time. Weight shifts onto the supporting foot, the other heel lifts, and the foot slips out and lands behind, toes first. Weight moves over as the heel comes down, and then the other foot follows. Putting shoes on runs in reverse. The pelvis is placed from both foot positions and the weight split, with hip, knee and ankle linked to it, so the feet never hang in the air. If you start while walking, the steps shorten to a stop first.

The leather flexes and the opening widens. On shoes with straps, the straps open too.

| ![0 s](docs/images/tech/doff-0.jpg) | ![1.5 s](docs/images/tech/doff-1.jpg) | ![2.4 s](docs/images/tech/doff-2.jpg) |
|:---:|:---:|:---:|
| 0 s: standing | 1.5 s: right foot out | 2.4 s: drawn back |
| ![3.2 s](docs/images/tech/doff-3.jpg) | ![4.8 s](docs/images/tech/doff-4.jpg) | ![7 s](docs/images/tech/doff-5.jpg) |
| 3.2 s: down, weight shifts | 4.8 s: left foot out | 7 s: feet together |

On tall boots, the back zipper opens from the top and the leg draws back out of the open shaft. To put them on, the foot steps into the open shaft and the zipper closes once it has settled.

| ![0 s](docs/images/tech/tall-0.jpg) | ![1.3 s](docs/images/tech/tall-1.jpg) | ![2.8 s](docs/images/tech/tall-2.jpg) | ![3.5 s](docs/images/tech/tall-3.jpg) |
|:---:|:---:|:---:|:---:|
| 0 s | 1.3 s | 2.8 s | 3.5 s |

## Light and floors

Four rectangular area lights and an ambient environment light the scene. The single-light pictures are brightened to make them readable.

| ![Key](docs/images/tech/light-0.jpg) | ![Fill](docs/images/tech/light-1.jpg) | ![Back](docs/images/tech/light-2.jpg) | ![Top](docs/images/tech/light-3.jpg) | ![All](docs/images/tech/light-all.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| Key | Fill | Back | Top | All |

| ![Marble](docs/images/tech/floor-marble.jpg) | ![Wood](docs/images/tech/floor-wood.jpg) | ![Glass](docs/images/tech/floor-glass.jpg) | ![Cloth](docs/images/tech/floor-cloth.jpg) |
|:---:|:---:|:---:|:---:|
| Marble | Wood | Glass | Cloth |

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

- A browser with WebGPU. Only Chrome 159 on macOS 27 (Apple M2) has been tested. The phone layout was checked in Chrome on this Mac with emulated screen sizes and touch input. Real phones and Windows have not been tested.
- Safari, and every browser on iPhone, prepares shaders one at a time, so the first visit takes one to two minutes. Later visits reuse the saved result. In WebKit on the M2 Mac, using a window that was not visible on screen, the first start took about 66 seconds and the second about 0.5 seconds, and standing, walking and stilettos rendered without errors. Safari in the iOS simulator has no usable GPU and could not show the page.
- A GPU that allows at least 10 storage buffers and 5 storage textures per compute stage.
- On unsupported systems the app explains the reason and what to do instead of drawing.

## Controls

![Interface](docs/images/ui.jpg)

| Input | Action |
|---|---|
| Drag / wheel / right-drag | Orbit / zoom / pan |
| Shift + drag, or long press | Pinch the foot and pull it |
| List on the left | Switch between the nine studios |
| H / Esc | Hide / show the interface |
| Space | Pause the physics |
| ⌘Z, ⇧⌘Z (Ctrl+Z, Ctrl+Y) | Undo / redo |

### On a phone

The layout changes to one made for phones, based on the screen size.

| ![Standing](docs/images/mobile.jpg) | ![Walking](docs/images/mobile-walk.jpg) | ![Choosing shoes](docs/images/mobile-shoe.jpg) |
|:---:|:---:|:---:|
| Standing | Walking | Choosing shoes |

- The round buttons choose a motion. Swipe them sideways for more.
- Tap an item in the bottom row to open its settings as a sheet. Pull its heading down or tap 閉じる (close) to dismiss it. The feet stay visible above it.
- Drag with one finger to orbit; use two fingers to zoom and pan.
- 画面のみ (view only) hides the controls. Tap the screen to bring them back.
- In landscape, settings open on the right.

The toolbar offers before/after comparison, presets (with JSON import and export), image export at screen size or 4K (3840×2160), and a full reset. The automatic shoot in Photo moves the camera for about 40 seconds and also saves a video where the browser supports it.

## Source layout

- `src/shaders/` — WGSL (51 files, about 4,800 lines)
- `src/gpu/` — render and physics passes
- `src/anatomy/` — skeleton and cross-section coefficients
- `src/core/`, `src/ui/` — settings, presets, interface
- `scripts/techdocs.ts`, `scripts/docs.ts` — scripts that regenerate the pictures on this page

## Measurements

MacBook Air (Apple M2, 10-core GPU), macOS 27.0.1, headless Chrome 159, 1920×1080 output. GPU time is a moving average over 48 frames from timestamp queries.

| Condition | Internal resolution | GPU time | Wall time per frame |
|---|---|---|---|
| Bare feet, moving | 768×432 | 10.7 ms | 12.8 ms |
| Jewelry, moving | 768×432 | 11.6 ms | 13.8 ms |
| Tights, moving | 768×432 | 12.4 ms | 14.9 ms |
| Stilettos, moving | 768×432 | 11.8 ms | 13.5 ms |
| Shoes, stockings and anklets, moving | 768×432 | 13.7 ms | 14.6 ms |
| Bare feet, physics at rest | 1920×1080 | 37.0 ms | 39.1 ms |

These were measured in the full view, from toes to thighs. Earlier versions of this table used a closer view of the feet, so the numbers cannot be compared directly. GPU time rises as the camera moves closer to the feet or shoes.

In the full interface, with the internal resolution adjusted automatically, four seconds of walking gave the following (60 Hz). The phone row emulates a phone screen size in Chrome on the same Mac. It is not the speed of a real phone.

| Condition | Internal resolution | Display rate |
|---|---|---|
| Desktop 1440×860, bare feet | 732×437 | 60 fps |
| Desktop 1440×860, stilettos | 732×437 | 60 fps |
| Desktop 1440×860, shoes, tights and anklets | 732×437 | 60 fps |
| Phone size 390×844: bare feet, stilettos, all layers | automatic | 60 fps |

Saving a 4K image of bare feet took about 30 seconds.

## Tests

```bash
npm test
```

```bash
npm run test:gpu
```

- `npm test` (32 tests): saving and validating settings, undo, shape coefficients, presets, size checks, the sitting poses, the skirt setting, and how motion steps and resolution are chosen.
- `npm run test:gpu` (159 tests): uses your installed Chrome to check joint error and NaN across all motions, knee angles and smoothness when standing and walking, fitting and removing all 19 shoe types, nails never poking through closed toes while walking, skin never showing through tall boot shafts (nine poses, body shapes and settings, front and back), standing, walking, shoes and tights at the thinnest and fullest body shapes, overlap between foot and shoe while they come on and off, never lifting both feet at once, slipping on the supporting foot or jerking the knee while changing shoes (also when reversed midway, for one foot only, or from a walk), chips in the rim of an empty shoe, still images staying identical when drawn in parts, slipping and lifting of tights, fabric covering the gaps between toes, toes sinking into the sole, chain stretch and penetration, poses not jumping when the motion changes, planted feet neither sliding nor bouncing while walking (bare, stilettos, sneakers), walking outlines staying close to a fully rendered frame, the standing pose settling without sway, the three sitting motions reaching their poses without jumps on the way down or up (bare, stilettos, knee-high boots), joints not staying displaced after several sitting motions in a row, positions and surface directions of the bent knee staying correct at every angle, thighs pressing together without overlapping or jumping, on the way down and up as well as when seated (bare, fuller body, thigh-high boots), skin motion tracking staying continuous across the knee and thigh, knees and feet resting on the floor when kneeling and thighs on the block when sitting, the skirt appearing only when it is turned on, reproducibility, and rendered output. It needs a GPU, so GitHub Actions does not run it.

The worst values seen in the GPU tests were a joint error of 3.1 mm in motion (6.2 mm with physics settings at their limits), 0.1% stretch in total chain length, and 0 mm penetration of the anklet's core into the skin. While a walking foot is on the ground, the vertical acceleration of the heel and the ball peaked at 716 cm/s² (about 2,260 cm/s² at the ball in the previous version).

## Unmet goals and limitations

- **60 fps with a full 1080p internal resolution is not met on the M2 that was measured.** The 60 fps display rate is reached by lowering the internal resolution during motion.
- In motion, outlines are rebuilt by accumulating low-resolution frames over time. Fast-moving parts and newly uncovered surfaces have too few frames to draw on, so fine detail is softer there until movement stops. Outlines are read along the direction of the edge in the current frame, so they rely less on past frames.
- In motion, reflected jewelry is drawn as a thin tube without individual links or stones, and jewelry is left out of indirect light. Still images compute both in full detail.
- The legs are modeled up to mid-thigh. When the top edge is in the picture, in wide or seated views, it fades into the background or is covered by the skirt. The skirt is a simplified computed shape and does not move with physics. Thighs bend with the knee angle but have no bone or muscle physics, and the movement of soft flesh there is not simulated. Thighs pressing together is an approximation that solves a balance of forces every frame.
- While a shoe goes on or comes off, the foot and shoe shapes overlap by up to about 1.3 cm, or about 2.5 cm with tall boots. The skin is pressed to the inside of the leather when drawn, so it does not show outside. No hands are drawn, and undoing the laces or buckle is not shown.
- Tall boots stay standing on the floor with the zipper open after they come off. An empty shaft folding or flopping over is not simulated. Anklets are removed while tall boots are worn.
- In close-ups of an empty ankle boot from above, a few stray pixels can remain deep inside.
- While walking, the toes can sink up to about 4 mm into the insole for a moment. Skin is drawn no lower than the insole, so it never shows outside the shoe.
- When kneeling in high heels, the hips stay raised so they do not touch the heel tips.
- The two strands of a double chain do not collide with each other.
- Sinking into the floor stands in for tissue compression and reaches 1 cm in strong motions.
- Skeleton, tendon and load models are visual approximations with no medical accuracy.
- "Beyond AAA games" is an aspiration. No third party has made that comparison.

## Publishing

`.github/workflows/pages.yml` runs the tests and the build on every push to `main`, then deploys to GitHub Pages. To use it, set Source to "GitHub Actions" under Settings → Pages.

## License

[MIT](LICENSE). The notice for the bundled three.js is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The specification is in [MASTER_SPEC.md](MASTER_SPEC.md) (Japanese).
