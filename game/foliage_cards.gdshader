shader_type spatial;
render_mode cull_disabled, unshaded;
uniform sampler2D needles : source_color, filter_linear_mipmap_anisotropic;
void fragment() {
 vec4 cutout = texture(needles, UV);
 float grain = dot(cutout.rgb, vec3(0.30, 0.59, 0.11));
 float lift = mix(0.79, 1.11, 1.0 - UV.y);
 vec3 pine = vec3(0.15, 0.185, 0.151) + vec3(0.90, 0.95, 0.86) * grain * 0.56;
 ALBEDO = pine * COLOR.rgb * lift;
 ALPHA = cutout.a;
 ALPHA_SCISSOR_THRESHOLD = 0.35;
}
