class_name AmbienceSound
extends AudioStreamPlayer
## Procedural weather ambience (wind/rain hiss) built from filtered noise.
## intensity 0..1 is set by WeatherSystem.

const MIX_RATE := 22050.0

var intensity := 0.0

var _pb: AudioStreamGeneratorPlayback
var _lp := 0.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.15
	stream = gen
	volume_db = -4.0
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback


func _process(_delta: float) -> void:
	if _pb == null:
		return
	for i in _pb.get_frames_available():
		var noise := randf() * 2.0 - 1.0
		_lp = lerpf(_lp, noise, 0.08)
		var s := (_lp * 1.8 + noise * 0.12) * intensity * 0.5
		_pb.push_frame(Vector2(s, s))
