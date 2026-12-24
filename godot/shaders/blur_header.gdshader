shader_type canvas_item;
// تمويه متدرج للشريط العلوي: أقوى في الأعلى ويختفي للأسفل.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float max_lod = 4.0;
uniform vec4 tint : source_color = vec4(0.03, 0.03, 0.06, 0.75);
void fragment() {
	float g = 1.0 - smoothstep(0.35, 1.0, UV.y);
	vec3 b = textureLod(screen_tex, SCREEN_UV, max_lod * g).rgb;
	COLOR = vec4(mix(b, tint.rgb, tint.a * g), g);
}
