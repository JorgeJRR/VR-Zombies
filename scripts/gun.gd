class_name Gun
extends Grabbable
## Shared code for all guns: shooting (single bullet or shotgun pellets), automatic fire,
## recoil, muzzle flash, hit effects and two-handed aiming.
## magazine_gun.gd, revolver.gd, pump_shotgun.gd and break_action.gd add the loading mechanics.
## Needs these children: Muzzle (Marker3D, shoots along its -Z), Muzzle/Flash, Model.
## Optional: GripPoint, ForeGrip (where the second hand holds for two-handed aiming), Model/Trigger.

const DEFAULT_CASING := preload("res://scenes/items/cartridge.tscn")
const MAX_HOLES := 100

@export_group("Gun")
## Shortest time between shots.
@export var fire_interval := 0.1
## Keep firing while the trigger is held.
@export var automatic := false
## Damage per bullet (per pellet for shotguns) against enemies. Headshots always kill.
@export var damage := 25.0
## How hard each shot pushes what it hits (split between pellets).
@export var bullet_force := 8.0
## Bullets per shot (more than 1 for shotguns).
@export var pellets := 1
## Random spread of the pellets in degrees.
@export var spread_deg := 0.0
## Bullets disappear after flying this far (m).
@export var max_range := 100.0
## Bullet speed in m/s. 0 = pick a typical value for this kind of gun.
@export var muzzle_velocity := 0.0
## Air resistance. Higher = bullets slow down faster. Negative = pick a typical value.
@export var drag := -1.0
## Distance (m) where the bullet lands exactly on the aim point. 0 = typical value.
@export var zero_distance := 0.0
@export_flags_3d_physics var hit_mask := 1 | 4 | 8 | 16
## What comes out of the ejection port (casing or shell).
@export var casing_scene: PackedScene

@export_group("Feel")
@export var recoil_angle_deg := 6.0
@export var recoil_distance := 0.015
@export var recoil_recovery := 10.0
## Sound profile for the gunshot.
@export_enum("pistol", "revolver", "rifle", "shotgun", "sawed_off", "smg", "sniper", "musket") var sound := "pistol"
@export_range(0.0, 1.0) var haptic_strength := 0.6
## Attachments put on this gun when it spawns (e.g. the sniper rifle starts with a scope).
@export var start_attachments: Array[PackedScene] = []

@export_group("Two-handed steadying")
## Smooth out hand shake while you hold the gun with both hands.
@export var two_hand_steadying := true
## How fast the gun follows small hand movements with a scope on (lower = steadier but heavier).
@export var steady_scoped := 5.0
## Same without a scope.
@export var steady_unscoped := 12.0

const MOUNTS := {"muzzle": "MountMuzzle", "top": "MountTop", "side": "MountSide", "bottom": "MountBottom"}

## Attachments on this gun, by slot ("muzzle", "top", "side").
var attachments := {}

static var _tracer_material: StandardMaterial3D
static var _hole_material: StandardMaterial3D
static var _hole_mesh: SphereMesh
static var _spark_mesh: SphereMesh
static var _holes: Array = []

@onready var muzzle: Node3D = $Muzzle
@onready var flash: Node3D = $Muzzle/Flash
@onready var model: Node3D = $Model
@onready var trigger_node: Node3D = get_node_or_null("Model/Trigger")
@onready var fore_grip: Node3D = get_node_or_null("ForeGrip")

## The second hand, when it holds the fore grip / pump for two-handed aiming.
var support_hand: VRHand = null

var _cooldown := 0.0
var _trigger_held := false
var _trigger_hand: VRHand = null
var _kick := 0.0
var _flash_left := 0.0
var _model_rest: Transform3D
var _trigger_rest := Vector3.ZERO
var _shot_player: AudioStreamPlayer3D
var _steady_rotation := Quaternion.IDENTITY
var _steady_valid := false


func _ready() -> void:
	super._ready()
	_make_shared_resources()
	_model_rest = model.transform
	if trigger_node:
		_trigger_rest = trigger_node.position
	flash.visible = false
	_shot_player = AudioStreamPlayer3D.new()
	_shot_player.stream = Sfx.gunshot(sound)
	_shot_player.bus = "SFX"
	_shot_player.add_to_group("sfx_player")
	_shot_player.max_polyphony = 6
	_shot_player.unit_size = 18.0
	_shot_player.max_db = 4.0
	add_child(_shot_player)
	add_to_group("attachment_receiver")
	if not start_attachments.is_empty():
		_mount_start_attachments.call_deferred()


func _process(delta: float) -> void:
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-recoil_recovery * delta))
	var recoil := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(recoil_angle_deg) * _kick), Vector3(0, 0, recoil_distance * _kick))
	model.transform = _model_rest * recoil
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			flash.visible = false
	_update_visuals(delta)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_cooldown = maxf(_cooldown - delta, 0.0)
	if automatic and _trigger_held and _cooldown <= 0.0 and held_by != null:
		_cooldown = fire_interval
		_pull_trigger(_trigger_hand)
	if not is_held():
		_trigger_held = false


