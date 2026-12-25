extends Node
class_name SfxManager

## Generates crisp procedural WAV sound effects at startup (zero external files needed)
## and plays them via a pool of AudioStreamPlayer nodes.

var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}


func _ready() -> void:
	for i: int in range(8):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)

	_streams["slash"] = _gen_noise_sweep(0.18, 650.0, 180.0, 0.45)
	_streams["hit"] = _gen_noise_sweep(0.14, 220.0, 65.0, 0.65)
	_streams["jump"] = _gen_tone_sweep(0.14, 170.0, 320.0, 0.30)
	_streams["heal"] = _gen_tone_sweep(0.35, 380.0, 760.0, 0.32)
	_streams["pickup"] = _gen_tone_sweep(0.22, 520.0, 980.0, 0.35)
	_streams["door"] = _gen_noise_sweep(0.45, 130.0, 55.0, 0.50)
	_streams["hurt"] = _gen_noise_sweep(0.20, 180.0, 80.0, 0.55)
	_streams["step"] = _gen_noise_sweep(0.06, 160.0, 70.0, 0.22)
	_streams["dodge"] = _gen_noise_sweep(0.22, 420.0, 140.0, 0.35)
	_streams["crit"] = _gen_noise_sweep(0.20, 280.0, 48.0, 0.80)
	_streams["roar"] = _gen_noise_sweep(1.10, 140.0, 52.0, 0.72)
	_streams["ambient_wind"] = _gen_loop_ambient(2.8, false, 0.18)
	_streams["ambient_river"] = _gen_loop_ambient(2.2, true, 0.22)


func get_stream(sfx_name: String) -> AudioStream:
	return _streams.get(sfx_name, null) as AudioStream


func play(sfx_name: String, pitch_jitter: float = 0.08, volume_db: float = -4.0) -> void:
	if not _streams.has(sfx_name):
		return
	for p: AudioStreamPlayer in _players:
		if not p.playing:
			p.stream = _streams[sfx_name]
			p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
			p.volume_db = volume_db
			p.play()
			return


func _gen_tone_sweep(duration: float, freq_start: float, freq_end: float, amp: float) -> AudioStreamWAV:
	var sample_rate := 22050
	var count := int(duration * sample_rate)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i: int in range(count):
		var t := float(i) / float(count)
		var env := (1.0 - t) * minf(t * 14.0, 1.0)
		var freq := lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(sample_rate)
		var sample := sin(phase) * amp * env
		var s16 := clampi(int(sample * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, s16)
	return _make_wav(data, sample_rate)


func _gen_noise_sweep(duration: float, freq_start: float, freq_end: float, amp: float) -> AudioStreamWAV:
	var sample_rate := 22050
	var count := int(duration * sample_rate)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i: int in range(count):
		var t := float(i) / float(count)
		var env := pow(1.0 - t, 1.6)
		var freq := lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(sample_rate)
		var tone := sin(phase) * 0.55 + randf_range(-0.45, 0.45)
		var sample := tone * amp * env
		var s16 := clampi(int(sample * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, s16)
	return _make_wav(data, sample_rate)


func _gen_loop_ambient(duration: float, is_water: bool, amp: float) -> AudioStreamWAV:
	var sample_rate := 16000
	var count := int(duration * sample_rate)
	var data := PackedByteArray()
	data.resize(count * 2)
	var lp := 0.0
	var alpha := 0.16 if is_water else 0.045
	for i: int in range(count):
		var t := float(i) / float(count)
		var mod := 0.75 + 0.25 * sin(TAU * t * (2.0 if is_water else 1.0))
		var white := randf_range(-1.0, 1.0)
		lp = lp + alpha * (white - lp)
		var s16 := clampi(int(lp * amp * mod * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, s16)
	var wav := _make_wav(data, sample_rate)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _make_wav(data: PackedByteArray, sample_rate: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = data
	return wav
