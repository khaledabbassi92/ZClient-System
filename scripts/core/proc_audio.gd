class_name ProcAudio
extends RefCounted
## Procedural sound synthesis: every sound in the game is generated from math at startup, so the
## project ships with zero audio files. When real recordings exist later, HorrorAudio can load
## them under the same names and nothing else changes.
##
## Loops are built so that every sine completes a whole number of cycles inside the loop length
## (e.g. 55.375 Hz * 8 s = 443 cycles) and noise beds are cross-faded, so they repeat seamlessly.

const RATE := 22050
const TAU_F := TAU

# ---------------------------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------------------------
static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b

static func _noise(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		b[i] = rng.randf() * 2.0 - 1.0
	return b

static func _lowpass(b: PackedFloat32Array, cutoff_hz: float) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU_F * cutoff_hz / RATE)
	var y := 0.0
	var out := PackedFloat32Array()
	out.resize(b.size())
	for i in b.size():
		y += a * (b[i] - y)
		out[i] = y
	return out

static func _highpass(b: PackedFloat32Array, cutoff_hz: float) -> PackedFloat32Array:
	var lp := _lowpass(b, cutoff_hz)
	var out := PackedFloat32Array()
	out.resize(b.size())
	for i in b.size():
		out[i] = b[i] - lp[i]
	return out

