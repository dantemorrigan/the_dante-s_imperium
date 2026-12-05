# Field kit

The battlefield treatment is matte and gray-green, with cool shadows, weathered surfaces and a subtle world-only grade. Unit and faction colors in the HUD are not graded. The scenery is decorative: neither collisions, map geometry used by pathfinding, nor the LAN protocol changed.

## Asset provenance and license

| Runtime asset | Original | License | Adaptation |
| --- | --- | --- | --- |
| `conifer_{0,1,2}.webp` | [High-res tree textures](https://opengameart.org/content/high-res-tree-textures), rubberduck | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | Cropped three silhouettes, recolored, padded edges and resampled; used with alpha-tested 3D crossed foliage over original tapered trunks and branches. |
| `stump.glb` | [Tree Stump 01](https://polyhaven.com/a/tree_stump_01), Rob Tuytel / Poly Haven | CC0 1.0 | Reduced from 41,046 to about 1,150 triangles, fitted to game scale, 256 px diffuse. |
| `ground.jpg` | [Forest Ground 03](https://polyhaven.com/a/forrest_ground_03), Rob Tuytel / Poly Haven | CC0 1.0 | 512 px, lowered saturation, tiled continuously in world space. |
| `asphalt.jpg` | [Asphalt Track](https://polyhaven.com/a/asphalt_track), Dimitrios Savva / Poly Haven | CC0 1.0 | 512 px, lowered saturation. |
| `concrete.jpg` | [Concrete Floor 02](https://polyhaven.com/a/concrete_floor_02), Rob Tuytel / Poly Haven | CC0 1.0 | 512 px, lowered saturation. Embedded in some original field props. |
| Other GLBs and icons | Original Imperium kit | Project assets | Procedural in Blender, low-poly, one mesh per GLB. Icons rendered from the resulting geometry. |

The original kit contains a pine trunk/branch mesh plus barrier, cargo container, fuel storage, rubble, road marker, cargo pallets, service hut, factory, hangar and command center. Plants and props use instanced meshes. The gray grade affects the 3D layer only.

## Regenerate (optional)

From the repository root, with Blender, Python, Pillow and numpy available:

```sh
python3 art/field/fetch_sources.py
python3 art/field/make_crowns.py
blender -b --disable-autoexec --python-exit-code 1 --python art/field/make_nature.py
blender -b --disable-autoexec --python-exit-code 1 --python art/field/make_props.py
python3 art/render_icons.py
```

Source downloads are kept under the ignored build directory. No download is made by the game. Existing runtime assets are included in Git.

The texture `pine_lowpolypinetexture.png` briefly present in revision
`bfdeadc` was extracted and resized from [Textured Low Poly Pine](https://opengameart.org/content/textured-low-poly-pine)
by OdinTdh, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
It is not used in the field kit and is not included in the current revision.
