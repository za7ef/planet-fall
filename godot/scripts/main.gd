extends Node3D
## السقوط في الكواكب — نسخة Godot.
## الكاميرا ثابتة عند الأصل دائمًا (أصل عائم)، والكوكب والغيوم يتحركون حولها بالمقياس الحقيقي بالمتر.

const R := JupiterModel.LOCAL_RADIUS
const INTRO_FROM := 600_000_000.0     # 600 ألف كم
const GRS_LAT := -20.74
const GRS_LON := -46.4
const RELEASES_API := "https://api.github.com/repos/za7ef/planet-fall/releases?per_page=10"
const RELEASES_PAGE := "https://github.com/za7ef/planet-fall/releases"

# طبقات الغيوم بالمتر فوق مستوى 1 بار (من نماذج التكاثف: أمونيا، هيدروكبريتيد الأمونيوم، ماء)
const DECKS := [
	{"floor": 6_000.0, "ceil": 42_000.0, "active_above": -4_000.0, "coverage": 0.77, "density": 0.9,
		"ambient": Color(0.93, 0.82, 0.68), "tint": Color(0.20, 0.16, 0.14), "atmos": Color(0.78, 0.62, 0.52), "ao": Color(0.55, 0.22, 0.10, 0.5)},
	{"floor": -30_000.0, "ceil": -9_000.0, "active_above": -40_000.0, "coverage": 0.80, "density": 1.1,
		"ambient": Color(0.78, 0.56, 0.36), "tint": Color(0.18, 0.11, 0.06), "atmos": Color(0.55, 0.38, 0.24), "ao": Color(0.35, 0.16, 0.05, 0.6)},
	{"floor": -110_000.0, "ceil": -52_000.0, "active_above": -175_000.0, "coverage": 0.84, "density": 1.4,
		"ambient": Color(0.80, 0.80, 0.84), "tint": Color(0.10, 0.09, 0.10), "atmos": Color(0.30, 0.24, 0.20), "ao": Color(0.15, 0.10, 0.08, 0.7)},
]
const QUALITY_NAMES := ["منخفضة", "عالية", "قصوى"]

var model := JupiterModel.shared()
var sim: Simulation
var ui: GameUI
var audio: AudioEngine
var env: Environment
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var cam_attr: CameraAttributesPractical
var sun: DirectionalLight3D
var cam: Camera3D
var arms: Node3D
var suit: Node3D
var flash_light: OmniLight3D
var clouds: Resource
var driver: Node

var state := "menu"
var t_state := 0.0
var alt := INTRO_FROM          # الارتفاع المرسوم (م)
var view_third := false
var look_yaw := 0.0
var look_pitch := -62.0
var orbit_angle := 0.0
var clouds_on := true
var quality := 1
var demo := false
var movie := false
var deck := -1
var build_number := 0
var version_name := "2.0.0"
var shown_zone := -1
var shown_events := {}
var shown_lightning := false
var next_flash := 3.0
var flash_level := 0.0
var cinematic_focus := 0.0
var best_depth := 0.0
var cfg := ConfigFile.new()
var test_alt := -1e13
var raw_clouds := false
var cov_add := 0.0
var den_mul := 1.0

func _ready() -> void:
	demo = "--demo" in OS.get_cmdline_user_args() or "--demo" in OS.get_cmdline_args()
	movie = OS.has_feature("movie") or Engine.get_write_movie_path() != ""
	Engine.max_fps = 60
	_load_version()
	_load_settings()
	_build_world()
	_build_suit()
	_build_arms()
	_build_clouds()
	ui = GameUI.new()
	add_child(ui)
	ui.version_text = "الإصدار %s (Build %d)" % [version_name, build_number]
	audio = AudioEngine.new()
	add_child(audio)
	_connect_ui()
	_apply_quality()
	_reset_sim()
	_set_state("menu")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--testalt="):
			test_alt = float(a.substr(10))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--far="):
			cam.far = float(a.substr(6))
		if a == "--notaa":
			get_viewport().use_taa = false
			get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		if a == "--nofog":
			env.fog_enabled = false
			env.glow_enabled = false
		if a.begins_with("--cov="):
			cov_add = float(a.substr(6))
		if a.begins_with("--den="):
			den_mul = float(a.substr(6))
		if a.begins_with("--near="):
			cam.near = float(a.substr(7))
		if a == "--noshadow":
			sun.shadow_enabled = false
		if a.begins_with("--atmd="):
			clouds.set("atmospheric_density", float(a.substr(7)))
		if a == "--noattr":
			world_env.camera_attributes = null
		if a == "--noadj":
			env.adjustment_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		if a == "--procsky":
			env.sky.sky_material = ProceduralSkyMaterial.new()
	if "--noclouds" in OS.get_cmdline_user_args():
		clouds_on = false
	if test_alt > -1e12:
		_set_state("test")
	elif demo:
		call_deferred("_start_intro")
	else:
		_check_update()

# ───────────────────────── الإعداد

