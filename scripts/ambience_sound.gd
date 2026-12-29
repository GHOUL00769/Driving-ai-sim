class_name AmbienceSound
extends AudioStreamPlayer
## Wind and rain hiss: a two-second noise loop whose volume follows intensity.

const MIX_RATE := 11025
const LENGTH := MIX_RATE * 2

var intensity := 0.0:
	set(value):
		intensity = value
		if not is_inside_tree():
			return
		if value < 0.01:
			playing = false
			return
		volume_db = -4.0 + linear_to_db(value * 0.5)
		if not playing:
			playing = true


func _ready() -> void:
	bus = Profile.SFX_BUS
	var data := PackedByteArray()
	data.resize(LENGTH * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var low := 0.0
	for n in LENGTH:
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.16)
		data.encode_s16(n * 2, int(clampf(low * 1.8 + noise * 0.12, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = LENGTH
	stream = wav
	intensity = intensity
