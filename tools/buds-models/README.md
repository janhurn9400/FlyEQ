# 3D models for the apps

Our own drawn models: smooth solids described by a few numbers (`*.txt`: `t3` earbud with tips, `p3` Pro 3, `o3` earbud without tips, `ct`/`c3`/`co` their
cases, `w_*` the hollows of the open cases, `m` headphones), turned into small meshes for `shared/assets/models`, which all apps use. No product pictures are contained; how the models came about: `docs/models.md`.

```bash
clang++ -O3 -ffast-math -std=c++17 -o /tmp/bake bake.cpp && mkdir -p assets && /tmp/bake && mv assets/*.mesh ../../shared/assets/models/ && rmdir assets
```

File: three int32 (corners, indices, indices without the parts laid on), per corner 16 bytes (place × 64 and slope as int16, corner shade, part,
way across the knit × 256), then uint16 indices.

The earbuds and their cases are in `buds.h`: details cut into the mesh (`split`, `hair` for lines finer than the triangles), the tip
turned like on a lathe. For part 2 the "way across" marks a grille: 1 = dots counted from the front, 2 = from above; for part 3, 1 = satin metal,
2 = polished.

The open cases (base and lid, hollows, hinge) are in `opencase.h`. `bake` prints how much room is left between lid, base and earbuds.

`lettering.txt` holds the triangles of the two lines on the back of the cases, made from the font Inter (SIL Open Font License; the font itself
is not here): `swift lettering.swift <Inter variable .ttf> > lettering.txt`.

The soft case for the headphones is `smartcase.h`; its flap is a mesh of its own and lies flat, the shaders bend it. After a change to it, to
the headphones or to the flap's way run `python3 flap.py`: it fails when the flap touches the headband, the ear cups or the case.

The look (light, gloss, outline, knit) is in the apps' shaders.
