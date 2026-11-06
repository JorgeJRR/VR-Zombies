class_name TurretAim
extends Node3D
## Aiming for mounted guns (bank chase minigun, fortress machine gun).
## - Works out the aim ray: the centre of the screen on PC, the hand you point with in VR
##   (whichever hand last pulled its trigger, the right hand to start with).
## - Shows a thin laser from the muzzle and a glowing dot where the shots will land, so you
##   always see what you're shooting at.

var _laser: MeshInstance3D
var _dot: MeshInstance3D
var _hand: VRHand


func _ready() -> void:
	top_level = true
	var laser_material := StandardMaterial3D.new()
	laser_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	laser_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	laser_material.albedo_color = Color(1.0, 0.15, 0.1, 0.35)
	var laser_mesh := BoxMesh.new()
	laser_mesh.size = Vector3(0.008, 0.008, 1.0)
	_laser = MeshInstance3D.new()
	_laser.mesh = laser_mesh
	_laser.material_override = laser_material
	_laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_laser)
	var dot_material := StandardMaterial3D.new()
	dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_material.albedo_color = Color(1.0, 0.2, 0.12)
	# Drawn on top of everything so the dot never hides inside a car or a zombie.
	dot_material.no_depth_test = true
	dot_material.render_priority = 10
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.5
	dot_mesh.height = 1.0
	dot_mesh.radial_segments = 12
	dot_mesh.rings = 6
	_dot = MeshInstance3D.new()
	_dot.mesh = dot_mesh
	_dot.material_override = dot_material
	_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dot)


## [origin, direction] of the aim ray.
func aim_ray(player: XRPlayer) -> Array:
	if player.desktop_mode:
		var camera := player.camera
		return [camera.global_position, -camera.global_basis.z]
	# Whichever hand pulls its trigger becomes the aiming hand.
	for hand: VRHand in [player.right_hand, player.left_hand]:
		if hand.get_float("trigger") > 0.3 and hand != _hand:
			if _hand == null or _hand.get_float("trigger") < 0.3:
				_hand = hand
	if _hand == null:
		_hand = player.right_hand
	return [_hand.global_position, -_hand.global_basis.z]


## True while the fire button is held (left mouse on PC, either trigger in VR).
func fire_held(player: XRPlayer) -> bool:
	if player.desktop_mode:
		return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	return player.right_hand.get_float("trigger") >= 0.6 or player.left_hand.get_float("trigger") >= 0.6


## The hand doing the aiming (for haptics); null on PC.
func aiming_hand(player: XRPlayer) -> VRHand:
	return null if player.desktop_mode else (_hand if _hand else player.right_hand)


## Places the laser and the dot. `viewer` is the camera position (keeps the dot the same size on screen).
func show_aim(muzzle: Vector3, point: Vector3, viewer: Vector3) -> void:
	visible = true
	var length := muzzle.distance_to(point)
	if length > 0.05:
		_laser.visible = true
		var up := Vector3.UP if absf((point - muzzle).normalized().y) < 0.95 else Vector3.RIGHT
		_laser.global_transform = Transform3D(Basis.looking_at(point - muzzle, up).scaled_local(Vector3(1.0, 1.0, length)), (muzzle + point) * 0.5)
	else:
		_laser.visible = false
	_dot.global_position = point
	_dot.scale = Vector3.ONE * clampf(viewer.distance_to(point) * 0.012, 0.03, 3.0)
