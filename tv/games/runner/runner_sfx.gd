class_name RunnerSfx
extends Node
## Sound effects and a music loop for the runner, synthesized at start so the repo needs no
## audio files.

const RATE := 22050
const VOICES := 6
const BPM := 132.0

var _sounds := {}
## Synthesized once per app run, so switching back to the game is instant.
static var _cache := {}
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _music: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 7
	if _cache.is_empty():
		_synthesize()
	_sounds = _cache
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)
	_music = AudioStreamPlayer.new()
	_music.stream = _cache["music"]
	_music.volume_db = -8.0
	add_child(_music)
	_wind = AudioStreamPlayer.new()
	_wind.stream = _cache["wind"]
	_wind.volume_db = -60.0
	add_child(_wind)


func _synthesize() -> void:
	_sounds = _cache
	_sounds["coin"] = _tones([1318.5, 1975.5], 0.07, 0.35)
	_sounds["gem"] = _tones([1046.5, 1318.5, 1568.0, 2093.0], 0.06, 0.35)
	_sounds["heart"] = _tones([523.3, 659.3, 784.0, 1046.5], 0.08, 0.4)
	_sounds["magnet"] = _tones([392.0, 523.3, 392.0, 659.3], 0.07, 0.35)
	_sounds["jump"] = _sweep(280.0, 720.0, 0.22, 0.35)
	_sounds["duck"] = _sweep(520.0, 180.0, 0.2, 0.3)
	_sounds["lane"] = _noise(0.09, 0.12, 0.25)
	_sounds["punch"] = _noise(0.1, 0.25, 0.4)
	_sounds["smash"] = _crash(0.35, 0.6)
	_sounds["hit"] = _thud(0.45, 0.8)
	_sounds["barrier_hit"] = _thud(0.2, 0.7)
	_sounds["barrier_break"] = _crash(0.8, 0.9)
	_sounds["step"] = _noise(0.035, 0.08, 0.7)
	_sounds["faster"] = _sweep(400.0, 1200.0, 0.3, 0.3)
	_sounds["milestone"] = _tones([784.0, 1046.5, 1318.5, 1568.0], 0.08, 0.4)
	_sounds["turbo"] = _sweep(300.0, 1600.0, 0.5, 0.35)
	_sounds["go"] = _tones([523.3, 784.0, 1046.5], 0.12, 0.4)
	_sounds["over"] = _tones([659.3, 523.3, 440.0, 329.6], 0.16, 0.4)
	_sounds["record"] = _tones([784.0, 988.0, 1175.0, 1568.0, 1975.5], 0.09, 0.4)
	_sounds["music"] = _music_loop()
	var wind := _noise(2.0, 1.0, 0.0)
	wind.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wind.loop_end = int(RATE * 2.0)
	_sounds["wind"] = wind


func play(sound: String, volume_db := 0.0) -> void:
	if not _sounds.has(sound) or not is_inside_tree():
		return
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	voice.stream = _sounds[sound]
	voice.volume_db = volume_db
	voice.pitch_scale = _rng.randf_range(0.95, 1.05) if sound == "step" else 1.0
	voice.play()


## Music on or off, faster and a bit higher with speed (0..1). Wind gets louder with speed.
func set_running(on: bool, speed_factor: float) -> void:
	if not is_inside_tree():
		return
	if on and not _music.playing:
		_music.play()
		_wind.play()
	elif not on and _music.playing:
		_music.stop()
		_wind.stop()
	_music.pitch_scale = 0.95 + 0.2 * speed_factor
	_wind.volume_db = linear_to_db(maxf(speed_factor * speed_factor * 0.35, 0.0001))


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav


## Short square-ish notes one after the other.
static func _tones(freqs: Array, note_s: float, volume: float) -> AudioStreamWAV:
	var n := int(note_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n * freqs.size() + int(0.05 * RATE))
	for k in freqs.size():
		var f: float = freqs[k]
		for i in n:
			var t := float(i) / RATE
			var env := exp(-t * 18.0) * minf(t * 400.0, 1.0)
			var s := sin(TAU * f * t) + 0.3 * sin(TAU * 2.0 * f * t)
			out[k * n + i] += s * env * volume
	return _wav(out)


static func _sweep(from: float, to: float, length: float, volume: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * lerpf(from, to, t) / RATE
		out[i] = sin(phase) * (1.0 - t) * minf(t * 40.0, 1.0) * volume
	return _wav(out)


func _noise(length: float, volume: float, decay: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low := 0.0
	for i in n:
		var t := float(i) / n
		low = lerpf(low, _rng.randf_range(-1.0, 1.0), 0.35)
		var env := 1.0 if decay <= 0.0 else pow(1.0 - t, 1.0 + decay * 4.0)
		out[i] = low * env * volume
	return _wav(out)


func _crash(length: float, volume: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t * 12.0)
		out[i] = (_rng.randf_range(-1.0, 1.0) * 0.7 + sin(TAU * 140.0 * t) * 0.5) * env * volume
	return _wav(out)


func _thud(length: float, volume: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		phase += TAU * lerpf(120.0, 45.0, minf(t * 4.0, 1.0)) / RATE
		var env := exp(-t * 7.0)
		out[i] = (sin(phase) + _rng.randf_range(-0.4, 0.4) * exp(-t * 30.0)) * env * volume
	return _wav(out)


## Two bars of kick, hi-hat and bass, looped.
func _music_loop() -> AudioStreamWAV:
	var beat := 60.0 / BPM
	var n := int(beat * 8.0 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var bass := [55.0, 55.0, 65.4, 73.4, 55.0, 55.0, 82.4, 73.4]
	var lead := [440.0, 0.0, 523.3, 440.0, 659.3, 0.0, 587.3, 523.3,
		440.0, 0.0, 523.3, 587.3, 659.3, 784.0, 659.3, 587.3]
	var noise := 0.0
	for i in n:
		var t := float(i) / RATE
		var in_beat := fmod(t, beat)
		var in_eighth := fmod(t, beat * 0.5)
		var b := int(t / beat) % 8
		var e := int(t / (beat * 0.5)) % 16
		var kick := sin(TAU * (50.0 + 90.0 * exp(-in_beat * 30.0)) * in_beat) * exp(-in_beat * 9.0)
		noise = _rng.randf_range(-1.0, 1.0) - noise * 0.6
		var hat := noise * exp(-in_eighth * 60.0) * 0.18
		var bass_f: float = bass[b]
		var bass_s := (fmod(t * bass_f, 1.0) * 2.0 - 1.0) * 0.22 * minf(in_eighth * 50.0, 1.0)
		var lead_f: float = lead[e]
		var lead_s := 0.0
		if lead_f > 0.0:
			lead_s = (1.0 if fmod(t * lead_f, 1.0) < 0.5 else -1.0) * 0.06 * exp(-in_eighth * 6.0)
		out[i] = kick * 0.55 + hat + bass_s + lead_s
	var wav := _wav(out)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = n
	return wav
