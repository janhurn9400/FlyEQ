# 3D models for the apps

Our own drawn models: smooth solids described by a few numbers (`*.txt`: `t3` earbud with tips, `o3` earbud without, `ct`/`co` their
cases, `m` headphones), turned into small meshes for `shared/assets/models`, which all apps use. No product pictures are contained; how the models came about: `docs/models.md`.

```bash
clang++ -O3 -ffast-math -std=c++17 -o /tmp/bake bake.cpp && mkdir -p assets && /tmp/bake && mv assets/*.mesh ../../shared/assets/models/ && rmdir assets
```

File: three int32 (corners, indices, indices without the parts laid on), per corner 16 bytes (place × 64 and slope as int16, corner shade, part,
way across the knit × 256), then uint16 indices. The look (light, gloss, outline, knit) is in the apps' shaders.
