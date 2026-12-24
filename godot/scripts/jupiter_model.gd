extends RefCounted
class_name JupiterModel
## نموذج المشتري عند البقعة الحمراء العظيمة (منقول حرفيًا من نسخة Swift).
## الغلاف: توازن هيدروستاتيكي لغاز مثالي H₂/He (μ = 2.22 g/mol) بمنحنى حرارة من غاليليو وجونو.
## الداخل: بوليتروب n = 1 مع نظرية القشرة للجاذبية، ويُمزج النموذجان بين عمق 700 و1500 كم.

const G := 6.674e-11
const MASS := 1.89813e27
const MEAN_RADIUS := 69_911_000.0
const LOCAL_RADIUS := 70_800_000.0
const SURFACE_GRAVITY := 23.7
const MOLAR_MASS := 2.22e-3
const GAS_CONSTANT := 8.314462618
const GAMMA := 1.4
const Z_TOP := 1_000_000.0
const Z_BOTTOM := -1_500_000.0
const TABLE_STEP := 100.0

const TEMPERATURE_TABLE := [
	[1000.0, 1500.0], [800.0, 1600.0], [500.0, 900.0], [320.0, 250.0], [200.0, 170.0], [120.0, 160.0],
	[50.0, 112.0], [20.0, 125.0], [0.0, 165.0], [-20.0, 205.0], [-60.0, 280.0], [-132.0, 425.0],
	[-1000.0, 2050.0], [-12000.0, 7000.0], [-35000.0, 14000.0], [-70800.0, 20000.0]
]

var rho_center: float
var polytrope_k: float
var polytrope_surface_g: float
var _lnp := PackedFloat64Array()

static var _shared: JupiterModel
static func shared() -> JupiterModel:
	if _shared == null:
		_shared = JupiterModel.new()
	return _shared

func _init() -> void:
	rho_center = PI * MASS / (4.0 * MEAN_RADIUS * MEAN_RADIUS * MEAN_RADIUS)
	polytrope_k = 2.0 * G * MEAN_RADIUS * MEAN_RADIUS / PI
	polytrope_surface_g = G * MASS / (MEAN_RADIUS * MEAN_RADIUS)
	_build_pressure_table()

func temperature(z: float) -> float:
	var zk := z / 1000.0
	var t := TEMPERATURE_TABLE
	if zk >= t[0][0]:
		return t[0][1]
	for i in range(t.size() - 1):
		var a: Array = t[i]
		var b: Array = t[i + 1]
		if zk >= b[0]:
			var f: float = (zk - a[0]) / (b[0] - a[0])
			return a[1] + (b[1] - a[1]) * f
	return t[t.size() - 1][1]

func _gas_gravity(z: float) -> float:
	var r := LOCAL_RADIUS / (LOCAL_RADIUS + z)
	return SURFACE_GRAVITY * r * r

func _build_pressure_table() -> void:
	var n := int((Z_TOP - Z_BOTTOM) / TABLE_STEP) + 1
	_lnp.resize(n)
	var i0 := int(Z_TOP / TABLE_STEP)
	_lnp[i0] = log(1.0e5)
	var i := i0
	while i > 0:
		var z := Z_TOP - float(i) * TABLE_STEP
		_lnp[i - 1] = _lnp[i] - MOLAR_MASS * _gas_gravity(z) / (GAS_CONSTANT * temperature(z)) * TABLE_STEP
		i -= 1
	i = i0
	while i < n - 1:
		var z2 := Z_TOP - float(i) * TABLE_STEP
		_lnp[i + 1] = _lnp[i] + MOLAR_MASS * _gas_gravity(z2) / (GAS_CONSTANT * temperature(z2)) * TABLE_STEP
		i += 1

static func _smooth(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func radius_at(z: float) -> float:
	return LOCAL_RADIUS + z

## يرجع {pressure, temperature, density, gravity, sound}
func medium(z: float) -> Dictionary:
	var zc := clampf(z, Z_BOTTOM, Z_TOP)
	var fi := (Z_TOP - zc) / TABLE_STEP
	var i := clampi(int(fi), 0, _lnp.size() - 2)
	var f := fi - float(i)
	var lp: float = _lnp[i] + (_lnp[i + 1] - _lnp[i]) * f
	var t := temperature(z)
	var p_gas := exp(lp)
	var rho_gas := p_gas * MOLAR_MASS / (GAS_CONSTANT * t)
	var c_gas := sqrt(GAMMA * GAS_CONSTANT * t / MOLAR_MASS)
	var g_gas := _gas_gravity(maxf(z, -LOCAL_RADIUS * 0.5))
	var depth := -z
	var w := _smooth(700_000.0, 1_500_000.0, depth)
	if w <= 0.0:
		return {"pressure": p_gas, "temperature": t, "density": rho_gas, "gravity": g_gas, "sound": c_gas}
	var r := maxf(1.0, MEAN_RADIUS * (LOCAL_RADIUS + z) / LOCAL_RADIUS)
	var x := maxf(1e-6, PI * r / MEAN_RADIUS)
	var rho_p := rho_center * sin(x) / x
	var p_p := maxf(1.0, polytrope_k * rho_p * rho_p)
	var m_enc := 4.0 * rho_center * pow(MEAN_RADIUS, 3) / (PI * PI) * (sin(x) - x * cos(x))
	var g_p := G * m_enc / (r * r) * (SURFACE_GRAVITY / polytrope_surface_g)
	var c_p := sqrt(2.0 * polytrope_k * rho_p)
	var p := exp((1.0 - w) * log(p_gas) + w * log(p_p))
	return {"pressure": p, "temperature": t,
		"density": (1.0 - w) * rho_gas + w * rho_p,
		"gravity": (1.0 - w) * g_gas + w * g_p,
		"sound": (1.0 - w) * c_gas + w * c_p}

## كثافة فقط (أسرع، للتكامل الداخلي)
func density_gravity(z: float) -> Vector2:
	var m := medium(z)
	return Vector2(m.density, m.gravity)

## رياح البقعة: إعصار مضاد عكس عقارب الساعة. x شرقًا، y شمالًا (م).
func wind(x: float, y: float, z: float) -> Vector2:
	var a := 7_000_000.0
	var b := 5_500_000.0
	var s := sqrt((x / a) * (x / a) + (y / b) * (y / b))
	var prof: float = pow(s / 0.85, 2) if s < 0.85 else exp(-pow((s - 0.85) / 0.35, 2))
	var depth_factor: float = exp(-z / 80_000.0) if z > 0.0 else exp(z / 350_000.0)
	var gx := x / (a * a)
	var gy := y / (b * b)
	var gl := sqrt(gx * gx + gy * gy)
	if gl < 1e-20:
		return Vector2.ZERO
	var v := 170.0 * prof * depth_factor
	return Vector2(-gy / gl * v, gx / gl * v)

func grs_ellipse(x: float, y: float) -> float:
	return sqrt((x / 7_000_000.0) * (x / 7_000_000.0) + (y / 5_500_000.0) * (y / 5_500_000.0))
