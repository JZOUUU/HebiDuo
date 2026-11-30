# HebiCAD (was Meshcraft): design notes

Prototype (private page): https://claude.ai/artifact/WMd5sSAJWKQU3ucQGJhitp
Saved copy (open it in a browser): `design/hebicad-prototype.html`

## Built (265 tests pass)
- Hebiko-style UI: own title bar, menus, drawn icons, bottom panel with the four modes, resizable side
  and bottom panels, view flipping (click TOP / FRONT / RIGHT), Hebi duo buttons (swap, side by side, send).
- Paint: Sheet layout (one big sheet, every face's area outlined, 3D view as an inset), Sheet / 3D switch
  (Space), Paint on the model switch, Give every face its own area, any-size image import.
- Surface: heatmap removed; Light / Transparency / Reflectivity per face, each with a face graph
  (pull the circle, the property points the other way); reflectivity 100 = polished mirror.
  Directions are saved in the material names and read back from glb / gltf / obj / fbx.

Old scripts were backed up outside this repo.

## Not verified
- The surface shader has not been compiled on the GPU: every check runs headless (no window), and the
  headless renderer does not compile shaders. Open HebiCAD once and look at a face with a direction set.
- Real window docking / swapping with HebiBuild (needs windows on screen).