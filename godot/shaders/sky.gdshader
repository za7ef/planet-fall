shader_type sky;
// سماء فيزيائية تقريبية + المشتري نفسه مرسوم بتقاطع شعاع مع كرة بنصف قطره الحقيقي.
// الكرة "لا نهائية الدقة": لا مضلعات ولا مشاكل أرقام عائمة مهما كان الارتفاع.
render_mode use_debanding;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grs_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D star_map : source_color, filter_linear;
uniform mat3 to_geo;
uniform float radius = 70800000.0;
uniform float cam_r = 71800000.0;      // نصف القطر عند الكاميرا
uniform float cam_c = 0.0;             // z(2R+z) محسوبة بدقة
uniform vec2 grs_size = vec2(17000000.0, 13800000.0);
uniform float atm = 0.0;               // 0 فضاء … 1 داخل الغلاف
uniform vec3 rayleigh_col : source_color = vec3(0.32, 0.46, 0.78);
uniform vec3 mie_col : source_color = vec3(0.85, 0.72, 0.58);
uniform vec3 haze_col : source_color = vec3(0.55, 0.62, 0.78);
uniform vec3 limb_col : source_color = vec3(0.55, 0.70, 1.0);
uniform float sun_k = 1.0;             // نسبة ضوء الشمس الواصل
uniform float aerial_k = 0.0;          // معامل الضباب للأرض (1/م)
uniform vec3 deep_col : source_color = vec3(0.0);
uniform float deep = 0.0;              // 0..1 تحت الغيوم
uniform vec3 glow_col : source_color = vec3(1.0, 0.4, 0.1);
uniform float glow = 0.0;
uniform float star_gain = 1.0;
uniform float sun_size = 0.0021;       // نصف القطر الزاوي (راديان) ≈ 0.12°
uniform float sun_power = 30.0;
uniform float planet_gain = 1.0;

vec3 planet_albedo(vec3 n) {
	vec3 g = to_geo * n;
	float lat = asin(clamp(g.y, -1.0, 1.0));
	float lon = atan(g.z, g.x);
	vec2 uv = vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI);
	// بلا تفرّع قبل قراءة الخامات (المشتقات لازم تكون متصلة)
	vec2 uv2 = vec2(fract(uv.x + 0.5) - 0.5, uv.y);
	vec2 gx = dFdx(uv2);
	vec2 gy = dFdy(uv2);
	float w = max(length(gx), length(gy)) * float(textureSize(albedo_map, 0).x);
	float lod = (w > 1.0 && w < 1e6) ? log2(w) : 0.0;
	vec3 col = textureLod(albedo_map, clamp(uv, vec2(0.0), vec2(1.0)), clamp(lod, 0.0, 12.0)).rgb;
	vec2 p = vec2(n.x, n.z) * radius / grs_size;
	vec2 guv = vec2(p.x + 0.5, 0.5 + p.y);
	vec4 gs = textureLod(grs_map, clamp(guv, 0.0, 1.0), 0.0);
	vec2 e = abs(guv - 0.5) * 2.0;
	float edge = (1.0 - smoothstep(0.7, 1.0, max(e.x, e.y))) * step(0.9, n.y);
	return mix(col, gs.rgb, gs.a * edge);
}

float hg(float c, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(1.0 + g2 - 2.0 * g * c, 1.5));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 L = normalize(LIGHT0_DIRECTION);
	float cs = dot(d, L);
	vec3 col = vec3(0.0);

	// النجوم (تختفي في الغلاف)
	vec2 suv = vec2(atan(d.z, d.x) / (2.0 * PI) + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 stars = texture(star_map, suv).rgb * star_gain * (1.0 - smoothstep(0.05, 0.4, atm));

	// تقاطع مع الكوكب بوحدات منسوبة لنصف قطر الكاميرا (دقة عالية)
	float bn = d.y;
	float cn = cam_c / (cam_r * cam_r);
	float rr = radius / cam_r;
	float disc = bn * bn - cn;
	bool hit = false;
	float tn = 0.0;
	if (cn > 0.0 && disc > 0.0 && bn < 0.0) {
		tn = cn / (-bn + sqrt(disc));
		hit = true;
	}
	float t = tn * cam_r;
	float tcn = max(-bn, 0.0);
	vec3 Cn = vec3(0.0, 1.0, 0.0);
	float hmin = (length(Cn + d * tcn) - rr) * cam_r;
	float cam_c_pos = cn;
	vec3 n = normalize(Cn + d * (hit ? tn : tcn));
	vec3 alb = planet_albedo(n);
	if (hit) {
		float nl = dot(n, L);
		float lit = clamp((nl + 0.06) / 1.06, 0.0, 1.0);
		vec3 pc = alb * lit * LIGHT0_COLOR * LIGHT0_ENERGY * planet_gain;
		// ضباب الحافة والمنظور الجوي
		float rim = pow(1.0 - clamp(dot(n, -d), 0.0, 1.0), 5.0);
		pc += limb_col * rim * smoothstep(-0.15, 0.35, nl) * (1.0 - atm) * 0.6 * LIGHT0_ENERGY;
		float fogf = 1.0 - exp(-t * aerial_k);
		vec3 hz = haze_col * (0.25 + 0.75 * clamp(nl + 0.2, 0.0, 1.0)) * LIGHT0_ENERGY;
		pc = mix(pc, hz, clamp(fogf, 0.0, 1.0));
		col = pc;
	} else {
		col = stars;
		// الحافة الجوية من الفضاء: هالة رفيعة حول الكوكب
		if (cam_c_pos > 0.0) {
			vec3 Pc = Cn + d * tcn;
			float nl2 = dot(normalize(Pc), L);
			float halo = exp(-max(hmin, 0.0) / 350000.0) * smoothstep(-0.25, 0.3, nl2);
			col += limb_col * halo * (1.0 - atm) * 0.8 * LIGHT0_ENERGY;
		}
		// السماء داخل الغلاف
		float up = clamp(d.y, -0.2, 1.0);
		float od = 1.0 / (max(up, 0.0) + 0.12);
		vec3 ray = rayleigh_col * (1.0 - exp(-od * 0.35)) * (0.6 + 0.4 * (1.0 + cs * cs));
		vec3 mie = mie_col * hg(cs, 0.82) * 2.5;
		col += (ray + mie) * atm * sun_k * LIGHT0_ENERGY;
		// الشمس
		float ang = acos(clamp(cs, -1.0, 1.0));
		float disk = 1.0 - smoothstep(sun_size * 0.85, sun_size, ang);
		col += LIGHT0_COLOR * disk * sun_power * sun_k;
		col += LIGHT0_COLOR * exp(-ang * 60.0) * 0.6 * sun_k * (1.0 - 0.5 * atm);
	}
	// تحت الغيوم: ضوء خافت من فوق، وتوهج حراري من تحت
	vec3 dc = deep_col * (0.35 + 0.65 * smoothstep(-0.6, 0.9, d.y));
	dc += glow_col * glow * 0.45 * (0.6 + 0.4 * smoothstep(0.5, -0.9, d.y));
	col = mix(col, dc, deep);
	if (any(isnan(col)) || any(isinf(col))) col = haze_col;
	COLOR = col;
}