func _load_version() -> void:
	var f := FileAccess.open("res://version.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			version_name = str(d.get("version", version_name))
			build_number = int(d.get("build", 0))

func _load_settings() -> void:
	cfg.load("user://settings.cfg")
	clouds_on = bool(cfg.get_value("gfx", "clouds", true))
	quality = int(cfg.get_value("gfx", "quality", 1))
	best_depth = float(cfg.get_value("stats", "best_depth", 0.0))

func _save_settings() -> void:
	cfg.set_value("gfx", "clouds", clouds_on)
	cfg.set_value("gfx", "quality", quality)
	cfg.set_value("stats", "best_depth", best_depth)
	cfg.save("user://settings.cfg")

func _build_world() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("star_map", _star_texture())
	sky_mat.set_shader_parameter("albedo_map", load("res://media/jupiter_4k.jpg"))
	sky_mat.set_shader_parameter("grs_map", load("res://media/grs_decal.png"))
	sky_mat.set_shader_parameter("to_geo", _geo_basis())
	sky_mat.set_shader_parameter("radius", R)
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.015
	env.glow_hdr_threshold = 1.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.4
	env.volumetric_fog_enabled = false
	env.volumetric_fog_length = 3000.0
	env.volumetric_fog_detail_spread = 2.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.04
	world_env = WorldEnvironment.new()
	world_env.environment = env
	world_env.compositor = Compositor.new()
	cam_attr = CameraAttributesPractical.new()
	cam_attr.dof_blur_near_enabled = false
	cam_attr.dof_blur_near_distance = 0.45
	cam_attr.dof_blur_near_transition = 0.3
	cam_attr.dof_blur_amount = 0.06
	world_env.camera_attributes = cam_attr
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34.0, 112.0, 0.0)
	sun.light_energy = 1.7
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.light_angular_distance = 0.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 8.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	add_child(sun)

	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 400000.0
	cam.fov = 62.0
	add_child(cam)
	cam.make_current()

	flash_light = OmniLight3D.new()
	flash_light.light_energy = 0.0
	flash_light.omni_range = 120_000.0
	flash_light.light_color = Color(0.75, 0.82, 1.0)
	flash_light.shadow_enabled = false
	add_child(flash_light)

## من إحداثيات الجسم (x شرق، y فوق، z شمال عند البقعة) إلى الإحداثيات الجغرافية للخريطة.
func _geo_basis() -> Basis:
	var la := deg_to_rad(GRS_LAT)
	var lo := deg_to_rad(GRS_LON)
	var up := Vector3(cos(la) * cos(lo), sin(la), cos(la) * sin(lo))
	var east := Vector3(-sin(lo), 0.0, cos(lo))
	var north := Vector3(-sin(la) * cos(lo), cos(la), -sin(la) * sin(lo))
	return Basis(east, up, north)

func _star_texture() -> ImageTexture:
	var w := 4096
	var h := 2048
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1995
	for i in 9000:
		# توزيع منتظم على الكرة
		var u := rng.randf()
		var v := acos(2.0 * rng.randf() - 1.0) / PI
		var x := int(u * w) % w
		var y := clampi(int(v * h), 0, h - 1)
		var b := pow(rng.randf(), 7.0) * 2.2 + 0.05
		var tint := Color(1.0, 0.95, 0.9).lerp(Color(0.75, 0.85, 1.0), rng.randf())
		img.set_pixel(x, y, tint * b)
	return ImageTexture.create_from_image(img)