static func _normalize(b: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0001
	for v in b:
		m = maxf(m, absf(v))
	var k := peak / m
	for i in b.size():
		b[i] *= k
	return b

static func _loopable(raw: PackedFloat32Array, n: int, xf: int) -> PackedFloat32Array:
	## raw has n + xf samples. Cross-fades the tail into the head so out[n-1] -> out[0] is smooth.
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var v := raw[i]
		if i < xf:
			var w := float(i) / float(xf)
			v = raw[i] * w + raw[n + i] * (1.0 - w)
		out[i] = v
	return out

static func _to_stream(b: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n := b.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(b[i], -1.0, 1.0) * 32000.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = RATE
	st.stereo = false
	st.data = bytes
	if loop:
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = n
	return st

static func _thump(b: PackedFloat32Array, start_s: float, amp: float, f0: float, f1: float, decay: float) -> void:
	var start := int(start_s * RATE)
	var phase := 0.0
	for i in range(start, b.size()):
		var t := float(i - start) / RATE
		var env := exp(-t * decay)
		if env < 0.002:
			break
		var f := f1 + (f0 - f1) * exp(-t * 30.0)
		phase += TAU_F * f / RATE
		b[i] += amp * sin(phase) * env

# ---------------------------------------------------------------------------------------------
# loops
# ---------------------------------------------------------------------------------------------
static func drone() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1001
	var secs := 8.0
	var n := int(secs * RATE)
	var wind := _loopable(_lowpass(_noise(n + RATE / 2, rng), 260.0), n, RATE / 2)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var lfo := 0.72 + 0.28 * sin(TAU_F * 0.125 * t)
		var s := 0.50 * sin(TAU_F * 55.0 * t)
		s += 0.45 * sin(TAU_F * 55.375 * t)                 # slow beating against 55 Hz
		s += 0.34 * sin(TAU_F * 27.5 * t)
		s += 0.16 * sin(TAU_F * 82.5 * t + 0.8 * sin(TAU_F * 0.125 * t))
		s += 0.07 * sin(TAU_F * 165.0 * t)
		b[i] = s * lfo * 0.55 + wind[i] * 9.0 * (0.6 + 0.4 * sin(TAU_F * 0.25 * t))
	return _to_stream(_normalize(b, 0.8), true)

static func tension() -> AudioStreamWAV:
	var secs := 8.0
	var n := int(secs * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var trem := 0.55 + 0.45 * sin(TAU_F * 4.0 * t)       # nervous 4 Hz pulse
		var swell := 0.6 + 0.4 * sin(TAU_F * 0.125 * t)
		var s := sin(TAU_F * 220.0 * t) + sin(TAU_F * 233.125 * t)   # minor second: grinds
		s += 0.8 * sin(TAU_F * 311.125 * t)                           # tritone
		s += 0.3 * sin(TAU_F * 440.0 * t * 1.0)
		b[i] = s * trem * swell
	return _to_stream(_normalize(b, 0.55), true)

static func heartbeat() -> AudioStreamWAV:
	var b := _buf(1.0)
	_thump(b, 0.00, 0.95, 75.0, 42.0, 22.0)
	_thump(b, 0.31, 0.65, 68.0, 40.0, 26.0)
	return _to_stream(_normalize(b, 0.9), true)

static func breath() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2002
	var n := int(4.0 * RATE)
	var raw := _noise(n, rng)
	var hi := _highpass(_lowpass(raw, 2600.0), 350.0)
	var lo := _lowpass(raw, 900.0)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		if t > 0.2 and t < 1.6:
			var e := sin(PI * (t - 0.2) / 1.4)
			v = hi[i] * e * e * 1.2
		elif t > 2.1 and t < 3.7:
			var e2 := sin(PI * (t - 2.1) / 1.6)
			v = lo[i] * e2 * e2 * 1.6
		b[i] = v
	return _to_stream(_normalize(b, 0.7), true)

# ---------------------------------------------------------------------------------------------
# one-shots
# ---------------------------------------------------------------------------------------------
static func gunshot(heavy: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3003 + int(heavy)
	var b := _buf(0.5 if heavy else 0.32)
	var nz := _noise(b.size(), rng)
	var body := _lowpass(nz, 1800.0 if heavy else 3200.0)
	var crack := _highpass(nz, 2500.0)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = body[i] * exp(-t * (14.0 if heavy else 24.0)) * 2.2 + crack[i] * exp(-t * 140.0) * 1.4
	_thump(b, 0.0, 1.0 if heavy else 0.6, 140.0, 48.0 if heavy else 70.0, 12.0 if heavy else 20.0)
	return _to_stream(_normalize(b, 0.9))

static func knife() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3100
	var b := _buf(0.3)
	var nz := _highpass(_noise(b.size(), rng), 1500.0)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = nz[i] * pow(sin(PI * minf(t / 0.26, 1.0)), 2.0) * 0.8
	_thump(b, 0.2, 0.5, 120.0, 60.0, 40.0)
	return _to_stream(_normalize(b, 0.7))

static func hit_flesh() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3200
	var b := _buf(0.35)
	var nz := _lowpass(_noise(b.size(), rng), 900.0)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = nz[i] * exp(-t * 18.0) * 2.5
	_thump(b, 0.0, 0.9, 95.0, 45.0, 16.0)
	return _to_stream(_normalize(b, 0.85))

static func groan(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4000 + variant
	var secs := 1.5 + 0.25 * variant
	var n := int(secs * RATE)
	var base := 62.0 + 13.0 * variant
	var f1 := 520.0 + 90.0 * variant     # "vowel" formants make it vocal instead of a buzz
	var f2 := 1000.0 + 140.0 * variant
	var breath_noise := _lowpass(_noise(n, rng), 1400.0)
	var b := PackedFloat32Array()
	b.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / secs
		var f := base * (1.0 + 0.35 * (1.0 - u)) * (1.0 + 0.03 * sin(TAU_F * (5.0 + variant) * t))
		phase += TAU_F * f / RATE
		var s := 0.0
		for k in range(1, 11):
			var hf := f * k
			var w := exp(-pow((hf - f1) / 260.0, 2.0)) + 0.6 * exp(-pow((hf - f2) / 380.0, 2.0)) + 0.12 / k
			s += sin(phase * k) * w
		var env := minf(t / 0.18, 1.0) * pow(1.0 - u, 1.4)
		b[i] = (s * 0.35 + breath_noise[i] * 0.5) * env
	return _to_stream(_normalize(b, 0.8))

static func screech() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5000
	var n := int(1.3 * RATE)
	var nz := _highpass(_noise(n, rng), 1800.0)
	var b := PackedFloat32Array()
	b.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 380.0 + 750.0 * pow(t / 1.3, 1.5) + 40.0 * sin(TAU_F * 31.0 * t)
		phase += TAU_F * f / RATE
		var s := tanh(3.0 * (sin(phase) + 0.5 * sin(phase * 2.0) + 0.3 * sin(phase * 3.0)))
		var env := minf(t / 0.05, 1.0) * exp(-t * 1.8)
		b[i] = (s * 0.5 + nz[i] * 0.45) * env
	return _to_stream(_normalize(b, 0.85))

static func whisper(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6000 + variant
	var secs := 2.2 + 0.3 * variant
	var n := int(secs * RATE)
	var nz := _noise(n, rng)
	var b := PackedFloat32Array()
	b.resize(n)
	# state-variable band-pass whose centre drifts like syllables
	var low := 0.0
	var band := 0.0
	var centre := 1400.0
	var target := 1400.0
	var syll := 3.0 + variant
	for i in n:
		var t := float(i) / RATE
		if i % 2200 == 0:
			target = rng.randf_range(900.0, 3200.0)
		centre += (target - centre) * 0.002
		var f := 2.0 * sin(PI * centre / RATE)
		var q := 0.18
		low += f * band
		var high := nz[i] - low - q * band
		band += f * high
		var gate := pow(maxf(0.0, sin(TAU_F * syll * t + 1.3 * sin(TAU_F * 0.9 * t))), 1.6)
		var env := sin(PI * t / secs)
		b[i] = band * gate * env * 0.12
	return _to_stream(_normalize(b, 0.5))

static func creak() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000
	var n := int(1.9 * RATE)
	var nz := _lowpass(_noise(n, rng), 600.0)
	var b := PackedFloat32Array()
	b.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 48.0 + 30.0 * sin(TAU_F * 2.3 * t) + 12.0 * sin(TAU_F * 7.1 * t)
		phase += TAU_F * f / RATE
		var saw := fmod(phase / TAU_F, 1.0) * 2.0 - 1.0
		var gate := 0.5 + 0.5 * sin(TAU_F * 9.0 * t + 2.0 * sin(TAU_F * 1.3 * t))
		var env := sin(PI * t / 1.9)
		b[i] = (saw * 0.7 + nz[i] * 0.6) * gate * env
	return _to_stream(_normalize(b, 0.6))

static func footstep(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8000 + variant
	var b := _buf(0.24)
	var nz := _lowpass(_noise(b.size(), rng), 520.0 + 140.0 * variant)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = nz[i] * exp(-t * 26.0) * 3.0
	_thump(b, 0.0, 0.5, 90.0, 50.0, 30.0)
	return _to_stream(_normalize(b, 0.7))

static func ui_hover() -> AudioStreamWAV:
	var b := _buf(0.07)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = sin(TAU_F * 640.0 * t) * exp(-t * 55.0) * 0.4
	return _to_stream(b)

static func ui_click() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000
	var b := _buf(0.16)
	var nz := _highpass(_noise(b.size(), rng), 3000.0)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = nz[i] * exp(-t * 160.0) * 0.8
	_thump(b, 0.0, 0.7, 170.0, 62.0, 34.0)
	return _to_stream(_normalize(b, 0.75))

static func stinger() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 10000
	var n := int(1.8 * RATE)
	var nz := _highpass(_noise(n, rng), 900.0)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var swell := pow(clampf(t / 1.15, 0.0, 1.0), 2.2)
		var cut := exp(-maxf(0.0, t - 1.15) * 5.0) if t > 1.15 else 1.0
		var s := sin(TAU_F * 233.1 * t) + sin(TAU_F * 246.9 * t) + sin(TAU_F * 349.2 * t) + sin(TAU_F * 370.0 * t)
		b[i] = (s * 0.22 + nz[i] * 0.35 * swell) * swell * cut
	_thump(b, 1.15, 1.0, 90.0, 38.0, 6.0)
	return _to_stream(_normalize(b, 0.85))

static func horn() -> AudioStreamWAV:
	var n := int(3.2 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 1.0, 1.0) * clampf((3.2 - t) / 1.2, 0.0, 1.0)
		var s := 0.0
		for f: float in [55.0, 55.9, 82.4, 110.3]:
			var ph: float = t * f
			s += (fmod(ph, 1.0) * 2.0 - 1.0) * 0.4          # saw
		b[i] = s * env
	return _to_stream(_normalize(_lowpass(b, 700.0), 0.8))

static func death() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11000
	var n := int(2.6 * RATE)
	var nz := _noise(n, rng)
	var b := PackedFloat32Array()
	b.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 30.0 + 170.0 * exp(-t * 1.6)
		phase += TAU_F * f / RATE
		var cutoff := 40.0 + 3000.0 * exp(-t * 2.2)
		var a := 1.0 - exp(-TAU_F * cutoff / RATE)
		lp += a * (nz[i] - lp)
		var env := exp(-t * 0.9)
		b[i] = (sin(phase) * 0.8 + lp * 1.4) * env
	return _to_stream(_normalize(b, 0.85))
