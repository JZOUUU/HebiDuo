# HebiCAD

A small desktop low-poly modeller with the same round, "bubbly" look as Hebiko: black and greys with
green and purple accents, tool icons drawn in code (no image files) and its own title bar. Its workflow is inspired by picoCAD 2: four views, a handful of
primitives, flat colours and one small texture painted pixel by pixel. The 3D views are never
pixelated. They render at full resolution with anti-aliasing, and pixel-art textures stay crisp.

Built with **Godot 4.7.2** (GDScript). Godot was already installed, and Node and Python aren't. It
gives a native window, built-in glTF and FBX importers, and headless test runs.

## Run

```
run_hebicad.bat                     (or: run_hebicad.bat path\to\model.glb)
run_tests.bat                         (headless end-to-end test, 265 checks)
```

## Files: no special format

HebiCAD saves straight to formats Blender opens.

| Save as | What you get |
|---|---|
| `.glb` | glTF binary with the texture embedded. This is the default and the best for Blender, game engines and the web. |
| `.gltf` | glTF as text with a `.bin` file and the texture. |
| `.obj` | `.obj`, `.mtl` and `_tex.png`. Polygons are kept exactly. |
| `.fbx` | Binary FBX 7.4, the only kind Blender imports. The texture is embedded and also written next to the file as `_tex.png`. |

All four files are Y-up with 1 unit = 1 m, which Blender converts to its Z-up automatically.
Colours are written the way Blender expects: linear in FBX and `.mtl`, standard in glTF.

**Open** reads the same four formats, from HebiCAD or from Blender and other tools. glTF and FBX
store triangles, so HebiCAD welds vertices and merges flat neighbouring triangles back into
polygons when it opens them. Faces that are coplanar and share an edge can come back as one
polygon. OBJ keeps polygons exactly. A file has only one texture: the first one found is used, and
faces with other textures become plain colours.

## Tutorial: make a cat with the Godot plush

Press **F2** (or Help > Cat Tutorial) and the Godot plush appears in a speech-bubble panel.
It is the real rigged 3D model from `assets/godot_plush.glb`, drawn live with its face texture and
animations: it waves hello, nods on each new step and cheers when you finish one.

It walks you through building a chunky, low-poly cat in the style of WebFishing's cats:

1. **Body:** add a cube and stretch it into a loaf (T, then Z).
2. **Head:** a big cube in front, moved with drag or WASD / arrows.
3. **Ears:** pyramids on top, copied with Ctrl+D.
4. **Legs:** four stubby cubes.
5. **Tail:** a small cube, extruded twice with Ctrl+E.
6. **Colours:** flat colours with C: orange, cream paws, pink ears.
7. **Combine:** Ctrl+A, then Ctrl+J, to make it one mesh.
8. **Face:** unwrap the front of the head with U, then pixel-art eyes, nose and mouth with the pencil.
9. **Save:** Ctrl+S as `.glb` for Blender or Godot.

Each step watches your real model and shows "STEP DONE" when you have done it. A **SHOW ME**
button builds that step for you as one undo step, building any missing earlier steps first. The
finished example is `samples/my_cat.glb`.
## Using it

Four modes, switched with **Tab** (Shift+Tab goes back): MODEL, PAINT, NODES and SURFACE.

### The Hebi duo: HebiCAD and HebiBuild

HebiCAD (this app, the modeller) and HebiBuild (the level designer) work as a pair on one PC. They find
each other over a tiny local link (`scripts/hebi_link.gd`, the same file in both apps; it never leaves
the PC) and only on desktop. Three buttons sit in the title bar:

- **⇄ Switch to HebiBuild:** brings the other app to the front (and starts it if it is not open). The
  button turns green while HebiBuild is open.
- **◫ Side by side with HebiBuild:** both apps share the screen, HebiCAD on the left. Press again to put
  both back.
- **Send to HebiBuild** (also File menu): saves the model as a `.glb` in the shared folder (named after the
  model, spaces become underscores) and hands it to HebiBuild. Your own document and its file stay as
  they are. In the other direction, "Edit in HebiCAD" in HebiBuild opens the model here.

