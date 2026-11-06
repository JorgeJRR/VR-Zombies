class_name ArterialJet
extends Node3D
## Blood spurting from a cut or shot artery (neck, inner thigh, inner arm, wrist).
## Put it on the body part at the wound, facing out of the body (its -Z).
## It pulses with every heartbeat. The owner sets `pressure` (0..1, it drops as blood runs out)
## and `heart_rate` (beats per minute; it climbs as blood is lost, like a real body).
## With no pressure (dead, bled out) it stops by itself and frees itself.

## 0..1 blood pressure. Scales how far each spurt goes.
var pressure := 1.0
## Beats per minute.
var heart_rate := 110.0
## Bigger arteries (neck, thigh) spray further than small ones (wrist).
var size := 1.0

var _particles: CPUParticles3D
var _phase := 0.0
var _beat := -1
var _idle := 0.0


func _ready() -> void:
	Blood.ensure()
	_particles = CPUParticles3D.new()
	_particles.amount = 48
	_particles.lifetime = 0.9
	_particles.local_coords = false
	_particles.mesh = Blood.drop_mesh
	_particles.direction = Vector3(0, 0, -1)
	_particles.spread = 7.0
	_particles.initial_velocity_min = 1.5
	_particles.initial_velocity_max = 2.5
	_particles.scale_amount_min = 0.8
	_particles.scale_amount_max = 1.6
	_particles.emitting = false
	add_child(_particles)


func _process(delta: float) -> void:
	_phase += delta * heart_rate / 60.0
	var beat := int(_phase)
	var f := _phase - beat
	var push := pressure * size
	# Each beat: a strong spurt that fades, then a gap.
	var spurting := f < 0.35 and push > 0.05
	_particles.emitting = spurting
	if spurting:
		var speed := lerpf(0.6, 3.6, clampf(push, 0.0, 1.2)) * (1.0 - f * 1.6)
		_particles.initial_velocity_min = speed * 0.85
		_particles.initial_velocity_max = speed * 1.1
	# Mark where this beat's blood lands.
	if beat != _beat and push > 0.05:
		_beat = beat
		var velocity := -global_basis.z.normalized() * lerpf(0.6, 3.6, clampf(push, 0.0, 1.2))
		var hit := Blood.landing(self, global_position, velocity)
		if not hit.is_empty():
			Blood.splat_at(self, hit.position, hit.normal, clampf(0.03 + push * 0.04, 0.03, 0.08))
	if push <= 0.05:
		_idle += delta
		if _idle > 2.0:
			queue_free()
	else:
		_idle = 0.0
