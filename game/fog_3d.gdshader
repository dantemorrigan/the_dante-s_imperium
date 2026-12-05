shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform sampler2D fog_mask : filter_linear, repeat_disable;
uniform vec2 map_dimensions = vec2(1.0);
varying vec2 board_uv;

void vertex() {
 board_uv = VERTEX.xz / map_dimensions + vec2(0.5);
}

void fragment() {
 float veil = texture(fog_mask, board_uv).r;
 ALBEDO = vec3(0.055, 0.083, 0.112);
 ALPHA = veil;
}
