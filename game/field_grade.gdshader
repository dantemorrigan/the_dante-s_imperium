shader_type canvas_item;
render_mode unshaded;
void fragment() {
 vec4 scene = texture(TEXTURE, UV);
 float gray = dot(scene.rgb, vec3(0.2126, 0.7152, 0.0722));
 vec3 rgb = mix(scene.rgb, vec3(gray), 0.30);
 rgb = mix(rgb, rgb * vec3(0.95, 0.99, 1.03), 0.68);
 float edge = smoothstep(0.40, 0.77, length((UV - 0.5) * vec2(0.88, 1.0)));
 COLOR = vec4(rgb * (1.0 - edge * 0.16), scene.a);
}
