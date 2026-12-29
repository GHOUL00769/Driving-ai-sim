class_name EngineSound
extends AudioStreamPlayer
## Engine tone made once as a one-second loop, then re-pitched by rpm, so it
## costs almost no CPU while driving.

const MIX_RATE := 22050

var base_hz := 40.0      # idle fundamental (whole number keeps the loop seamless)
var enabled := true:
	set(value):
		enabled = value
		if is_inside_tree() and playing != value:
			playing = value
var rpm := 0.0:          # 0..1
	set(value):
		rpm = value
		pitch_scale = 1.0 + rpm * 2.2
		volume_db = -8.0 + linear_to_db((0.25 + 0.75 * rpm) * 0.35)


func _ready() -> void:
	bus = Profile.SFX_BUS
	var data := PackedByteArray()
	data.resize(MIX_RATE * 2)
	var low := 0.0
	# Two passes so the filter state at the loop start matches its end.
	for n in MIX_RATE * 2:
		var phase := fposmod(float(n) * base_hz / MIX_RATE, 1.0)
		var raw := (phase * 2.0 - 1.0) * 0.6 + (0.4 if phase < 0.5 else -0.4)
		low = lerpf(low, raw, 0.25)
		if n >= MIX_RATE:
			data.encode_s16((n - MIX_RATE) * 2, int(low * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = MIX_RATE
	stream = wav
	rpm = rpm
	playing = enabled
