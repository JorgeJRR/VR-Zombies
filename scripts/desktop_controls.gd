class_name DesktopControls
extends Node
## PC mode: play without a VR headset using keyboard and mouse.
## The hands float in front of the camera and are driven by keys instead of controllers.

const HELP_TEXT := """PC MODE   (F1 hides this)
WASD move   Shift run   Ctrl crouch   Space jump
Mouse look   Left click shoot / use   Right click aim
E  grab / drop / press button (right hand)
Q  grab / drop (left hand)
R  mag release / open cylinder or sawed-off / open box
F  rack / pump / cock / spin / fire both barrels
T  (hold) load / attach: left hand item into right hand gun
V  left hand trigger   G  throw   H  holster / draw
B  store ammo in bandolier   1-5 take from bandolier pouch
Z  get your guns back (City mode)
Car mode: X get in / out, W S A D drive (see the kiosk sign)
Tiger tank: Tab gunner / loader, E rack / lever / safety (see the screen)
F5 reset ragdolls   Esc free the mouse"""

const RIGHT_REST := Vector3(0.2, -0.2, -0.42)
const RIGHT_AIM := Vector3(0.0, -0.035, -0.3)
const LEFT_REST := Vector3(-0.2, -0.22, -0.4)
const REACH := 3.0
const LOAD_INTERVAL := 0.25

var player: XRPlayer

var _aiming := false
var _loading := false
var _aim_blend := 0.0
var _load_cooldown := 0.0
var _left_local := Transform3D(Basis.IDENTITY, LEFT_REST)
var _help: Label
var _prompt: Label
var _status: Label
var _scope_overlay: ColorRect
var _scoped_item: Node3D = null
var _default_fov := 75.0
## The camera view distance before scoping in (0 while not scoped).
var _unscoped_far := 0.0


func _ready() -> void:
	# Place the hands before they and their items update this frame.
	process_physics_priority = -10
	_build_hud()


func _physics_process(delta: float) -> void:
	_load_cooldown -= delta
	var cam := player.camera.global_transform
	var aim_point := _aim_point(cam)
	var right := player.right_hand
	var left := player.left_hand

	_aim_blend = move_toward(_aim_blend, 1.0 if _aiming and right.held else 0.0, delta * 6.0)
	var right_pos := cam * RIGHT_REST.lerp(RIGHT_AIM, _aim_blend)
	right.global_transform = Transform3D(_look_basis(aim_point - right_pos, cam.basis.y), right_pos)

	var left_pos := cam * LEFT_REST
	var left_target := cam.affine_inverse() * Transform3D(_look_basis(aim_point - left_pos, cam.basis.y), left_pos)
	if _loading:
		var insert: Variant = _left_insert_target()
		if insert is Transform3D:
			left_target = cam.affine_inverse() * (insert as Transform3D)
	_left_local = _left_local.interpolate_with(left_target, 1.0 - exp(-12.0 * delta))
	left.global_transform = cam * _left_local

	_update_scope()
	_update_prompt()


func _unhandled_input(event: InputEvent) -> void:
	var right := player.right_hand
	var left := player.left_hand
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseButton and captured:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			if mouse.pressed:
				right.trigger_press()
			else:
				right.trigger_release()
		elif mouse.button_index == MOUSE_BUTTON_RIGHT:
			_aiming = mouse.pressed
	elif event is InputEventKey and not event.echo:
		var key := event as InputEventKey
		if not key.pressed:
			if key.physical_keycode == KEY_T:
				_loading = false
			if key.physical_keycode == KEY_V:
				left.trigger_release()
			return
		match key.physical_keycode:
			KEY_E:
				_grab_or_drop(right)
			KEY_Q:
				_grab_or_drop(left)
			KEY_R:
				right.press_ax()
			KEY_F:
				right.press_by()
			KEY_T:
				_loading = true
			KEY_V:
				left.trigger_press()
			KEY_G:
				_throw(right)
			KEY_H:
				_holster_or_draw(right)
			KEY_F1:
				_help.visible = not _help.visible
			KEY_B:
				_store_in_bandolier()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				_take_from_pouch(key.physical_keycode - KEY_1)


