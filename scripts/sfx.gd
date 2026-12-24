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


func _make_wav(data: PackedByteArray, sample_rate: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = data
	return wav
