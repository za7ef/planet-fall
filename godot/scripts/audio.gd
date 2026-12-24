extends Node
class_name AudioEngine
## صوت إجرائي: تنفّس وطنين البدلة دائمًا (الهواء داخل الخوذة)، والريح فقط مع وجود وسط.
## الفضاء صامت. الموسيقى نغمة هادئة تظهر في اللحظات المهمة فقط.

const RATE := 22050.0
var player: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback

var wind_level := 0.0      # 0..1 من الضغط الديناميكي
var wind_tone := 0.3       # 0..1 الحدّة من ماخ
var muffle := 0.0          # كتم مع الضغط
var breath_rate := 1.0
var master := 1.0
var _swell := 0.0
var _swell_target := 0.0
var _thunder := 0.0
var _thunder_delay := -1.0
var _boom := 0.0

var _t := 0.0
var _ph := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _lp1 := 0.0
var _lp2 := 0.0
var _bp := 0.0
var _bl := 0.0
var _th := 0.0
var _wl := 0.0
var _rng := RandomNumberGenerator.new()
const PAD := [110.0, 164.81, 220.0, 277.18]

func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.15
	player = AudioStreamPlayer.new()
	player.stream = gen
	player.volume_db = -4.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback()

func swell(amount: float = 1.0) -> void:
	_swell_target = clampf(amount, 0.0, 1.0)

func thunder(distance_m: float, sound_speed: float) -> void:
	_thunder_delay = clampf(distance_m / maxf(sound_speed, 1.0), 0.2, 8.0)

func sonic_boom() -> void:
	_boom = 1.0

func _process(delta: float) -> void:
	if playback == null:
		return
	_swell = move_toward(_swell, _swell_target, delta * 0.25)
	_swell_target = maxf(0.0, _swell_target - delta * 0.04)
	if _thunder_delay >= 0.0:
		_thunder_delay -= delta
		if _thunder_delay < 0.0:
			_thunder = 1.0
	var n := playback.get_frames_available()
	if n <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(n)
	var dt := 1.0 / RATE
	var wl_target := wind_level
	var cut := lerpf(0.02, 0.25, wind_tone) * (1.0 - 0.7 * muffle)
	for i in n:
		_t += dt
		# طنين البدلة
		_ph[0] = fmod(_ph[0] + 58.0 * dt, 1.0)
		_ph[1] = fmod(_ph[1] + 117.0 * dt, 1.0)
		var hum := sin(TAU * _ph[0]) * 0.020 + sin(TAU * _ph[1]) * 0.008
		# تنفّس: شهيق 1.6 ث، زفير 2.2 ث، وقفة
		var cyc := fmod(_t * breath_rate, 4.6)
		var env := 0.0
		if cyc < 1.6:
			env = sin(PI * cyc / 1.6) * 0.8
		elif cyc < 3.8:
			env = sin(PI * (cyc - 1.6) / 2.2)
		var nz := _rng.randf() * 2.0 - 1.0
		_bp += (nz - _bp) * 0.18
		_bl += (_bp - _bl) * 0.35
		var breath := (_bp - _bl) * env * 0.10
		# ريح
		_wl += (wl_target - _wl) * 0.0005
		_lp1 += (nz - _lp1) * cut
		_lp2 += (_lp1 - _lp2) * cut
		var wind := _lp2 * _wl * 0.9
		# رعد وضربة صوتية
		var rumble := 0.0
		if _thunder > 0.001 or _boom > 0.001:
			_th += (nz - _th) * 0.01
			rumble = _th * (_thunder * 3.0 + _boom * 4.0)
			_thunder *= 0.99993
			_boom *= 0.9997
		# موسيقى
		var pad := 0.0
		if _swell > 0.001:
			for k in 4:
				_ph[2 + k] = fmod(_ph[2 + k] + PAD[k] * (1.0 + 0.002 * k) * dt, 1.0)
				pad += sin(TAU * _ph[2 + k])
			pad *= 0.018 * _swell
		var s := clampf((hum + breath + wind + rumble + pad) * master, -1.0, 1.0)
		buf[i] = Vector2(s, s)
	playback.push_buffer(buf)