func _grab_or_drop(hand: VRHand) -> void:
	if hand.held:
		hand.drop(-player.camera.global_basis.z * 1.0)
		return
	var hit := _look_hit()
	if hit.is_empty():
		return
	var collider: Object = hit.collider
	if collider is Grabbable:
		hand.grab_item(collider as Grabbable)
	elif collider is Node and (collider as Node).get_parent().has_method("press"):
		(collider as Node).get_parent().call("press")


func _throw(hand: VRHand) -> void:
	if hand.held:
		hand.drop(-player.camera.global_basis.z * 8.0 + Vector3.UP * 1.5)


func _holster_or_draw(hand: VRHand) -> void:
	var holsters := player.holsters
	if hand.held:
		for slot in holsters.slots:
			if slot.item == null and hand.held.can_use_slot(slot):
				hand.held.holster_into(slot)
				return
	else:
		for slot in holsters.slots:
			if slot.item != null and not slot.item is Bandolier:
				hand.grab_item(slot.item)
				return


## Where the left hand should go so its item slides into the right hand's gun or magazine.
func _left_insert_target() -> Variant:
	var left_item := player.left_hand.held
	var right_item := player.right_hand.held
	if left_item == null or right_item == null:
		return null
	# Holding an open ammo box: load rounds straight from it, one at a time.
	if left_item is AmmoBox and right_item.has_method("load_round_direct"):
		var box := left_item as AmmoBox
		if box.is_open and box.rounds > 0 and _load_cooldown <= 0.0:
			_load_cooldown = LOAD_INTERVAL
			if right_item.call("load_round_direct", box.caliber):
				box.take_round()
		return null
	var item_target: Variant = null
	if left_item is Attachment and right_item is Gun:
		item_target = (right_item as Gun).get_attachment_target(left_item as Attachment)
	elif right_item.has_method("get_insert_target"):
		item_target = right_item.call("get_insert_target", left_item)
	if not item_target is Transform3D:
		return null
	var hand := player.left_hand
	return (item_target as Transform3D) * left_item.get_hold_offset().affine_inverse() * hand.hold_point.transform.affine_inverse()


func _aim_point(cam: Transform3D) -> Vector3:
	var hit := _raycast(cam.origin, cam.origin - cam.basis.z * 600.0, 1 | 4 | 8 | 16, false)
	var point: Vector3 = hit.position if not hit.is_empty() else cam.origin - cam.basis.z * 600.0
	if point.distance_to(cam.origin) < 1.0:
		point = cam.origin - cam.basis.z * 1.0
	return point


func _look_hit() -> Dictionary:
	var cam := player.camera.global_transform
	return _raycast(cam.origin, cam.origin - cam.basis.z * REACH, 1 | 4 | 8 | 64, true)


func _raycast(from: Vector3, to: Vector3, mask: int, areas: bool) -> Dictionary:
	var exclude: Array[RID] = [player.get_rid()]
	for hand in [player.left_hand, player.right_hand]:
		if hand.held:
			exclude.append(hand.held.get_rid())
	var query := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	query.collide_with_areas = areas
	return player.get_world_3d().direct_space_state.intersect_ray(query)


func _look_basis(direction: Vector3, up: Vector3) -> Basis:
	if direction.length_squared() < 0.0001:
		return player.camera.global_basis
	return Basis.looking_at(direction.normalized(), up)


func _update_prompt() -> void:
	var text := ""
	var hit := _look_hit()
	if not hit.is_empty():
		var collider: Object = hit.collider
		if collider is CarControl:
			text = "[E] %s" % (collider as CarControl).prompt
		elif collider is Grabbable:
			var item := collider as Grabbable
			if item is AmmoBox and item.is_held() and (item as AmmoBox).is_open:
				text = "[E] Take a round"
			elif player.right_hand.held == null:
				text = "[E] Pick up %s" % _pretty_name(item)
			elif player.left_hand.held == null:
				text = "[Q] Pick up %s" % _pretty_name(item)
		elif collider is Node and (collider as Node).get_parent().has_method("press"):
			text = "[E] Press button"
	_prompt.text = text