On very narrow windows the same actions are in the File and View menus.

The app used to be called Meshcraft. Its user data folder moved from `Meshcraft` to `HebiCAD`; on the first
run any settings files are copied across and the old folder is left in place (it only held caches and logs).

The window, laid out like Hebiko:

- **Title bar** (drawn by HebiCAD): File, Edit, Add, View and Help menus, the file name, a Snap
  pop-over (grid snap and step) and minimise / maximise / close. Drag it to move the window,
  double-click to maximise, drag the window edges to resize.
- **Bottom panel**: the mode switch (Model in green, the other three in purple), the mode's tools, its
  categories and a page. Drag its top edge to resize it, drag the bars between the sections to resize
  the buttons; double-click resets.
- **Side panel** (Paint: the texture, Nodes: preview and bake): drag its edge to resize it. On small
  windows it slides over the views from the Texture / Preview button in the title bar, categories show
  icons only, and on very small windows the bottom panel folds into two rows with a Tools button.

- **MODEL** shows four views (top, perspective, front, right).
  - Click the name of a flat view to see it from the other side: top / bottom, front / back,
    right / left. Reset Cameras flips them back.
  - The bottom panel's **Shapes** page adds a shape (also the Add menu).
  - **Right-click** a view for a menu with add, move/rotate/scale, extrude, bevel, merge, flip,
    duplicate and delete.
- **PAINT** opens in the **Sheet** layout, like picoCAD 2: one big pixel sheet fills the views, with
  every face's own area outlined (the selected faces in yellow), and the 3D view sits in a framed
  inset in the corner. **Space** (or the Sheet / 3D switch on the views, or Paint › Palette) swaps to
  the **3D** layout: the model big and the texture in the side panel.
  - **Give every face its own area** (Paint › UVs) lays every face out on the sheet; areas never
    overlap and painted faces keep their pixels. With the UVs tool (V), drag an area's corners to
    reshape it.
  - **Paint on the model** (Paint › Palette) is a switch: off, a click on the model only picks the
    face and you paint on the sheet.
  - **Import image…** takes an image of any size; the sheet becomes that size.

**NODES** builds a texture from a node graph, like other node-based texturing tools. Its result
lands in the same texture you paint on, so you can bake a pattern and then touch it up with the
pencil.

- **Generators:** colour, checker, stripes, bricks (with per-brick variation), hex tiles, shape
  (circle, polygon or star), dots, gradient (linear, radial or diamond), noise and voronoi
  (distance, cells or edges).
- **Modifiers:** repeat, transform (scale, rotate, move), mix, math (add, subtract, multiply, max,
  min, difference), colour ramp (with stepped bands), threshold, invert and posterize.
- **Editing the graph:**
  - Right-click the graph (or use the **Generators** / **Modifiers** pages) to add a node.
  - Drag from one socket to another to connect them. Right-click a socket to disconnect it.
  - The delete button in the tool column (or Delete) removes the selected node.
  - Presets (the **Presets** page): Bricks, Checker Floor, Stone, Wood, Hex Tiles and Star Badge.
- **Preview:** a 64×64 preview updates as you edit.
- **Baking:**
  - **BAKE** writes the pattern into the selected faces, or every face if none is selected.
  - Plain faces get their own spot on the texture first.
  - *One pattern per face* gives each face the whole pattern. Turn it off to span the pattern
    across the whole texture.
  - *Snap to palette* rounds every pixel to the 32-colour palette for a pixel-art result.
- **Not saved:** the graph itself isn't stored in the model files (they're standard formats). The
  baked texture is.

**SURFACE** works per face. Every face has its own **Light**, **Transparency** and **Reflectivity**
(the three categories). Transparency at 0 is solid; reflectivity at 0 is matte, and 100 is a full,
polished mirror (tiles, polished metal) reflecting a soft sky.

