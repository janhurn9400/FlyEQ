# The 3D models

FlyEQ shows the earbuds, their case and the headphones as small 3D models: at rest on the overview, and in the middle of the page after a
long press, where they can be turned. This page says how they were made and what they are not.

## Our own models, not a copy

The models were built from scratch for FlyEQ. No 3D file, picture, video frame or texture from Apple or any other maker is in the repo or
in the apps, and none was converted into these models. There was no original mesh to copy: each shape is a formula written by us, and the
light, the sheen, the outline and the knit are computed in our own shaders.

What we did take from outside are proportions and colors. The replicas FlyEQ controls look like Apple's products, and so do the models,
on purpose: people should recognise the pair in their hand. To get the shapes right we laid our drawing over Apple's public product
videos and pictures and adjusted our numbers until the outlines matched, and we measured the colors of the headphones there, on surfaces in the light: in
dark videos a white cushion comes out gray. Those files
were only a measure and stay out of the repo.

Every model has two looks from the same mesh:

- **Drawn**, at rest on the page: calm surfaces without lamps in them, and a fine outline, like an icon, in FlyEQ's own style. It is the same
  model, not a separate drawing. It has to look like an icon, so that it is a surprise when it turns out to be a solid thing: what makes it
  real (mirrored lamps, polished metal, the dots of the grilles) only comes with the light;
- **lit**, once a long press lifts it from the page, and in the guide with the soft case: blasted aluminum, glossy plastic, matt silicone and
  cloth, close to the real thing. The light goes on while it rises (`light` in `ModelPose`).

Both are our own work, but the lit look is meant to be recognised: these are models of the replicas, which look like the originals.
Small parts are simplified or missing (the headphones' antenna lines are left out, there is no logo). The only lettering is our own, on the back of the cases: "FlyEQ designed by
janhurn9400 / Assembled in Austria", set in Inter (SIL Open Font License), in a quiet light gray.

FlyEQ is not connected with Apple.

## The earbuds and their cases

The three kinds of earbuds and their cases have a file of their own, `tools/buds-models/buds.h`, with the small parts as real shapes instead of patches:

- **Body.** The sensors, the outer grille and the vent on top are cut into the mesh, the grilles show fine dots. The stem has its flat press
  area, the metal strips and slot at its end, and there are thin lines where the shells meet.
- **Without tips.** The grille towards the ear lies at the bottom of a shallow oval bowl; two contacts and the microphone's slot sit at the lower edge.
- **Tip.** Turned like on a lathe from one outline, so its rim is a clean circle: hollow at the back with a dark gap to the body, and an
  opening in front with the grille at its bottom.
- **Which clone gets which model.** `EarbudShape` (RaceKit and `android/race`): "Pro 3 …" gets the Pro 3 shape, a name that starts with a number
  ("4 V3 TB") the earbuds without tips, everything else and unknown earbuds the Pro 2 shape. The fixture `shared/fixtures/clone-models.json` has
  the answer for every model (`shape`), both apps are tested against it.
- **Cases.** One function builds all three, `closedcase`: the notch for the finger in front, the hinge with its slits on the back, light and port, and for
  the earbuds with tips also the round button, the loop's plate at the side and the speaker holes. Between lid and base there is a real gap:
  a strip is cut out of the mesh and its edges go inwards, slightly rounded (`gap`). These cases are shut; the open ones follow below.
- **Measured** in frames of Apple's turning clips: where each part sits was read off in the same coordinates, then our picture and the
  frame were laid next to each other at 0°, 45° and 180°. For the earbuds without tips eight
  sides were compared; width and height of the outlines agree within 2 %.

## Out of the case

On Android, new earbuds come out of their case in the sheet for new earbuds (`ui/model/BudsCaseScene.kt`). For that every case also exists as a
base and a lid of its own (`tools/buds-models/opencase.h`), with the same outside:

- **Hollows.** The wells for the earbuds and the bowls in the lid are smooth holes given by their outline at several depths
  (`w_*_base.txt`, `w_*_lid.txt`), rounded at the rim and the floor.
- **Hinge.** A metal piece in the middle of the back, in slots in both halves; the lid turns 112° around its axis.
- **Seat.** The earbuds stand with the foot of the stem at the bottom of its hole. The room they need on the way up, and the room the lid
  needs on its arc, are cut out of the halves, so nothing goes through anything: at least 0.26 units (0.06 mm) stay free all the way.
- **Measured** on 3D models of the originals that the maintainer supplied. They were only a measure, like the videos: outlines, depths and
  places were read off and our formulas adjusted until both lay on each other. Half of the outside is within 0.1 units
  (0.02 mm). No triangle of them is in the repo.
- **Hinge.** Built like the real one: a metal strip over the whole width of the base, whose middle piece reaches up and turns around a pin
  in the back wall; the lid has the ears beside it and a plate that lies flush in its rim. The pin was found from the lid's open and closed place.
- **Way.** Every part is a soft spring of its own and starts while the one before it still runs out. The case comes up
  from below, upright, and turns its front to the viewer on the way, the lid swings open as that runs out, the case leans towards
  the viewer and sinks out of the picture, the earbuds slide out along their leaning wells, each turn around their own axis until
  the outer side faces the viewer with the stems inside, move together, and become a drawing again. The drawings at rest stand the same way on all platforms since 2027-01-01 (left one left, stems inside); before, they showed left and right swapped. The signal check of the battery pop-up plays it backwards (into the case) and then opens only the lid (`stays`). The status light is grey while the case is closed and turns green as its lid lifts, everywhere (`lamp`; not the soft case of the Max yet). Only this scene has a real perspective (`closeness`): what comes closer gets larger.

## The soft case and its guide

After the Bass Fix the headphones have to restart, and FlyEQ shows how: they go into their soft case. The case is a solid of our own as
well (`tools/buds-models/smartcase.h`): hollow, two pockets with a gap between them, oval openings at the sides, and at the bottom of each pocket
a band with a slot in front of it and one behind it; the right band dips for the port. Its proportions come from photos and a video of a real case taken by the maintainer, checked against public
product photos and the preview pictures of a 3D model on sale. A downloaded model of the headphones was used only to check the lean of the
ear cups (29.5° there, 28.4° in ours). Nothing of either is contained here.

- **Hinge.** The ear cups are not scaled: they turn 90° around their own length axis, through the point where the metal rod ends in them.
- **Laid over a product photo.** Seen from the front, the case's outline and the headphones lie on the outline in public product photos. The rims
  are smooth curves through a few points, and the seam keeps the same distance to the edge all the way round (`edgeline` in `smartcase.h`).
- **Laid over the photos.** A small program (not kept here) worked out from the outline where the phone stood for eight of the photos and
  drew the model over them in the same perspective. Flap, rims, slots and rib were corrected until the outlines agreed, and the places of
  crown, button, port and microphone slots were read off the same way. The outlines are about 1 to 2.5 mm off on average.
- **Only on one side.** The headphones' mesh is one half and drawn twice. What the two ear cups do not share (left: a long
  slot; right: button, crown, port, slots) is a small mesh of its own, `headphones_left` and `headphones_right`, and turns with its cup. The crown
  is on the wearer's back side of the rod, the button on the front side; both cups have a small slot near the top and one at the lower
  edge on the back. Places and sizes were checked from six sides against a turning clip of the original.