func _pretty_name(item: Node) -> String:
	if not item.scene_file_path.is_empty():
		return item.scene_file_path.get_file().get_basename().capitalize()
	return String(item.name).rstrip("0123456789").capitalize()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var crosshair := ColorRect.new()
	crosshair.color = Color(1, 1, 1, 0.85)
	crosshair.custom_minimum_size = Vector2(4, 4)
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -2
	crosshair.offset_top = -2
	crosshair.offset_right = 2
	crosshair.offset_bottom = 2
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(crosshair)

	_prompt = Label.new()
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.offset_left = -200
	_prompt.offset_right = 200
	_prompt.offset_top = 16
	_prompt.offset_bottom = 46
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	_prompt.add_theme_constant_override("outline_size", 6)
	layer.add_child(_prompt)

	_status = Label.new()
	_status.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_status.offset_left = -320
	_status.offset_right = -14
	_status.offset_top = 12
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.add_theme_font_size_override("font_size", 22)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 8)
	layer.add_child(_status)

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.55)
	style.set_content_margin_all(10)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	_help = Label.new()
	_help.text = HELP_TEXT
	panel.add_child(_help)
	layer.add_child(panel)
	# Hide the panel together with the label.
	_help.visibility_changed.connect(func() -> void: panel.self_modulate.a = 1.0 if _help.visible else 0.0)


## Shows survival info (health, money, level) at the top right.
func set_status(text: String) -> void:
	if _status:
		_status.text = text


## B: put the ammo in your left (or right) hand into the first pouch that takes it.
func _store_in_bandolier() -> void:
	for hand in [player.left_hand, player.right_hand]:
		var item: Grabbable = hand.held
		if item == null or not (item is Cartridge or item is Magazine):
			continue
		for pouch in player.holsters.pouches:
			if pouch.try_store(item, false):
				return


## 1-5: take from a pouch into your free hand (left first).
func _take_from_pouch(index: int) -> void:
	var pouches := player.holsters.pouches
	if index < 0 or index >= pouches.size() or not pouches[index].has_content():
		return
	var hand := player.left_hand if player.left_hand.held == null else player.right_hand
	if hand.held:
		return
	var item := pouches[index].take()
	if item:
		hand.grab_item(item)


const SCOPE_SHADER := "
shader_type canvas_item;
uniform int mark_count = 0;
uniform float marks[12];
uniform float mark_widths[12];
void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 p = (UV - 0.5) * aspect;
	float r = length(p) * 2.0;
	float outside = smoothstep(0.9, 0.93, r);
	float thin = (abs(p.x) < 0.0012 && abs(p.y) < 0.45) || (abs(p.y) < 0.0012 && abs(p.x) < 0.45) ? 1.0 : 0.0;
	float thick = (abs(p.x) < 0.004 && (p.y < -0.22 || p.y > 0.44)) || (abs(p.y) < 0.004 && abs(p.x) > 0.22) ? 1.0 : 0.0;
	for (int i = 0; i < mark_count; i++) {
		if (abs(p.y - marks[i]) < 0.0012 && abs(p.x) < mark_widths[i]) { thin = 1.0; }
	}
	float alpha = max(outside, max(thin, thick));
	vec3 color = vec3(0.0);
	if (length(p) < 0.004) { alpha = 1.0; color = vec3(1.0, 0.1, 0.1); }
	COLOR = vec4(color, alpha);
}
"


