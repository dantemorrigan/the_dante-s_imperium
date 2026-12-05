# Large-match diagnostics (Godot source, Mac)

Run from repository root without exporting:
- `godot --headless --path . -s tests/simulation_load_samples.gd`
- `godot --path . --windowed --resolution 960x540 -s tests/crowd_render_bench.gd`

Stress snapshots from one development Mac (not whole-match FPS):
- 96 units and 88 buildings: median authoritative simulation tick fell from 40.41 ms to 7.45 ms, p95 from 43.72 ms to 9.35 ms. The host still runs simulation at one tick per 0.1 s.
- In the wide camera stress scene with 72 moving infantry, the distant batch avoids individual mesh passes and skinned shadows. Near/selected units retain detailed models. Camera distance and the number of infantry on screen change workload considerably; don't use the synthetic frame loop as an FPS promise.

The spatial tables are rebuilt at the start of authoritative ticks and are not network state. The body collision broad phase collects nearby candidates once per attempted unit move; the narrow phase still checks the swept segment.
