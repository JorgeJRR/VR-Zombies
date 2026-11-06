class_name Attachment
extends Grabbable
## A gun attachment: suppressor / silencer (muzzle), laser / flashlight (side rail),
## red dot / scope (top rail).
## Hold it against the matching mount on a gun (MountMuzzle, MountTop, MountSide) to attach it.
## Grab it again to take it off. Lasers and lights switch on while the gun is held.

enum Kind { SUPPRESSOR, SILENCER, LASER, FLASHLIGHT, LASER_LIGHT, RED_DOT, SCOPE, RANGEFINDER }

@export var kind := Kind.LASER
## Which mount it fits: "muzzle", "top", "side" or "bottom" (under the barrel).
@export_enum("muzzle", "top", "side", "bottom") var slot := "side"

var mounted_gun: Gun = null
## Short pause after taking it off, so it doesn't clip straight back on.
var _remount_block := 0.0
var _mount: Node3D = null
var _beam: MeshInstance3D
var _dot: MeshInstance3D
var _light: SpotLight3D

static var _laser_material: StandardMaterial3D


func _ready() -> void:
	super._ready()
	add_to_group("attachment")
	var emitter := get_node_or_null("Emitter") as Node3D
	if emitter == null:
		return
	if kind == Kind.LASER or kind == Kind.LASER_LIGHT:
		if _laser_material == null:
			_laser_material = StandardMaterial3D.new()
			_laser_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_laser_material.albedo_color = Color(1.0, 0.05, 0.05)
		var beam_mesh := BoxMesh.new()
		beam_mesh.size = Vector3(0.0015, 0.0015, 1.0)
		_beam = MeshInstance3D.new()
		_beam.mesh = beam_mesh
		_beam.material_override = _laser_material
		_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam.visible = false
		add_child(_beam)
		var dot_mesh := SphereMesh.new()
		dot_mesh.radius = 0.006
		dot_mesh.height = 0.012
		_dot = MeshInstance3D.new()
		_dot.mesh = dot_mesh
		_dot.material_override = _laser_material
		_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dot.top_level = true
		_dot.visible = false
		add_child(_dot)
	if kind == Kind.FLASHLIGHT or kind == Kind.LASER_LIGHT:
		_light = SpotLight3D.new()
		_light.spot_range = 30.0
		_light.spot_angle = 22.0
		_light.light_energy = 6.0
		_light.light_color = Color(1.0, 0.96, 0.88)
		_light.visible = false
		emitter.add_child(_light)


## On a gun that someone is holding (and not hidden behind a PC-mode scope view).
func is_in_use() -> bool:
	return mounted_gun != null and is_instance_valid(mounted_gun) and mounted_gun.is_held() and mounted_gun.visible


## How much quieter shots get with this on the muzzle (dB).
func volume_reduction() -> float:
	match kind:
		Kind.SILENCER:
			return 20.0
		Kind.SUPPRESSOR:
			return 14.0
	return 0.0


func mount_on(gun: Gun, mount: Node3D) -> void:
	if held_by != null and is_instance_valid(held_by):
		held_by.force_release()
	held_by = null
	_leave_holster()
	mounted_gun = gun
	_mount = mount
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	add_collision_exception_with(gun)
	global_transform = mount.global_transform


func unmount() -> void:
	if mounted_gun and is_instance_valid(mounted_gun):
		mounted_gun.attachments.erase(slot)
		remove_collision_exception_with(mounted_gun)
		visible = true
	mounted_gun = null
	_mount = null


func grab(hand: VRHand) -> void:
	if mounted_gun:
		unmount()
		_remount_block = 0.8
		Sfx.play_at(self, Sfx.mag_out(), -4.0)
	super.grab(hand)


func _physics_process(delta: float) -> void:
	if mounted_gun != null:
		if is_instance_valid(mounted_gun) and is_instance_valid(_mount) and not mounted_gun.is_queued_for_deletion():
			global_transform = _mount.global_transform
			return
		unmount()
		freeze = false
	super._physics_process(delta)
	_remount_block -= delta
	if held_by != null and _remount_block <= 0.0 and not is_queued_for_deletion():
		for gun in get_tree().get_nodes_in_group("attachment_receiver"):
			if gun.call("try_mount", self):
				return


func _process(_delta: float) -> void:
	var on := is_in_use()
	if _light:
		_light.visible = on
	if _beam:
		_update_laser(on)


func _update_laser(on: bool) -> void:
	_beam.visible = on
	_dot.visible = false
	if not on:
		return
	var emitter := $Emitter as Node3D
	var from := emitter.global_position
	var direction := -emitter.global_basis.z.normalized()
	var exclude: Array[RID] = [get_rid(), mounted_gun.get_rid()]
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * 150.0, 1 | 4 | 8 | 16, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var length := 150.0
	if not hit.is_empty():
		var point: Vector3 = hit.position
		length = from.distance_to(point)
		_dot.visible = true
		_dot.global_position = point
		_dot.scale = Vector3.ONE * clampf(length * 0.08, 1.0, 6.0)
	_beam.position = emitter.position + Vector3(0, 0, -length * 0.5)
	_beam.scale = Vector3(1, 1, length)