func _mat(c: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

func _capsule(parent: Node3D, a: Vector3, b: Vector3, r: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = a.distance_to(b) + 2.0 * r
	cm.radial_segments = 24
	cm.rings = 6
	mi.mesh = cm
	mi.material_override = m
	parent.add_child(mi)
	mi.position = (a + b) * 0.5
	var dir := (b - a).normalized()
	var axis := Vector3.UP.cross(dir)
	if axis.length() > 1e-5:
		mi.basis = Basis(axis.normalized(), Vector3.UP.angle_to(dir))
	return mi

func _sphere(parent: Node3D, p: Vector3, r: float, m: Material, sc := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = 2.0 * r
	s.radial_segments = 32
	s.rings = 16
	mi.mesh = s
	mi.material_override = m
	mi.position = p
	mi.scale = sc
	parent.add_child(mi)
	return mi

func _box(parent: Node3D, p: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	mi.position = p
	parent.add_child(mi)
	return mi

## بدلة خيالية (مرسومة إجرائيًا) للقطات الخارجية. الجسم بطنه للأسفل ورأسه نحو −z.
func _build_suit() -> void:
	suit = Node3D.new()
	add_child(suit)
	var body := Node3D.new()
	body.rotation_degrees = Vector3(-90, 0, 0)   # من الوقوف إلى البطن للأسفل
	suit.add_child(body)
	var fabric := _mat(Color(0.92, 0.91, 0.88), 0.85)
	var joint := _mat(Color(0.55, 0.56, 0.58), 0.6, 0.3)
	var dark := _mat(Color(0.12, 0.12, 0.13), 0.7)
	var visor := _mat(Color(0.95, 0.70, 0.30), 0.06, 1.0)
	var metal := _mat(Color(0.7, 0.7, 0.72), 0.35, 1.0)
	_capsule(body, Vector3(0, 0.95, 0), Vector3(0, 1.45, 0), 0.23, fabric)        # جذع
	_box(body, Vector3(0, 1.25, -0.24), Vector3(0.44, 0.58, 0.2), fabric)         # حقيبة
	_box(body, Vector3(0, 1.30, 0.21), Vector3(0.26, 0.18, 0.06), joint)          # لوحة الصدر
	_sphere(body, Vector3(0, 1.78, 0), 0.165, fabric)                              # خوذة
	_sphere(body, Vector3(0, 1.79, 0.045), 0.135, visor, Vector3(1.0, 0.85, 0.9))  # زجاج ذهبي
	_capsule(body, Vector3(0, 1.62, 0), Vector3(0, 1.66, 0), 0.12, metal)          # حلقة الرقبة
	for s in [-1.0, 1.0]:
		_capsule(body, Vector3(0.27 * s, 1.50, 0), Vector3(0.42 * s, 1.20, 0.05), 0.075, fabric)
		_capsule(body, Vector3(0.42 * s, 1.20, 0.05), Vector3(0.55 * s, 1.55, 0.18), 0.065, fabric)
		_sphere(body, Vector3(0.57 * s, 1.60, 0.2), 0.06, dark)
		_capsule(body, Vector3(0.12 * s, 0.85, 0), Vector3(0.18 * s, 0.45, 0.12), 0.09, fabric)
		_capsule(body, Vector3(0.18 * s, 0.45, 0.12), Vector3(0.20 * s, 0.08, -0.05), 0.08, fabric)
		_box(body, Vector3(0.20 * s, 0.0, 0.0), Vector3(0.13, 0.1, 0.26), dark)
		_capsule(body, Vector3(0.42 * s, 1.20, 0.05), Vector3(0.42 * s, 1.205, 0.05), 0.08, joint)
	body.position = Vector3(0, 0, 0)
	suit.visible = false

## ذراعان وقفازان أمام الكاميرا في منظور الخوذة.
func _build_arms() -> void:
	arms = Node3D.new()
	cam.add_child(arms)
	var fabric := _mat(Color(0.90, 0.89, 0.86), 0.9)
	var glove := _mat(Color(0.82, 0.82, 0.80), 0.75)
	var grip := _mat(Color(0.10, 0.10, 0.11), 0.6)
	var cuff := _mat(Color(0.62, 0.64, 0.68), 0.3, 0.9)
	for s in [-1.0, 1.0]:
		var elbow := Vector3(0.20 * s, -0.50, -0.16)
		var wrist := Vector3(0.115 * s, -0.25, -0.50)
		_capsule(arms, elbow, wrist, 0.06, fabric)
		_capsule(arms, wrist + (elbow - wrist).normalized() * 0.03, wrist, 0.064, cuff)
		var hand := Node3D.new()
		hand.position = wrist + (wrist - elbow).normalized() * 0.06
		hand.look_at_from_position(hand.position, hand.position + (wrist - elbow).normalized(), Vector3.UP)
		arms.add_child(hand)
		_sphere(hand, Vector3.ZERO, 0.055, glove, Vector3(1.0, 0.55, 1.15))
		_sphere(hand, Vector3(0, -0.018, 0), 0.05, grip, Vector3(0.95, 0.4, 1.05))
		for f in 4:
			var fx: float = (-0.033 + 0.022 * f) * s
			_capsule(hand, Vector3(fx, 0.0, -0.045), Vector3(fx, -0.012, -0.10 + 0.006 * absf(f - 1.5)), 0.012, glove)
		_capsule(hand, Vector3(-0.045 * s, -0.005, -0.01), Vector3(-0.07 * s, -0.02, -0.055), 0.013, glove)
	arms.visible = false

func _build_clouds() -> void:
	var base: Resource = load("res://addons/SunshineClouds2/ExampleCloudsResource.tres")
	clouds = base
	clouds.set("extra_large_used_as_mask", false)
	if "--rawclouds" in OS.get_cmdline_user_args():
		raw_clouds = true
		clouds.set("enabled", true)
		var ds: Script = load("res://addons/SunshineClouds2/SunshineCloudsDriver.gd")
		driver = ds.new()
		add_child(driver)
		driver.set("tracked_directional_lights", [sun] as Array[DirectionalLight3D])
		driver.set("clouds_resource", clouds)
		driver.set("update_continuously", true)
		return
	clouds.set("extra_large_noise_scale", 600_000.0)
	clouds.set("large_noise_scale", 160_000.0)
	clouds.set("medium_noise_scale", 36_000.0)
	clouds.set("small_noise_scale", 9_000.0)
	clouds.set("curl_noise_strength", 7_000.0)
	clouds.set("clouds_detail_power", 0.9)
	clouds.set("min_step_distance", 250.0)
	clouds.set("max_step_distance", 2500.0)
	clouds.set("lighting_travel_distance", 24_000.0)
	clouds.set("accumulation_decay", 0.55)
	clouds.set("atmospheric_density", 0.0)
	clouds.set("atmosphere_simple_blend", 0.0)
	clouds.set("fog_effect_ground", 0.0)
	clouds.set("enabled", false)
	var dscript: Script = load("res://addons/SunshineClouds2/SunshineCloudsDriver.gd")
	driver = dscript.new()
	add_child(driver)
	if not "--b1" in OS.get_cmdline_user_args():
		driver.set("ambience_sample_environment", env)
	driver.set("tracked_directional_lights", [sun] as Array[DirectionalLight3D])
	driver.set("tracked_point_lights", [flash_light] as Array[OmniLight3D])
	driver.set("wind_direction", Vector3(1.0, 0.0, 0.3))
	driver.set("extra_large_structures_wind_speed", 0.0)
	driver.set("large_structures_wind_speed", 0.0)
	driver.set("medium_structures_wind_speed", 6.0)
	driver.set("small_structures_wind_speed", 3.0)
	driver.set("clouds_resource", clouds)
	driver.set("update_continuously", true)

func _connect_ui() -> void:
	ui.start_pressed.connect(_start_intro)
	ui.skip_pressed.connect(_skip_intro)
	ui.pose_toggled.connect(func():
		sim.pose = 0.0 if sim.pose > 0.5 else 1.0
		ui.btn_pose.text = "وضعية: رأس للأسفل" if sim.pose > 0.5 else "وضعية: بطن")
	ui.track_changed.connect(func(on: bool): sim.track_input = 1.0 if on else 0.0)
	ui.view_toggled.connect(func():
		view_third = not view_third
		ui.btn_view.text = "منظور: خارجي" if view_third else "منظور: خوذة")
	ui.clouds_toggled.connect(func():
		clouds_on = not clouds_on
		_save_settings()
		ui.btn_clouds.text = "غيوم: تشغيل" if clouds_on else "غيوم: إيقاف")
	ui.quality_cycled.connect(func():
		quality = (quality + 1) % 3
		_save_settings()
		_apply_quality())
	ui.restart_pressed.connect(func():
		_reset_sim()
		_start_intro())
	ui.btn_clouds.text = "غيوم: تشغيل" if clouds_on else "غيوم: إيقاف"

func _apply_quality() -> void:
	var vp := get_viewport()
	ui.btn_quality.text = "جودة: " + QUALITY_NAMES[quality]
	if movie:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 1.0
		vp.use_taa = not ("--notaa" in OS.get_cmdline_user_args())
		clouds.set("resolution_scale", 1)
		clouds.set("max_step_count", 160.0)
		clouds.set("max_lighting_steps", 12.0)
		return
	match quality:
		0:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 0.59
			clouds.set("resolution_scale", 2)
			clouds.set("max_step_count", 140.0)
			clouds.set("max_lighting_steps", 10.0)
		1:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 0.77
			clouds.set("resolution_scale", 1)
			clouds.set("max_step_count", 220.0)
			clouds.set("max_lighting_steps", 18.0)
		2:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 1.0
			clouds.set("resolution_scale", 1)
			clouds.set("max_step_count", 300.0)
			clouds.set("max_lighting_steps", 32.0)

func _reset_sim() -> void:
	sim = Simulation.new()
	sim.mach_cross.connect(_on_mach)
	if demo:
		sim.zone_seconds = 7.0
	shown_zone = -1
	shown_events = {}
	shown_lightning = false

# ───────────────────────── الحالات

func _set_state(s: String) -> void:
	state = s
	t_state = 0.0
	ui.menu.visible = s == "menu"
	ui.hud.visible = s == "fall"
	ui.skip_btn.visible = s == "intro"
	ui.end_panel.visible = s == "end"
	if s == "menu":
		alt = 140_000_000.0
		look_pitch = -90.0

func _start_intro() -> void:
	ui.info_panel.visible = false
	_set_state("intro")
	alt = INTRO_FROM
	audio.swell(0.8)

func _skip_intro() -> void:
	if state == "intro":
		_begin_fall()

func _begin_fall() -> void:
	sim.z = Simulation.START_Z
	sim.vz = -sim.free_fall_speed(INTRO_FROM)
	ui.show_title("")
	_set_state("fall")
	view_third = false
	ui.btn_view.text = "منظور: خوذة"
	look_yaw = 0.0
	look_pitch = -62.0

func _on_mach(subsonic: bool) -> void:
	if subsonic and not shown_events.has("mach"):
		shown_events["mach"] = true
		ui.show_subtitle("نزلت تحت سرعة الصوت المحلية. في غلاف المشتري سرعة الصوت حوالي 950 م/ث عند 1 بار، تقريبًا ثلاث أضعاف الأرض.", 7.0)
		audio.sonic_boom()
		Input.vibrate_handheld(60)

# ───────────────────────── الإدخال

func _unhandled_input(event: InputEvent) -> void:
	if state != "fall" and state != "menu":
		return
	var rel := Vector2.ZERO
	if event is InputEventScreenDrag:
		rel = event.relative
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		rel = event.relative
	if rel != Vector2.ZERO and state == "fall":
		look_yaw -= rel.x * 0.15
		look_pitch = clampf(look_pitch - rel.y * 0.15, -89.0, 30.0)

# ───────────────────────── الإطار

func _process(delta: float) -> void:
	t_state += delta
	match state:
		"menu":
			_menu_camera(delta)
		"intro":
			_intro(delta)
		"fall":
			_fall(delta)
		"end":
			pass
		"test":
			alt = test_alt
			sim.z = test_alt
			arms.visible = false
			cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-8.0 - t_state * 2.0), deg_to_rad(t_state * 3.0), 0.0)), Vector3.ZERO)
	_update_world(delta)