- **Pick a face:** click it on the model (Shift+click adds more). Edits go to all selected faces.
- **Face graph:** a 2D view of the selected face with a circle in the middle. Pull the circle and the
  property points the other way: left pulls it right, up pulls it down. Light can be aimed at each
  face on its own, transparency fades toward the side it points to, and reflectivity puts the
  shine there. Double-click the graph (or Reset) to put it back. Faces you leave alone use the scene
  light and plain values.
- **Value:** the slider changes the selected faces live; **Apply** sets the value on the selected
  faces, or all faces if none are selected. **Full: polished mirror** sets reflectivity 100.
- **Falloff from origin:** values fade out with distance from an origin point.
  - **Drag on the model** to move the origin. It sticks to the surface, and the yellow ring shows
    the radius.
  - With **LIVE** on, values update in real time as you drag the origin or change strength, radius,
    curve (smooth, linear, sharp or constant) or invert.
  - One drag is one undo step. Hover a face to see its value in the status line.
- **Directions are saved** in the material names (for example `col_d9774a_t60_od-50x0`), so HebiCAD
  gets them back from .glb, .gltf, .obj and .fbx. Other tools see the values, not the directions.
- **Saving:**
  - glTF writes alpha and metallic/roughness.
  - OBJ writes `d`, `Pm` and `Pr` in the `.mtl`.
  - FBX writes `Opacity`/`TransparencyFactor` and `ReflectionFactor`, the properties Blender's
    FBX importer reads.
  - HebiCAD reads all three back.
Paint tools:

- **Pencil (`B`)** draws hard pixels, 1 px by default (`[` and `]` change the size). It works on the
  model or on the texture.
- **Bucket (`G`)** flood-fills. On the model, the fill stays inside the clicked face.
- **Face colour (`C`)** gives whole faces a flat colour.
- **Picker (`I`, or Alt+click)** picks a colour.
- **UVs (`V`)** lets you pick faces in 3D and drag their corners on the texture in whole texels.