func on_trigger_pressed(hand: VRHand) -> void:
	_trigger_held = true
	_trigger_hand = hand
	if trigger_node:
		trigger_node.position = _trigger_rest + Vector3(0, 0, 0.004)
	if _cooldown > 0.0:
		return
	_cooldown = fire_interval
	_pull_trigger(hand)


func on_trigger_released(_hand: VRHand) -> void:
	_trigger_held = false
	if trigger_node:
		trigger_node.position = _trigger_rest


## What happens when the trigger is pulled. Overridden by each gun type.
func _pull_trigger(_hand: VRHand) -> void:
	pass


## Per-frame animation for moving parts. Overridden by each gun type.
func _update_visuals(_delta: float) -> void:
	pass


func hand_velocity() -> Vector3:
	return held_by.linear_velocity if held_by else Vector3.ZERO


## Two-handed aiming: the gun points from the main hand towards the support hand.
func _held_transform() -> Transform3D:
	var held := super._held_transform()
	if support_hand == null or not is_instance_valid(support_hand) or fore_grip == null:
		_steady_valid = false
		return held
	var grip := get_node_or_null("GripPoint") as Node3D
	if grip == null:
		return held
	var grip_world := held * grip.position
	var current := (held.basis * (fore_grip.position - grip.position)).normalized()
	var wanted := support_hand.get_hold_transform().origin - grip_world
	if wanted.length() < 0.08:
		return held
	wanted = wanted.normalized()
	if current.dot(wanted) < -0.5:
		return held
	var turned := Basis(Quaternion(current, wanted)) * held.basis
	return _steady(turned.orthonormalized(), grip_world, grip.position)


## Two-handed steadying: small shakes of the hands are filtered out so the sights (and scope view)
## stay calm, while big, deliberate moves still follow quickly. Only the turning is smoothed;
## the grip stays exactly in your hand.
func _steady(raw: Basis, grip_world: Vector3, grip_local: Vector3) -> Transform3D:
	var raw_rotation := raw.get_rotation_quaternion()
	if not two_hand_steadying or not _steady_valid:
		_steady_rotation = raw_rotation
		_steady_valid = true
	else:
		var delta := get_physics_process_delta_time()
		var error := rad_to_deg(_steady_rotation.angle_to(raw_rotation))
		# Scoped guns get extra steadying, because the zoom makes every shake bigger.
		var calm := steady_scoped if get_scope() != null else steady_unscoped
		# Tiny differences (hand shake) follow slowly, big ones (turning to a new target) quickly.
		var rate := lerpf(calm, 40.0, clampf((error - 0.15) / 4.0, 0.0, 1.0))
		_steady_rotation = _steady_rotation.slerp(raw_rotation, 1.0 - exp(-rate * delta)).normalized()
	var smooth := Basis(_steady_rotation)
	return Transform3D(smooth, grip_world - smooth * grip_local)


## Fires one shot from the muzzle. `power` 2 = both barrels at once.
func fire_round(hand: VRHand, power := 1.0) -> void:
	var quieter := suppression()
	# Anyone listening (SWAT mode suspects) hears the shot; suppressed shots carry less far.
	get_tree().call_group("noise_listener", "on_gunshot", self, muzzle.global_position, quieter)
	_shot_player.stream = Sfx.gunshot(sound)
	_shot_player.pitch_scale = randf_range(0.95, 1.05) * (1.3 if quieter > 0.0 else 1.0)
	_shot_player.volume_db = linear_to_db(power) * 0.5 - quieter
	_shot_player.play()
	_kick = minf(power, 1.6)
	if quieter <= 0.0:
		flash.visible = true
		_flash_left = 0.05
	if hand:
		hand.pulse(minf(haptic_strength * power, 1.0), 0.08 * power)
	if support_hand:
		support_hand.pulse(haptic_strength * 0.6, 0.06)

	var count := maxi(1, int(round(pellets * power)))
	var force := bullet_force * power / count
	var from := muzzle.global_position
	var exclude: Array[RID] = [get_rid()]
	for attachment: Variant in attachments.values():
		if is_instance_valid(attachment):
			exclude.append((attachment as CollisionObject3D).get_rid())
	var speed := get_muzzle_velocity()
	var air := get_drag()
	# Tilt up a little so the bullet drops onto the aim point at the zero distance.
	var zero := Ballistics.zero_angle(speed, air, get_zero_distance())
	for i in count:
		var direction := -muzzle.global_basis.z.normalized()
		if spread_deg > 0.0:
			var spread := deg_to_rad(spread_deg) * sqrt(randf())
			var around := randf() * TAU
			direction = direction.rotated(muzzle.global_basis.x.normalized(), spread * sin(around))
			direction = direction.rotated(muzzle.global_basis.y.normalized(), spread * cos(around))
		direction = direction.rotated(muzzle.global_basis.x.normalized(), zero)
		Ballistics.fire(self, from, direction, {
			"speed": speed * randf_range(0.98, 1.02), "drag": air, "damage": damage, "force": force,
			"mask": hit_mask, "exclude": exclude, "source": self, "tracer": i < 3, "sound": i == 0,
			"max_time": max_range * 1.3 / speed})