## Right click with a scoped gun: zoom in and show a full screen scope.
func _update_scope() -> void:
	var camera := player.camera
	var held := player.right_hand.held
	var scope: ScopeSight = (held as Gun).get_scope() if held is Gun else null
	var scoped := scope != null and _aiming and _aim_blend > 0.9
	if _scope_overlay == null:
		_default_fov = camera.fov
		var shader := Shader.new()
		shader.code = SCOPE_SHADER
		var material := ShaderMaterial.new()
		material.shader = shader
		_scope_overlay = ColorRect.new()
		_scope_overlay.material = material
		_scope_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		_scope_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scope_overlay.visible = false
		_status.get_parent().add_child(_scope_overlay)
		_scope_overlay.get_parent().move_child(_scope_overlay, 0)
	_scope_overlay.visible = scoped
	camera.fov = scope.zoom_fov if scoped else _default_fov
	# See much further while scoped, then go back to the normal view distance.
	if scoped and _unscoped_far <= 0.0:
		_unscoped_far = camera.far
		camera.far = maxf(camera.far, ScopeSight.VIEW_DISTANCE)
	elif not scoped and _unscoped_far > 0.0:
		camera.far = _unscoped_far
		_unscoped_far = 0.0
	_update_scope_marks(scope if scoped else null, held as Gun if scoped else null)
	# Hide the gun while looking through the scope.
	if scoped and _scoped_item != held:
		_scoped_item = held
		(held as Gun).set_hidden(true)
	elif not scoped and _scoped_item:
		if is_instance_valid(_scoped_item):
			(_scoped_item as Gun).set_hidden(false)
		_scoped_item = null


var _mark_labels: Array[Label] = []
var _range_label: Label
var _marks_scope: ScopeSight = null
var _range_timer := 0.0


## Bullet drop lines and the rangefinder reading in the full screen scope.
func _update_scope_marks(scope: ScopeSight, gun: Gun) -> void:
	if _range_label == null:
		_range_label = Label.new()
		_range_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.2))
		_range_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_range_label.add_theme_constant_override("outline_size", 6)
		_range_label.add_theme_font_size_override("font_size", 22)
		_scope_overlay.add_child(_range_label)
	var material := _scope_overlay.material as ShaderMaterial
	if scope != _marks_scope:
		_marks_scope = scope
		for label in _mark_labels:
			label.queue_free()
		_mark_labels.clear()
		var offsets := PackedFloat32Array()
		var widths := PackedFloat32Array()
		offsets.resize(ScopeSight.MAX_MARKS)
		widths.resize(ScopeSight.MAX_MARKS)
		var marks: Array = scope.drop_marks if scope else []
		for i in marks.size():
			offsets[i] = marks[i].offset
			widths[i] = marks[i].width
			if not marks[i].get("labelled", false):
				continue
			var label := Label.new()
			label.text = str(int(marks[i].distance))
			label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
			label.add_theme_color_override("font_outline_color", Color.BLACK)
			label.add_theme_constant_override("outline_size", 5)
			label.set_meta("mark", marks[i])
			label.set_meta("right", marks[i].get("right", true))
			_scope_overlay.add_child(label)
			_mark_labels.append(label)
		material.set_shader_parameter("mark_count", marks.size())
		material.set_shader_parameter("marks", offsets)
		material.set_shader_parameter("mark_widths", widths)
	if scope == null:
		return
	# Place the numbers next to their lines (the overlay is measured in screen heights).
	var size := _scope_overlay.size
	var center := size * 0.5
	for label in _mark_labels:
		var mark: Dictionary = label.get_meta("mark")
		var x := (float(mark.width) + 0.012) * size.y
		var y := float(mark.offset) * size.y
		label.position = center + Vector2(x if label.get_meta("right") else -x - label.size.x, y - label.size.y * 0.5)
	# Rangefinder on the side rail.
	var finder: Variant = gun.attachments.get("side") if gun else null
	_range_label.visible = finder is Rangefinder
	if finder is Rangefinder:
		_range_timer -= get_physics_process_delta_time()
		if _range_timer <= 0.0:
			_range_timer = 0.1
			var distance := (finder as Rangefinder).measure(scope.global_transform)
			_range_label.text = "%d m" % int(round(distance)) if distance >= 0.0 else "--- m"
		_range_label.position = center + Vector2(size.y * 0.3, -size.y * 0.3)
