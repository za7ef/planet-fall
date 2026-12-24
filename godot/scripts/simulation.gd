extends RefCounted
class_name Simulation
## محاكاة السقوط بوحدات SI (منقولة من نسخة Swift).
## m·dv/dt = (m − ρV)·g·(−ẑ) − ½·ρ·CdA·|v−w|·(v−w) + انزلاق أفقي من الوضعية.
## التكامل الداخلي شبه ضمني للسحب (مستقر مهما كبرت الخطوة).

var model := JupiterModel.shared()

const MASS := 2000.0
const VOLUME := 0.09
const CDA_BELLY := 1.0
const CDA_HEAD := 0.35
const NOSE_RADIUS := 0.5
const START_Z := 1_000_000.0
const MAX_SUB := 400
const BOUNDS := [320_000.0, 50_000.0, -5_000.0, -35_000.0, -150_000.0, -1_000_000.0, -12_000_000.0, -35_000_000.0, -69_384_000.0]
const ZONE_WEIGHTS := [1.2, 1.6, 1.1, 1.0, 0.8, 0.7, 0.7, 0.7, 0.7]

var z := START_Z
var vz := 0.0
var x := -4_000_000.0
var y := 0.0
var vx := 0.0
var vy := 0.0

var pose := 0.0
var heading := 0.0
var turn_input := 0.0
var track_input := 0.0

var warp := 1.0
var min_warp := 1.0
var zone_seconds := 60.0
var sim_time := 0.0
var real_time := 0.0

var medium: Dictionary
var heat_flux := 0.0
var dynamic_pressure := 0.0
var mach := 0.0
var accel_g := 0.0
var wind := Vector2.ZERO
var max_mach := 0.0
var max_g := 0.0
var max_heat := 0.0
var max_pressure := 0.0
var max_temperature := 0.0
var max_speed := 0.0
var quasi_steady := false
var finished := false
var zone := 0

signal mach_cross(subsonic: bool)

func _init() -> void:
	medium = model.medium(z)

## سرعة السقوط الحر الحقيقية من مسافة r0 فوق مستوى 1 بار حتى الارتفاع الحالي.
func free_fall_speed(from_alt: float) -> float:
	var gm := JupiterModel.G * JupiterModel.MASS
	var r := model.radius_at(z)
	var r0 := model.radius_at(from_alt)
	return sqrt(2.0 * gm * (1.0 / r - 1.0 / r0))

func cda() -> float:
	return CDA_BELLY + (CDA_HEAD - CDA_BELLY) * pose

func speed() -> float:
	return sqrt(vx * vx + vy * vy + vz * vz)

func zone_index(zz: float) -> int:
	var i := 0
	while i < BOUNDS.size() - 1 and zz < BOUNDS[i]:
		i += 1
	return i

func step(real_dt: float) -> void:
	if finished:
		return
	var dt := minf(real_dt, 1.0 / 20.0)
	real_time += dt
	heading += turn_input * 1.4 * dt

	zone = zone_index(z)
	var top: float = minf(1_000_000.0 if zone == 0 else BOUNDS[zone - 1], START_Z)
	var thickness: float = top - BOUNDS[zone]
	var wgt: float = ZONE_WEIGHTS[mini(zone, ZONE_WEIGHTS.size() - 1)]
	var target := maxf(min_warp, minf(2.0e6, thickness / (maxf(absf(vz), 1.0) * zone_seconds * wgt)))
	warp = exp(log(warp) + (log(target) - log(warp)) * minf(1.0, dt * 1.5))
	var ds := dt * warp
	sim_time += ds

	var c := cda()
	var m := model.medium(z)
	var rho_eff := maxf(m.density, 1e-30)
	var net_w: float = (MASS - m.density * VOLUME) * m.gravity
	var vt := sqrt(maxf(net_w, 0.0) * 2.0 / (rho_eff * c))
	var tau := MASS / maxf(rho_eff * c * maxf(maxf(speed(), vt), 1e-3), 1e-30)
	var needed := int(ceil(ds / (0.2 * tau)))
	var prev_mach := mach
	var peak_a := 0.0

	if needed > MAX_SUB and speed() < 1.3 * vt:
		quasi_steady = true
		var n := 40
		var h := ds / float(n)
		for _i in n:
			m = model.medium(z)
			var nw: float = (MASS - m.density * VOLUME) * m.gravity
			var v := sqrt(maxf(nw, 0.0) * 2.0 / (maxf(m.density, 1e-30) * c))
			var w := model.wind(x, y, z)
			var glide := track_input * 0.35 * v
			vz = -v
			vx = w.x + glide * cos(heading)
			vy = w.y + glide * sin(heading)
			z += vz * h
			x += vx * h
			y += vy * h
			if z <= BOUNDS[BOUNDS.size() - 1]:
				break
		peak_a = m.gravity
	else:
		quasi_steady = false
		var n2 := clampi(needed, 1, MAX_SUB)
		var h2 := ds / float(n2)
		for _j in n2:
			m = model.medium(z)
			var g: float = m.gravity
			var w2 := model.wind(x, y, z)
			var rx := vx - w2.x
			var ry := vy - w2.y
			var rz := vz
			var rel := sqrt(rx * rx + ry * ry + rz * rz)
			var k: float = 0.5 * m.density * c * rel / MASS
			var buoy_g: float = (MASS - m.density * VOLUME) * g / MASS
			var lift: float = track_input * 0.35 * 0.5 * m.density * c * rz * rz / MASS
			# شبه ضمني: v_rel(n+1) = (v_rel + a_ext·h) / (1 + k·h)
			var inv := 1.0 / (1.0 + k * h2)
			var nrx := (rx + lift * cos(heading) * h2) * inv
			var nry := (ry + lift * sin(heading) * h2) * inv
			var nrz := (rz - buoy_g * h2) * inv
			var ax := (nrx - rx) / h2
			var ay := (nry - ry) / h2
			var az := (nrz - rz) / h2
			peak_a = maxf(peak_a, sqrt(ax * ax + ay * ay + (az + g) * (az + g)))
			vx = nrx + w2.x
			vy = nry + w2.y
			vz = nrz
			x += vx * h2
			y += vy * h2
			z += vz * h2
			if z <= BOUNDS[BOUNDS.size() - 1]:
				break

	medium = model.medium(z)
	wind = model.wind(x, y, z)
	var rx2 := vx - wind.x
	var ry2 := vy - wind.y
	var rel2 := rx2 * rx2 + ry2 * ry2 + vz * vz
	dynamic_pressure = 0.5 * medium.density * rel2
	mach = sqrt(rel2) / medium.sound
	accel_g = peak_a / 9.80665
	heat_flux = 1.9e-4 * sqrt(medium.density / NOSE_RADIUS) * pow(sqrt(rel2), 3)

	if medium.density > 1e-6:
		max_mach = maxf(max_mach, mach)
	max_g = maxf(max_g, accel_g)
	max_heat = maxf(max_heat, heat_flux)
	max_pressure = maxf(max_pressure, medium.pressure)
	max_temperature = maxf(max_temperature, medium.temperature)
	max_speed = maxf(max_speed, speed())

	if medium.density > 1e-6:
		if prev_mach >= 1.0 and mach < 1.0:
			mach_cross.emit(true)
		if prev_mach < 1.0 and mach >= 1.0 and prev_mach > 0.0:
			mach_cross.emit(false)

	zone = zone_index(z)
	if z <= BOUNDS[BOUNDS.size() - 1]:
		finished = true