func _menu_camera(_delta: float) -> void:
	alt = 140_000_000.0
	suit.visible = false
	arms.visible = false
	cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-90.0), 0.0, deg_to_rad(t_state * 0.6))), Vector3.ZERO)
	ui.set_letterbox(0.0)
	cam.fov = 62.0
	cinematic_focus = 0.0

## مقدمة سينمائية بزمن حقيقي (مسرّعة ومعلنة في «حول التطبيق»).
func _intro(_delta: float) -> void:
	var sp := 1.35 if demo else 1.0
	var t := t_state * sp
	ui.set_letterbox(clampf(t / 2.0, 0.0, 1.0) * (1.0 - clampf((t - 36.0) / 2.0, 0.0, 1.0)))
	suit.visible = false
	arms.visible = false
	cam.fov = 50.0
	if t < 7.0:
		# لقطة 1: نجوم وصمت، والعنوان
		alt = INTRO_FROM
		var b := Basis.from_euler(Vector3(deg_to_rad(10.0 + t * 0.5), deg_to_rad(200.0 + t * 1.2), 0.0))
		cam.transform = Transform3D(b, Vector3.ZERO)
		ui.show_title("السقوط في الكواكب")
		ui.title_label.modulate.a = clampf((t - 1.2) / 1.5, 0.0, 1.0) * clampf((6.4 - t) / 1.2, 0.0, 1.0)
	elif t < 20.0:
		# لقطة 2: المشتري كاملًا، دفع بطيء
		var f := (t - 7.0) / 13.0
		f = f * f * (3.0 - 2.0 * f)
		alt = exp(lerpf(log(INTRO_FROM), log(1.15e8), f))
		ui.title_label.modulate.a = 0.0
		var tilt := lerpf(-74.0, -88.0, f)
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(tilt), deg_to_rad(18.0), deg_to_rad(4.0 - 6.0 * f))), Vector3.ZERO)
		if t > 9.0 and t < 9.2:
			ui.show_subtitle("صمت تام… لا هواء ولا صوت، إلا أنفاسك داخل الخوذة.", 5.0)
		if t > 15.0 and t < 15.2:
			ui.show_subtitle("تحتك البقعة الحمراء العظيمة، إعصار أكبر من الأرض.", 4.5)
	elif t < 31.0:
		# لقطة 3: دوران حول البدلة والمشتري خلفها
		var f2 := (t - 20.0) / 11.0
		alt = exp(lerpf(log(2.2e7), log(2.6e6), f2))
		suit.visible = true
		var ang := lerpf(0.4, 2.2, f2)
		var dist := lerpf(3.2, 2.4, f2)
		var p := Vector3(sin(ang) * dist, 1.2 - f2 * 0.4, cos(ang) * dist)
		cam.transform = Transform3D(Basis(), p).looking_at(Vector3(0, -0.4, 0), Vector3.UP)
		cam.fov = 40.0
		if t > 21.0 and t < 21.2:
			ui.show_subtitle("بدلة خيالية لا تنكسر، بثقل أوزميوم عشان ما تطفو في الأعماق.", 5.0)
	elif t < 38.0:
		# لقطة 4: من داخل الخوذة
		var f3 := (t - 31.0) / 7.0
		alt = exp(lerpf(log(2.6e6), log(Simulation.START_Z), f3))
		arms.visible = true
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-62.0), 0.0, 0.0)), Vector3.ZERO)
		cam.fov = 62.0
		if t > 31.5 and t < 31.7:
			var v := sim.free_fall_speed(INTRO_FROM) / 1000.0
			ui.show_subtitle("سرعتك الحين %.0f كم/ث. سقوط حر حقيقي من 600 ألف كم، وبعد ثواني يبدأ الغلاف الجوي." % v, 6.0)
			audio.swell(1.0)
	else:
		_begin_fall()

