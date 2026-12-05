shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled, depth_draw_never;
void fragment() {
 vec2 from_center = (UV - 0.5) * 2.0;
 ALBEDO = vec3(0.09, 0.11, 0.10);
 ALPHA = (1.0 - smoothstep(0.16, 1.0, length(from_center))) * 0.43;
}