## Spawns a round or empty casing that flies out of the gun.
func spawn_cartridge(where: Transform3D, spent: bool, velocity: Vector3) -> Cartridge:
	var scene := casing_scene if casing_scene else DEFAULT_CASING
	var cartridge := scene.instantiate() as Cartridge
	cartridge.spent = spent
	Grabbable.add_to_world(cartridge, where, velocity, self)
	cartridge.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	# Don't let it bump into the gun it just came out of.
	cartridge.add_collision_exception_with(self)
	var gun_ref: WeakRef = weakref(self)
	var cartridge_ref: WeakRef = weakref(cartridge)
	get_tree().create_timer(0.6).timeout.connect(func() -> void:
		var c: Object = cartridge_ref.get_ref()
		var g: Object = gun_ref.get_ref()
		if c and g:
			(c as PhysicsBody3D).remove_collision_exception_with(g as PhysicsBody3D))
	return cartridge



static func _make_shared_resources() -> void:
	if _tracer_material:
		return
	_tracer_material = StandardMaterial3D.new()
	_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_material.albedo_color = Color(1.0, 0.85, 0.45)

	_hole_material = StandardMaterial3D.new()
	_hole_material.albedo_color = Color(0.04, 0.04, 0.04)
	_hole_material.roughness = 1.0

	_hole_mesh = SphereMesh.new()
	_hole_mesh.radius = 0.007
	_hole_mesh.height = 0.014
	_hole_mesh.radial_segments = 8
	_hole_mesh.rings = 4

	_spark_mesh = SphereMesh.new()
	_spark_mesh.radius = 0.02
	_spark_mesh.height = 0.04
	_spark_mesh.radial_segments = 8
	_spark_mesh.rings = 4


# --- Attachments ---

## Called by an attachment held near this gun. Clips it on if it's close to a free, matching mount.
func try_mount(attachment: Attachment) -> bool:
	var mount := get_node_or_null(String(MOUNTS.get(attachment.slot, ""))) as Node3D
	if mount == null or attachments.has(attachment.slot):
		return false
	if attachment.global_position.distance_to(mount.global_position) > 0.07:
		return false
	var hand := attachment.held_by
	_attach(attachment, mount)
	if hand:
		hand.pulse(0.4, 0.05)
	if held_by:
		held_by.pulse(0.2, 0.03)
	return true


## Where an attachment should go to clip on (used by PC mode).
func get_attachment_target(attachment: Attachment) -> Variant:
	var mount := get_node_or_null(String(MOUNTS.get(attachment.slot, ""))) as Node3D
	if mount == null or attachments.has(attachment.slot):
		return null
	return mount.global_transform


func _attach(attachment: Attachment, mount: Node3D) -> void:
	attachments[attachment.slot] = attachment
	attachment.mount_on(self, mount)
	Sfx.play_at(self, Sfx.mag_in(), -2.0)


func _mount_start_attachments() -> void:
	for scene in start_attachments:
		var attachment := scene.instantiate() as Attachment
		Grabbable.add_to_world(attachment, global_transform, Vector3.ZERO, self)
		var mount := get_node_or_null(String(MOUNTS.get(attachment.slot, ""))) as Node3D
		if mount and not attachments.has(attachment.slot):
			attachments[attachment.slot] = attachment
			attachment.mount_on(self, mount)
		else:
			attachment.queue_free()


## How much quieter shots are because of a suppressor or silencer (dB).
func suppression() -> float:
	var muzzle_device: Variant = attachments.get("muzzle")
	if muzzle_device != null and is_instance_valid(muzzle_device):
		return (muzzle_device as Attachment).volume_reduction()
	return 0.0


## The scope on this gun, if it has one (built in or attached).
func get_scope() -> ScopeSight:
	var top: Variant = attachments.get("top")
	if top != null and is_instance_valid(top):
		var on_top := (top as Node).get_node_or_null("Scope") as ScopeSight
		if on_top:
			return on_top
	return get_node_or_null("Scope") as ScopeSight


## Hides the gun and its attachments (PC mode, while looking through a scope).
func set_hidden(hidden: bool) -> void:
	visible = not hidden
	for attachment: Variant in attachments.values():
		if is_instance_valid(attachment):
			(attachment as Node3D).visible = not hidden


# --- Ballistics ---

func get_muzzle_velocity() -> float:
	if muzzle_velocity > 0.0:
		return muzzle_velocity
	match sound:
		"rifle":
			return 900.0
		"sniper":
			return 850.0
		"revolver":
			return 420.0
		"smg":
			return 380.0
		"shotgun", "sawed_off":
			return 400.0
	return 360.0


func get_drag() -> float:
	if drag >= 0.0:
		return drag
	if pellets > 1:
		return 0.006
	if sound == "rifle" or sound == "sniper":
		return 0.0011
	return 0.0025


func get_zero_distance() -> float:
	if zero_distance > 0.0:
		return zero_distance
	match sound:
		"rifle", "sniper":
			return 100.0
		"shotgun", "sawed_off":
			return 20.0
	return 25.0
