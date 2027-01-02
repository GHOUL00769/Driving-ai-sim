class_name Transmission
extends RefCounted
## Gearbox and engine speed for one vehicle. Road speed and the selected gear
## give the RPM; the RPM and the gear ratio give the pull. Each vehicle has its
## own configuration below.
##
## redline_kmh is the speed at which the TOP gear would hit the redline. Every
## other gear's limit follows from its ratio, so the speed ranges can never
## overlap the wrong way round.

const SEDAN := {
	"top_kmh": 120.0, "redline_kmh": 126.0,
	"ratios": [3.5, 2.1, 1.45, 1.1, 0.9],
	"idle_rpm": 850.0, "launch_rpm": 2500.0, "redline_rpm": 6500.0,
	"accel_first": 5.2,     # m/s2 in first gear at peak torque
	"engine_brake": 1.5,    # m/s2 in first gear at the redline
	"shift_time": 0.25,     # seconds without drive during a change
}
const MOTORCYCLE := {
	"top_kmh": 120.0, "redline_kmh": 126.0,
	"ratios": [2.9, 2.1, 1.65, 1.38, 1.2, 1.07],
	"idle_rpm": 1300.0, "launch_rpm": 4500.0, "redline_rpm": 11000.0,
	"accel_first": 9.0,
	"engine_brake": 2.0,
	"shift_time": 0.12,
}

var config: Dictionary
var manual := false
var gear := 1
var rpm := 0.0
var reversing := false
var no_fuel := false          # the engine stops: no drive, no revs
var damage := 0.0            # 0..1, set by the vehicle; costs power and top speed
var notice := ""             # why a shift was refused, shown briefly
var _cooldown := 0.0         # keeps the automatic box from hunting
var _shifting := 0.0
var _notice_left := 0.0


func _init(setup: Dictionary) -> void:
	config = setup
	rpm = config.idle_rpm


func gear_count() -> int:
	return config.ratios.size()


## Top speed of the vehicle in m/s.
func top_speed() -> float:
	return config.top_kmh / 3.6 * VehicleDamage.top_speed(damage)


## Speed (m/s) at which gear `g` reaches the redline.
func redline_speed(g: int) -> float:
	var ratios: Array = config.ratios
	return config.redline_kmh / 3.6 * ratios[-1] / ratios[g - 1]


func reset() -> void:
	gear = 1
	rpm = config.idle_rpm
	reversing = false
	notice = ""
	_cooldown = 0.0
	_shifting = 0.0


## Neutral is gear 0: the manual box reaches it below first, at a standstill.
func shift_up() -> bool:
	if reversing or gear >= gear_count():
		return false
	_change(gear + 1)
	return true


## Refused if the lower gear would over-rev the engine at this speed.
func shift_down(speed: float) -> bool:
	if reversing or gear <= 0:
		return false
	if gear == 1:
		if not manual or speed > 1.0:
			return false
		_change(0)
		return true
	if speed > redline_speed(gear - 1) * 1.02:
		notice = "TOO FAST"
		_notice_left = 1.2
		return false
	_change(gear - 1)
	return true


## Call every physics frame. `speed` is along the road in m/s, `resistance`
## the deceleration (m/s2) the engine is currently working against.
func update(delta: float, speed: float, throttle: float, resistance: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_shifting = maxf(_shifting - delta, 0.0)
	_notice_left = maxf(_notice_left - delta, 0.0)
	if _notice_left == 0.0:
		notice = ""
	if not manual:
		_auto_shift(speed, throttle, resistance)
	var g := 1 if reversing else maxi(gear, 1)
	var target := _engine_fraction(speed, g, throttle) * float(config.redline_rpm)
	target = 0.0 if no_fuel else minf(target, config.redline_rpm * 1.02)
	rpm = lerpf(rpm, target, clampf(delta * 10.0, 0.0, 1.0))


## Forward acceleration (m/s2) the engine gives in the selected gear.
func drive(speed: float, throttle: float, resistance: float) -> float:
	if throttle <= 0.0 or _shifting > 0.0 or no_fuel or gear == 0:
		return 0.0
	var pull := _pull(speed, gear, throttle)
	# Speed governor: near the top speed only the resistance is made up.
	var hold := maxf(resistance, 0.0)
	if pull > hold:
		pull = hold + (pull - hold) * clampf(top_speed() - speed, 0.0, 1.0)
	return pull


## Deceleration (m/s2) from the closed throttle.
func engine_braking(speed: float) -> float:
	if gear == 0:
		return 0.0
	var ratios: Array = config.ratios
	return config.engine_brake * ratios[gear - 1] / ratios[0] * clampf(speed / redline_speed(gear), 0.0, 1.0)


## 0..1 from idle to redline, for the sound and the rev bar.
func rev_fraction() -> float:
	return clampf((rpm - config.idle_rpm) / (config.redline_rpm - config.idle_rpm), 0.0, 1.0)


func gear_label() -> String:
	if reversing:
		return "R"
	if gear == 0:
		return "N"
	return "D" if gear_count() == 1 else str(gear)


func _change(to: int) -> void:
	gear = to
	_shifting = config.shift_time
	_cooldown = config.shift_time + 0.25


## RPM as a share of the redline. Near standstill the clutch slips, so the
## engine can rev above what the road speed alone would give.
func _engine_fraction(speed: float, g: int, throttle: float) -> float:
	var clutch := lerpf(config.idle_rpm, config.launch_rpm, throttle) / float(config.redline_rpm)
	return maxf(speed / redline_speed(g), clutch)


func _torque(x: float) -> float:
	if x < 0.55:
		return lerpf(0.8, 1.0, clampf((x - 0.15) / 0.4, 0.0, 1.0))
	if x <= 0.75:
		return 1.0
	if x <= 1.0:
		return lerpf(1.0, 0.85, (x - 0.75) / 0.25)
	return 0.85 * clampf((1.03 - x) / 0.03, 0.0, 1.0)      # rev limiter


func _pull(speed: float, g: int, throttle: float) -> float:
	var ratios: Array = config.ratios
	var pull: float = config.accel_first * ratios[g - 1] / ratios[0] * throttle
	pull *= _torque(_engine_fraction(speed, g, throttle)) * VehicleDamage.power(damage)
	if g > 1:     # a high gear at walking pace labours
		pull *= clampf(speed / redline_speed(g) / 0.22, 0.2, 1.0)
	return pull


func _auto_shift(speed: float, throttle: float, resistance: float) -> void:
	gear = maxi(gear, 1)      # the automatic box has no neutral to sit in
	if reversing or speed < 1.0:
		gear = 1
		return
	if _cooldown > 0.0:
		return
	var x := speed / redline_speed(gear)
	if gear < gear_count() and x >= lerpf(0.55, 0.92, throttle):
		# Only change up if the next gear can still pull.
		if throttle < 0.05 or x >= 0.98 or _pull(speed, gear + 1, throttle) - resistance > 0.15:
			_change(gear + 1)
			return
	if gear == 1:
		return
	var lower := speed / redline_speed(gear - 1)
	if lower >= 0.9:
		return
	var here := _pull(speed, gear, throttle)
	if x < lerpf(0.28, 0.45, throttle) \
			or (throttle > 0.9 and lower < 0.7) \
			or (throttle > 0.5 and here - resistance < 0.15 and _pull(speed, gear - 1, throttle) > here + 0.1):
		_change(gear - 1)
