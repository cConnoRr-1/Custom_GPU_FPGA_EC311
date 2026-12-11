# Render an OBJ on the Nexys A7

Copy `gpu_model.tcl` and `scout.obj` into the project folder beside the
working `gpu_scene.tcl`, `gpu_spin.tcl`, and `gpu_serial.tcl` scripts.
With the GPU programmed and its serial connection available, run these
commands in Vivado's Tcl Console from the project folder.

```tcl
source gpu_model.tcl
gpu_render_obj COM5
```

The included 78-triangle scout makes one turn over 60 frames. The console
reports presented frames per second, including serial traffic and VGA
synchronization.

To load a different model, supply its path. An optional third argument
sets the number of frames, from 1 through 360. One frame gives a still
view.

```tcl
gpu_render_obj COM5 {C:/path/to/your-model.obj}
```

Use an OBJ with up to 85 triangulated faces. The loader reads vertex
positions, triangle indices, and optional material names. It centers
the geometry and scales it uniformly to fit the demonstration camera.
Texture coordinates and normals in face references are ignored. The
loader computes flat face shading. The names `hull`, `spine`, `wing`,
`mark`, `canopy`, and `engine` select the scout palette, and all other
names use the default blue. Material libraries and textures are outside
this loader's format.
