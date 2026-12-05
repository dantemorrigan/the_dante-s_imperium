shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D detail : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.62;
uniform float detail_strength = 0.82;
uniform bool is_ground = true;
varying vec3 world_pos;
void vertex() {
 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
 vec2 p = world_pos.xz;
 vec3 tint = COLOR.rgb;
 float grit = dot(texture(detail, p * detail_scale).rgb, vec3(0.30, 0.59, 0.11));
 float flecks = dot(texture(detail, p * detail_scale * 0.33 + vec2(0.18, 0.47)).rgb, vec3(0.30, 0.59, 0.11));
 float macro = sin(p.x * 0.31 + cos(p.y * 0.24)) * sin(p.y * 0.39 + 0.7);
 vec3 surface = tint * (1.0 + detail_strength * (grit - 0.38) + macro * 0.14 + (flecks - 0.37) * 0.28);
 if (is_ground && COLOR.a < 0.75) {
  float wake = sin(p.x * 4.2 + p.y * 7.0 + 1.3 * sin(p.y * 1.43) + TIME * 0.63);
  surface = tint * (0.95 + wake * 0.047 + macro * 0.075);
 }
 float distance_haze = smoothstep(13.0, 37.0, distance(CAMERA_POSITION_WORLD, world_pos)) * 0.14;
 ALBEDO = mix(surface, vec3(0.32, 0.34, 0.34), distance_haze);
}
