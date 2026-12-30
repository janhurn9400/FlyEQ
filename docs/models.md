# The 3D models

FlyEQ shows the earbuds, their case and the headphones as small 3D models: at rest on the overview, and in the middle of the page after a
long press, where they can be turned. This page says how they were made and what they are not.

## Our own models, not a copy

The models were built from scratch for FlyEQ. No 3D file, picture, video frame or texture from Apple or any other maker is in the repo or
in the apps, and none was converted into these models. There was no original mesh to copy: each shape is a formula written by us, and the
light, the sheen, the outline and the knit are computed in our own shaders.

What we did take from outside are proportions and colors. The replicas FlyEQ controls look like Apple's products, and so do the models,
on purpose: people should recognise the pair in their hand. To get the shapes right we laid our drawing over Apple's public product
videos and pictures and adjusted our numbers until the outlines matched, and we measured the colors of the headphones there. Those files
were only a measure and stay out of the repo.

The result is a drawing, not a replica:

- a flat look with few tones and an outline instead of a photo-like picture;
- the headphones' ear cups are lighter than measured, chosen by eye next to a real pair;
- small parts are simplified or missing (the headphones have no crown and no button yet, there is no lettering and no logo).

FlyEQ is not connected with Apple.

## How they are made

1. **Solids** (`tools/buds-models/model.h`, `max.h`). Each part is a smooth solid described by a distance function: ellipsoids, a tapered
   stem, a rounded box for the case, blended into each other. The numbers are in `t3.txt` and `o3.txt` (earbud with and without silicone
   tips), `ct.txt` and `co.txt` (their cases) and `m.txt` (headphones).
2. **Fitting.** The numbers were adjusted against outlines seen from many sides, one side after the other while the model turns.
3. **Meshes** (`bake.cpp`). The solids become triangles, each corner is pulled exactly onto the surface and gets its slope and a corner
   shade. Sensors, metal contacts and the light are thin patches laid onto the surface. The meshes are in `shared/assets/models`; both
   apps use the same files. How to run it and the file format: `tools/buds-models/README.md`.
4. **Look** (shaders). Lamps stand still in the room while the model turns, which makes the sheen wander over it. Plastic gets a sharp
   white sheen, the ear cups are matt metal with one long soft gradient in their own color, cushions and headband have a knit of small
   dots. The outline is the far side of the model, drawn a little larger.

| | iPhone, iPad, Mac | Android |
|---|---|---|
| Drawing | Metal, `FlyEQ/Sources/Models3D/ModelRenderer.swift` | OpenGL ES, `ui/model/ModelRenderer.kt` |
| Shaders | `Models3D/BudsModel.metal` | `assets/models/model.vert`, `model.frag` |
| Models and colors | `Models3D/BudsModel.swift` | `ui/model/BudsModel.kt` |
| Long press, pull, turn | `Models3D/ModelStage.swift` | `ui/model/ModelStage.kt` |

The two sides mirror each other: change a color, a lamp or a spring in both.