func _fall(delta: float) -> void:
	# خطوات الفيزياء (تقسيم الإطار الطويل في وضع التسجيل)
	var rem := delta
	while rem > 1e-6 and not sim.finished:
		var h := minf(rem, 1.0 / 20.0)
		sim.step(h)
		rem -= h
	alt = sim.z
	var m: Dictionary = sim.medium

	# المنظور
	suit.visible = view_third
	arms.visible = not view_third
	if view_third:
		orbit_angle += delta * 0.08
		var dist := 3.0
		var pitch := deg_to_rad(28.0)
		var p := Vector3(sin(orbit_angle) * cos(pitch) * dist, sin(pitch) * dist, cos(orbit_angle) * cos(pitch) * dist)
		cam.transform = Transform3D(Basis(), p).looking_at(Vector3(0, -0.2, 0), Vector3.UP)
		cam.fov = 55.0
	else:
		var shake := clampf(sim.dynamic_pressure / 2.0e5, 0.0, 1.0) * 0.6
		var j := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * shake
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(look_pitch + j.y), deg_to_rad(look_yaw + j.x), 0.0)), Vector3.ZERO)
		cam.fov = 62.0
		arms.position = Vector3(0, -clampf(sim.accel_g / 400.0, 0.0, 0.06), 0)

	# الأحداث والبطاقات
	if sim.zone != shown_zone:
		shown_zone = sim.zone
		var zz: Array = Content.ZONES[mini(sim.zone, Content.ZONES.size() - 1)]
		ui.show_zone(zz[0], zz[1])
		audio.swell(0.6)
	var depth_km := -sim.z / 1000.0
	for e in Content.EVENTS:
		if depth_km >= e[0] and not shown_events.has(e[0]):
			shown_events[e[0]] = true
			ui.show_zone(e[1], e[2])
	if -sim.z > best_depth:
		best_depth = -sim.z

	# برق في طبقة الماء
	flash_level = maxf(0.0, flash_level - delta * 6.0)
	if sim.z < -45_000.0 and sim.z > -140_000.0:
		next_flash -= delta
		if next_flash <= 0.0:
			next_flash = randf_range(2.5, 7.0) if not demo else randf_range(1.0, 2.5)
			flash_level = 1.0
			var d := randf_range(8_000.0, 60_000.0)
			var a := randf() * TAU
			flash_light.position = Vector3(cos(a) * d, -randf_range(5_000.0, 30_000.0), sin(a) * d)
			audio.thunder(flash_light.position.length(), m.sound)
			if not shown_lightning:
				shown_lightning = true
				ui.show_subtitle(Content.LIGHTNING_FACT, 7.0)
	flash_light.light_energy = flash_level * flash_level * 2.5e3

	# الصوت: الريح فقط مع وسط
	var q: float = sim.dynamic_pressure
	audio.wind_level = clampf((log(maxf(q, 1e-9)) / log(10.0) + 1.0) / 6.0, 0.0, 1.0) if m.density > 1e-7 else 0.0
	audio.wind_tone = clampf(sim.mach / 3.0, 0.0, 1.0)
	audio.muffle = clampf(log(maxf(m.pressure, 1.0)) / log(10.0) / 9.0, 0.0, 1.0)
	audio.breath_rate = 1.0 + clampf(sim.accel_g / 60.0, 0.0, 0.8)

	_update_hud()
	if sim.finished:
		_finish()