- **Mesh.** Its wall is thin, so it is made with small triangles first, which are then joined wherever the surface is smooth (`thin`).
- **Meeting.** The two find each other: the headphones float in from above, the case from below, both a little askew, and they straighten up
  against each other. The ear cups turn on their hinges all the way down and lie flat just as they slide in; the flap rolls over at the end. Every
  part only ever goes one way, and one soft clock drives all of them (`RestartGuideView`, `RestartGuideSheet`). It plays once, comes a little
  closer while the case closes and stays still on the last picture. The picture has no hard edge: it fades out at the top and bottom, widely while something comes in
  there. The case leans back a little at first, so that the ear cups slide in past the flap; they never go through its walls. When they are
  taken out, the headphones stay on their own in the middle (`alone`).
- **Flap.** A flat sheet bent in the vertex shader (`roll`). It is stiff leather that wants to be round: it stands bent forward a little and
  goes on bending in one sweep, over the ear cups and shut, without ever leaning back. `tools/buds-models/flap.py` checks that, and that it
  touches neither headband, ear cups nor case.
- **Drawn into pictures.** On the Mac nothing Metal draws straight to the screen appears inside a sheet (macOS 27.2), so the guide shows
  pictures drawn one after another (`CasePicture`).

## How they are made

1. **Solids** (`tools/buds-models/model.h`, `max.h`). Each part is a smooth solid described by a distance function: ellipsoids, a tapered
   stem, a rounded box for the case, blended into each other. The numbers are in `t3.txt` and `o3.txt` (earbud with and without silicone
   tips), `p3.txt` (Pro 3), `ct.txt`, `co.txt` and `c3.txt` (their cases) and `m.txt` (headphones).
2. **Fitting.** The numbers were adjusted against outlines seen from many sides, one side after the other while the model turns.
3. **Meshes** (`bake.cpp`). The solids become triangles, each corner is pulled exactly onto the surface and gets its slope and a corner
   shade. Light, port and a few small holes are thin patches laid onto the surface. The meshes are in `shared/assets/models`; both
   apps use the same files. How to run it and the file format: `tools/buds-models/README.md`.
4. **Look** (shaders, `drawn` and the functions under "Lit"). Drawn has no sheen at all, only a clear shadow where parts meet. Lit: lamps stand
   still in the room while the model turns, so the sheen wanders over the plastic; the ear cups are blasted aluminum (a broad soft band of
   light, a dark one before the edge, light again on the edge, darker towards the bottom); silicone, the soft case and the headband's rubber
   mirror no lamp, they scatter the light. Cushions and the headband's net have a knit of small dots in both.
   The outline is the far side of the model, drawn a little larger, and thinner when lit.

| | iPhone, iPad, Mac | Android |
|---|---|---|
| Drawing | Metal, `FlyEQ/Sources/Models3D/ModelRenderer.swift` | OpenGL ES, `ui/model/ModelRenderer.kt` |
| Shaders | `Models3D/BudsModel.metal` | `assets/models/model.vert`, `model.frag` |
| Models and colors | `Models3D/BudsModel.swift` | `ui/model/BudsModel.kt` |
| Long press, pull, turn | `Models3D/ModelStage.swift` | `ui/model/ModelStage.kt` |
| Into the case | `Models3D/CaseScene.swift` | `ui/model/CaseScene.kt` |
| Out of the case | – | `ui/model/BudsCaseScene.kt` |
| Close to the button and the crown, for the guides | `Help/GuideScene.swift` | `ui/model/GuideScene.kt` |
| On a head: the headband bends, the ear cups turn, the cushions get flat (`wearing` in the shader) | `Help/GuideScene.swift` | `ui/model/GuideScene.kt` |

The two sides mirror each other: change a color, a lamp or a spring in both.