The **Palette** card (Paint › Palette) has 32 quick-pick colours: click one to make it the current
colour, double-click to give it straight to the selected faces, or right-click to recolour that
swatch (the palette is per-document and undoes/redoes like anything else — it never touches pixels
you've already painted). Turn on **Snap painting to palette** there to round every pencil and bucket
stroke to the nearest of the 32 colours as you paint, picoCAD-style; it's off by default and only
affects new strokes, so it's always safe to toggle.

Pixel-art first:

- New textures are 128×128 with nearest-neighbour sampling.
- Painting a plain face gives it its own spot on the texture automatically, at about 16 texels per
  grid unit.
- **UNWRAP** (`U`) packs the selected faces into free space with corners on whole texels. Faces you
  already painted keep their pixels.
- The texture view zooms in whole steps and shows a pixel grid from 6×.

Traditional textures:

- **Paint > Texture** can import a PNG/JPG/WEBP.
- Images over 256 px switch to **Smooth** automatically: linear filtering and a soft round brush.
- From the same menu you can switch between Pixel art and Smooth, resize (32–1024), export the
  texture as PNG, or clear it.

Modelling (F1 in the app lists every shortcut):

- **Views:** RMB or MMB drag orbits the perspective view and pans the ortho views. The wheel zooms.
  Space maximises a view, and F frames the selection.
- **Selection is loud:** selected vertices are big yellow squares, selected edges thick yellow lines with a dark casing, and selected faces a strong yellow fill with a centre mark.
- **Select:** `1` vertex, `2` edge, `3` face, `4` object. Click, Shift+click or drag a box. `Ctrl+A`
  selects all.
- **Edit:**
  - Drag a selection to move it on the grid (`Ctrl` flips snap).
  - **WASD or the arrow keys** nudge the selection one grid step in the view under the mouse, and
    **PageUp/PageDown** nudge it in depth, as in picoCAD. Holding a key repeats. A burst of nudges
    is one undo step.
  - `G`, `R` and `T` move, rotate and scale, with `X`, `Y` and `Z` to lock an axis.
  - **Ctrl+E** (or `E`) extrudes faces, as in Maya.
  - **Ctrl+B** bevels, as in Blender and Maya:
    - Move the mouse away from the selection to set the width (grid-snapped, `Ctrl` flips snap).
    - The **mouse wheel** (or `+`/`-`) adds segments for a rounded profile.
    - Click confirms; Esc or right-click cancels. The new bevel faces end up selected.
    - It bevels the selected edges. In face mode it bevels the edges of the selected faces, in
      vertex mode the edges between selected vertices, and in object mode every edge.
    - An edge that ends at an un-bevelled corner finishes cleanly on the next face. Corners where
      bevelled edges meet get a patch, split into quads for 2-segment rounds.
    - Bevel faces keep the texture: each one shows the strip of texture the bevel cut off the
      neighbouring face, so patterns continue round the new edge.
  - **Ctrl+Shift+B** bridges, as in Maya's Bridge:
    - Select two open edge loops (Edge mode) or two faces (Face mode, they are removed first),
      then press it. The two loops are joined with a band of faces.
    - The **mouse wheel** (or +/-) sets the divisions in between. Click confirms, Esc cancels.
    - Closed loops are twisted automatically to the nearest alignment, and loops with a different
      number of edges are joined with a fan of quads and triangles.
    - It works within one object. **Ctrl+J** (Combine) merges the selected objects into one first.
    - Bridge faces take their colour and surface settings from the neighbouring face, as plain
      colour (not textured).
  - `M` merges, `N` flips and `X` deletes. `Ctrl+D` duplicates.
- **Primitives:** cube, plane, pyramid, prism, pentagonal and hex prism, cylinder and sphere.
- **History:** Ctrl+Z and Ctrl+Y undo and redo everything, including paint strokes.

`samples/` has example files saved from the app (`pixelcube.fbx`, `tower.glb`, `tower.obj`).

## Layout

- `scripts/main.gd` is the editor: UI (title bar, menus, side panel), selection, transforms, painting and shortcuts.
- `scripts/viewport_panel.gd` is one 3D view: camera, overlay and mouse tools.
- `scripts/uv_panel.gd` is the texture view: pencil, bucket, picker and UV editing.
- `scripts/mesh_obj.gd` holds the n-gon mesh data and handles triangulation and ray picking.
- `scripts/ops.gd` has the primitives, extrude, bevel, merge/delete, UV unwrap and texel packing,
  and polygon rebuilding.
- `scripts/doc.gd` is the document: objects, the texture, undo/redo and save/open by extension.
- `scripts/exporter.gd` writes OBJ/MTL and glTF.
- `scripts/fbx_writer.gd` is the binary FBX 7.4 writer.
- `scripts/importer.gd` opens glTF, FBX (via Godot) and OBJ (its own parser).
- `scripts/tutorial.gd` is the Godot-plush cat tutorial (mascot viewport, steps, checks, SHOW ME).
- `scripts/ui_theme.gd`, `ui_fx.gd` and `ui_icons.gd` are the theme, small animations and drawn tool
  icons, adapted from Hebiko so both apps look alike.
- `scripts/dock_panel.gd` is the bottom panel: mode switch, tool column, categories and page strip.
- `scripts/node_graph.gd` holds the node texture model, evaluator, presets and baking.
- `scripts/node_panel.gd` is the NODES mode UI (GraphEdit, preview and bake).
- `scripts/surface_panel.gd` is the SURFACE mode UI (face graphs, values and falloff).
- `tests/run_tests.gd` is the headless end-to-end test. It also reads the FBX the way Blender's
  parser does.

## Known gaps

- Blender isn't installed on this machine, so the exports were checked with Godot's glTF/FBX
  importers and a Blender-style FBX reader, not with Blender itself.
- Opening glTF/FBX rebuilds polygons from triangles, so coplanar neighbouring faces may merge.
- Only one texture per model. The node graph is not saved with the model, only its baked result.
- Godot's FBX importer ignores FBX reflection/opacity values, so for FBX files from other tools
  HebiCAD only recovers them from its own material names. Blender reads them directly.
- Bevel has no vertex-only mode (Blender's Ctrl+Shift+B) and no profile-shape control. There is no
  loop cut or subdivide. No numeric transform entry, outliner or animation.
- Flat shading only, and every face is drawn double-sided.