func _fmt_temp(k: float) -> String:
	var c := k - 273.15
	if absf(c) >= 10000.0:
		return "%s°م" % _thousands(c)
	return "%.0f°م" % c

func _thousands(v: float) -> String:
	var s := str(int(round(absf(v))))
	var out := ""
	var n := s.length()
	for i in n:
		out += s[i]
		var left := n - i - 1
		if left > 0 and left % 3 == 0:
			out += ","
	return ("-" if v < 0.0 else "") + out

func _fmt_pressure(pa: float) -> String:
	var bar := pa / 1.0e5
	if bar < 0.001:
		if bar <= 0.0:
			return "0 بار"
		var e := floori(log(bar) / log(10.0))
		return "%.1f×10^%d بار" % [bar / pow(10.0, e), e]
	if bar < 10.0:
		return "%.3f بار" % bar
	return "%s بار" % _thousands(bar)

func _update_hud() -> void:
	var m: Dictionary = sim.medium
	var spd := sim.speed()
	var s_txt := ("%.1f كم/ث" % (spd / 1000.0)) if spd >= 1000.0 else ("%.0f م/ث" % spd)
	var h_txt: String
	if sim.z >= 0.0:
		h_txt = "الارتفاع %s كم" % _thousands(sim.z / 1000.0) if sim.z >= 10_000.0 else "الارتفاع %.1f كم" % (sim.z / 1000.0)
	else:
		h_txt = "العمق %s كم" % _thousands(-sim.z / 1000.0)
	ui.top_line.text = "%s  ·  %s" % [h_txt, s_txt]
	var lines := PackedStringArray()
	lines.append("الضغط %s  ·  الحرارة %s" % [_fmt_pressure(m.pressure), _fmt_temp(m.temperature)])
	lines.append("التسارع %.1f g  ·  أقصى تسارع %.0f g" % [sim.accel_g, sim.max_g])
	var w_txt := "×%.0f" % sim.warp if sim.warp >= 1.5 else "زمن حقيقي"
	if m.density > 1e-7:
		lines.append("ماخ %.1f  ·  %s" % [sim.mach, w_txt])
	else:
		lines.append("فراغ تقريبًا  ·  %s" % w_txt)
	if sim.quasi_steady:
		lines.append("سرعة حدية")
	ui.details.text = "\n".join(lines)

