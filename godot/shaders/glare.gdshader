shader_type canvas_item;
// وهج الشمس على زجاج الخوذة + توهج الحافة من الحرارة. كله في طبقة واحدة فوق الصورة.
uniform vec2 sun_pos = vec2(0.5, 0.2);   // UV على الشاشة
uniform float sun_vis = 0.0;            // 0..1
uniform float aspect = 0.46;
uniform float heat = 0.0;               // 0..1 توهج الحافة فقط
uniform float visor = 1.0;              // 1 = منظور الخوذة
uniform vec3 sun_tint : source_color = vec3(1.0, 0.93, 0.82);
uniform float flash = 0.0;
void fragment() {
	vec2 uv = UV;
	vec2 d = (uv - sun_pos) * vec2(1.0, aspect);
	float r = length(d);
	vec3 c = vec3(0.0);
	float a = 0.0;
	// هالة ناعمة وخط أنامورفي أفقي رفيع
	float halo = exp(-r * 9.0) * 0.55 + exp(-r * 40.0) * 0.6;
	float streak = exp(-abs(d.y) * 260.0) * exp(-abs(d.x) * 2.6) * 0.35;
	// شبح عدسة مقابل للمركز
	vec2 gp = vec2(1.0) - sun_pos;
	float ghost = smoothstep(0.06, 0.0, abs(length((uv - gp) * vec2(1.0, aspect)) - 0.05)) * 0.08;
	float ghost2 = exp(-length((uv - mix(sun_pos, gp, 0.65)) * vec2(1.0, aspect)) * 30.0) * 0.06;
	c += sun_tint * (halo + streak) * sun_vis;
	c += vec3(0.55, 0.75, 1.0) * (ghost + ghost2) * sun_vis * visor;
	// انعكاس خفيف على زجاج الخوذة (قوس عريض)
	float arc = smoothstep(0.02, 0.0, abs(length((uv - vec2(0.5, 1.35)) * vec2(1.0, aspect * 1.6)) - 0.95)) * 0.05 * visor * sun_vis;
	c += vec3(0.8, 0.9, 1.0) * arc;
	// توهج الحافة: رفيع فقط على أطراف الزجاج
	vec2 e = abs(uv - 0.5) * 2.0;
	float edge = pow(max(e.x, e.y * 0.98), 26.0) + pow(length(e * vec2(1.0, 0.9)) / 1.4, 28.0);
	vec3 hot = mix(vec3(1.0, 0.35, 0.08), vec3(1.0, 0.75, 0.45), heat);
	c += hot * edge * heat * 0.6;
	// حافة الخوذة الداكنة
	float vig = smoothstep(0.75, 1.45, length(e * vec2(1.0, 0.75))) * 0.55 * visor;
	c += vec3(flash);
	a = clamp(max(max(c.r, c.g), c.b), 0.0, 1.0);
	COLOR = vec4(c / max(a, 1e-4), a);
	COLOR = mix(COLOR, vec4(0.0, 0.0, 0.0, 1.0), vig * (1.0 - a));
	COLOR.a = max(a, vig);
}