func _finish() -> void:
	_save_settings()
	var days := sim.sim_time / 86400.0
	ui.end_label.text = "\n".join(PackedStringArray([
		"أقصى تسارع: %.0f g" % sim.max_g,
		"أقصى سرعة: %.1f كم/ث" % (sim.max_speed / 1000.0),
		"أقصى رقم ماخ في الغلاف: %.1f" % sim.max_mach,
		"أعلى حرارة: %s" % _fmt_temp(sim.max_temperature),
		"أعلى ضغط: %s" % _fmt_pressure(sim.max_pressure),
		"زمن السقوط الفيزيائي: %.1f يوم (مسرّع لك)" % days,
		"البدلة خيالية ولا تنكسر؛ أي بدلة حقيقية كانت انتهت قبل عمق 1,000 كم."]))
	_set_state("end")

# ───────────────────────── العالم (الكوكب، الغيوم، السماء، الضوء)

static func _smooth(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## لون إشعاع الجسم الأسود تقريبًا (Tanner Helland)
static func _blackbody(k: float) -> Color:
	var t := clampf(k, 1000.0, 40000.0) / 100.0
	var r: float
	var g: float
	var b: float
	if t <= 66.0:
		r = 255.0
		g = 99.4708025861 * log(t) - 161.1195681661
		b = 0.0 if t <= 19.0 else 138.5177312231 * log(t - 10.0) - 305.0447927307
	else:
		r = 329.698727446 * pow(t - 60.0, -0.1332047592)
		g = 288.1221695283 * pow(t - 60.0, -0.0755148492)
		b = 255.0
	return Color(clampf(r, 0, 255) / 255.0, clampf(g, 0, 255) / 255.0, clampf(b, 0, 255) / 255.0)

func _update_world(delta: float) -> void:
	var z := alt
	var m := model.medium(z)
	var rho: float = m.density
	var atm := clampf((log(maxf(rho, 1e-12)) / log(10.0) + 8.0) / 8.0, 0.0, 1.0)
	var a1 := _smooth(0.05, 0.55, atm)

	# ضوء الشمس يخفت تحت طبقات الغيوم
	var under := 0.0
	if z < 6_000.0:
		under += 0.5 * _smooth(6_000.0, -10_000.0, z)
	if z < -9_000.0:
		under += 1.0 * _smooth(-9_000.0, -40_000.0, z)
	if z < -52_000.0:
		under += 3.0 * _smooth(-52_000.0, -130_000.0, z)
	var sun_k := exp(-under)
	sun.light_energy = 1.7 * sun_k
	sun.light_color = Color(1.0, 0.97, 0.92).lerp(Color(1.0, 0.80, 0.58), clampf(under / 2.0, 0.0, 1.0))

	# توهج حراري في الأعماق من حرارة الغاز المحسوبة (يبدأ الاحمرار المرئي قرب 800 كلفن)
	var tk: float = m.temperature
	var glow := clampf(pow(maxf(tk - 750.0, 0.0) / 1300.0, 3.0), 0.0, 1.6) if z < -150_000.0 else 0.0
	var bb := _blackbody(minf(tk, 6500.0))  # فوق ~6500 كلفن العين المتكيفة تراه أبيض، فنقف عند الأبيض بدل الأزرق
	var deep := _smooth(-9_000.0, -70_000.0, z)
	var deep_col := Color(0.42, 0.30, 0.20) * (0.15 + 0.85 * sun_k)

	var haze := Color(0.55, 0.62, 0.80).lerp(Color(0.70, 0.56, 0.42), _smooth(0.6, 0.9, atm))
	var fogd := clampf(1.0e-7 * sqrt(maxf(rho, 0.0) / 1.0e-4), 0.0, 6.0e-4) * _smooth(0.25, 0.6, atm)
	sky_mat.set_shader_parameter("cam_r", R + z)
	sky_mat.set_shader_parameter("cam_c", z * (2.0 * R + z))
	sky_mat.set_shader_parameter("atm", atm)
	sky_mat.set_shader_parameter("sun_k", sun_k)
	sky_mat.set_shader_parameter("rayleigh_col", Color(0.30, 0.45, 0.80).lerp(Color(0.62, 0.50, 0.38), _smooth(0.55, 0.85, atm)))
	sky_mat.set_shader_parameter("haze_col", haze)
	sky_mat.set_shader_parameter("aerial_k", fogd * 0.6 + 2.0e-7 * a1)
	sky_mat.set_shader_parameter("deep", deep)
	sky_mat.set_shader_parameter("deep_col", deep_col)
	sky_mat.set_shader_parameter("glow", glow)
	sky_mat.set_shader_parameter("glow_col", bb)

	env.fog_density = fogd
	env.fog_light_color = (haze * maxf(sun_k, 0.05)).lerp(deep_col, deep).lerp(bb * 0.35, clampf(glow, 0.0, 1.0) * 0.8)
	env.fog_light_energy = 1.0
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.2 * sun_k
	env.ambient_light_energy = lerpf(0.10, 0.6, a1)
	env.volumetric_fog_enabled = z < -30_000.0 and z > -400_000.0 and quality >= 1 and not movie
	env.volumetric_fog_density = 0.0002
	env.volumetric_fog_albedo = haze
	env.tonemap_exposure = (1.0 + 1.4 * clampf(under / 3.0, 0.0, 1.0)) / (1.0 + glow * 2.0)

	if raw_clouds:
		return
	# الغيوم الحجمية: الطبقة الأقرب، مثبتة بالارتفاع الحقيقي حول الكاميرا
	var want := -1
	if clouds_on and z < 240_000.0:
		for i in DECKS.size():
			if z > DECKS[i].active_above:
				want = i
				break
	if want != deck:
		deck = want
		if deck >= 0:
			var dk: Dictionary = DECKS[deck]
			clouds.set("clouds_coverage", clampf(dk.coverage + cov_add, 0.0, 1.0))
			clouds.set("cloud_ambient_color", dk.ambient)
			clouds.set("cloud_ambient_tint", dk.tint)
			clouds.set("atmosphere_color", dk.atmos)
			clouds.set("ambient_occlusion_color", dk.ao)
	if deck >= 0:
		var dk2: Dictionary = DECKS[deck]
		var fade := 1.0 - _smooth(140_000.0, 230_000.0, z)
		clouds.set("enabled", fade > 0.01)
		clouds.set("clouds_density", 0.0 if "--d0" in OS.get_cmdline_user_args() else dk2.density * fade * den_mul)
		clouds.set("cloud_floor", dk2.floor - z)
		clouds.set("cloud_ceiling", dk2.ceil - z)
		driver.set("origin_offset", Vector3.ZERO if "--b2" in OS.get_cmdline_user_args() else Vector3(-sim.x, -z, -sim.y))
		# البقعة الحمراء تلوّن الطبقة العليا
		if deck == 0:
			var grs := clampf((1.05 - model.grs_ellipse(sim.x, sim.y)) / 0.25, 0.0, 1.0)
			clouds.set("cloud_ambient_color", (dk2.ambient as Color).lerp(Color(1.0, 0.70, 0.55), grs * 0.7))
	else:
		clouds.set("enabled", false)

	# وهج الشمس وتوهج الحافة
	var sun_dir := sun.global_transform.basis.z.normalized()
	var to_sun := cam.global_position + sun_dir * 1000.0
	var vis := 0.0
	var sp := Vector2(0.5, -1.0)
	if not cam.is_position_behind(to_sun):
		var vs := get_viewport().get_visible_rect().size
		var px := cam.unproject_position(to_sun)
		sp = px / vs
		vis = clampf(1.2 - maxf(absf(sp.x - 0.5), absf(sp.y - 0.5)) * 1.6, 0.0, 1.0)
	vis *= sun_k * (1.0 - 0.8 * _smooth(0.5, 0.9, atm))
	var heat := 0.0
	if state == "fall":
		heat = clampf((log(maxf(sim.heat_flux, 1.0)) / log(10.0) - 5.0) / 3.0, 0.0, 1.0)
	var gm := ui.glare_mat
	gm.set_shader_parameter("sun_pos", sp)
	gm.set_shader_parameter("sun_vis", vis)
	var vsz := get_viewport().get_visible_rect().size
	gm.set_shader_parameter("aspect", vsz.y / maxf(vsz.x, 1.0))
	gm.set_shader_parameter("heat", heat)
	gm.set_shader_parameter("visor", 1.0 if arms.visible else 0.0)
	gm.set_shader_parameter("flash", flash_level * 0.12 * (1.0 if deck == 2 else 0.4))

	cam_attr.dof_blur_near_enabled = arms.visible

# ───────────────────────── التحقق من التحديث (طلب واحد لصفحة GitHub العامة، بلا أي بيانات عنك)

func _check_update() -> void:
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var data = JSON.parse_string(body.get_string_from_utf8())
		if not (data is Array):
			return
		var best := 0
		for r in data:
			if r is Dictionary:
				var tag := str(r.get("tag_name", ""))
				if tag.begins_with("build-") and tag.substr(6).is_valid_int():
					best = maxi(best, int(tag.substr(6)))
		if best > build_number and build_number > 0:
			ui.update_btn.text = "تحديث متوفر: Build %d" % best
			ui.update_btn.visible = true
			ui.update_btn.pressed.connect(func(): OS.shell_open(RELEASES_PAGE)))
	req.request(RELEASES_API, PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: PlanetFall"]))
