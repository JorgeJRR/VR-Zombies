class_name FlintlockGun
extends Gun
## Single-shot flintlock muzzleloader.
##   1. Push a musket ball into the muzzle.
##   2. Ram it down: press B / Y, or grab the muzzle with your other hand and push the ramrod
##      down the barrel (move your hand towards the gun's lock).
##   3. Cock the hammer with B / Y. That also primes the pan and closes the frizzen.
##   4. Pull the trigger: the flint strikes, the pan flashes and, a moment later, the gun fires.
## Firing without a rammed ball just flashes in the pan.

enum Load { EMPTY, AT_MUZZLE, RAMMED }

@export var caliber := "musket"
## Time between the pan flash and the shot (seconds, random in this range).
@export var lock_time := Vector2(0.09, 0.2)
## How far the ramrod pushes the ball down the barrel (meters).
@export var ram_depth := 0.3

const HAMMER_DOWN_DEG := -25.0
const HAMMER_COCKED_DEG := 35.0
const FRIZZEN_OPEN_DEG := -70.0
const AUTO_RAM_TIME := 0.8
const ROD_HALF := 0.33

@onready var loading_port: Node3D = $LoadingPort
@onready var hammer: Node3D = $Model/Hammer
@onready var frizzen: Node3D = get_node_or_null("Model/Frizzen")
@onready var ramrod: Node3D = get_node_or_null("Model/Ramrod")
@onready var pan_powder: Node3D = get_node_or_null("Model/Powder")
@onready var pan_flash_point: Node3D = get_node_or_null("PanFlash")
@onready var ammo_label: Label3D = get_node_or_null("AmmoLabel")

var load_state := Load.EMPTY
var cocked := false
var primed := false

var _ignite_left := -1.0
var _ignite_hand: VRHand = null
var _hammer_angle := HAMMER_DOWN_DEG
var _frizzen_angle := FRIZZEN_OPEN_DEG
var _ram_hand: VRHand = null
var _ram_start_z := 0.0
var _ram_progress := 0.0
var _auto_ram := -1.0
var _rod_rest := Transform3D.IDENTITY
var _message := ""
var _message_left := 0.0

static var _smoke_mesh: QuadMesh
static var _smoke_ramp: Gradient
static var _smoke_curve: Curve


func _ready() -> void:
	super._ready()
	add_to_group("cartridge_receiver")
	if ramrod:
		_rod_rest = ramrod.transform
	_refresh()


# --- Controls ---

## B / Y does the next step: ram a ball that's sitting in the muzzle, otherwise cock the hammer.
func on_button_by(hand: VRHand) -> void:
	if _ignite_left >= 0.0 or _auto_ram >= 0.0 or _ram_hand != null:
		return
	if load_state == Load.AT_MUZZLE:
		_auto_ram = 0.0
		Sfx.play_at(self, Sfx.ramrod())
		if hand:
			hand.pulse(0.2, 0.05)
		return
	if not cocked:
		cocked = true
		primed = true
		Sfx.play_at(self, Sfx.hammer_cock())
		if hand:
			hand.pulse(0.3, 0.03)
		_refresh()


func _pull_trigger(hand: VRHand) -> void:
	_trigger_held = false
	if not cocked or _ignite_left >= 0.0 or _auto_ram >= 0.0 or _ram_hand != null:
		Sfx.play_at(self, Sfx.dry_click(), -12.0)
		return
	# The hammer falls, the flint strikes the frizzen and flips it open.
	cocked = false
	Sfx.play_at(self, Sfx.dry_click(), -2.0)
	if hand:
		hand.pulse(0.3, 0.02)
	if not primed:
		_refresh()
		return
	primed = false
	Sfx.play_at(self, Sfx.pan_flash(), 2.0, 0.08)
	_pan_flash()
	if load_state == Load.RAMMED:
		_ignite_left = randf_range(lock_time.x, lock_time.y)
		_ignite_hand = hand
	else:
		_say("NOT RAMMED" if load_state == Load.AT_MUZZLE else "FLASH IN THE PAN")
	_refresh()


func try_accept_cartridge(cartridge: Cartridge) -> bool:
	if load_state != Load.EMPTY or cartridge.spent or cartridge.caliber != caliber:
		return false
	var port := loading_port.global_position
	if cartridge.get_tip_position().distance_to(port) > 0.05 \
			and cartridge.global_position.distance_to(port) > 0.05:
		return false
	load_state = Load.AT_MUZZLE
	var hand := cartridge.held_by
	cartridge.consume()
	Sfx.play_at(self, Sfx.insert_round(), 0.0, 0.08)
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh()
	return true


func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or (item as Cartridge).spent \
			or (item as Cartridge).caliber != caliber or load_state != Load.EMPTY:
		return null
	var cartridge := item as Cartridge
	return Transform3D(global_basis, loading_port.global_position - global_basis * Vector3(0, 0, -cartridge.tip_offset))


# --- Second hand: ramrod at the muzzle, or the fore stock for two-handed aim ---

func try_secondary_grab(hand: VRHand) -> bool:
	var hand_pos := hand.get_hold_transform().origin
	if load_state == Load.AT_MUZZLE and _ram_hand == null and _auto_ram < 0.0 \
			and hand_pos.distance_to(loading_port.global_position) < 0.14:
		_ram_hand = hand
		_ram_start_z = to_local(hand_pos).z
		_ram_progress = 0.0
		Sfx.play_at(self, Sfx.insert_round(), -6.0)
		return true
	if fore_grip and support_hand == null and hand_pos.distance_to(fore_grip.global_position) < 0.16:
		support_hand = hand
		return true
	return false


func update_secondary_grab(hand: VRHand) -> void:
	if hand != _ram_hand:
		return
	var local_z := to_local(hand.get_hold_transform().origin).z
	var progress := clampf((local_z - _ram_start_z) / ram_depth, 0.0, 1.0)
	if progress > _ram_progress + 0.15:
		hand.pulse(0.12, 0.02)
	_ram_progress = progress
	if _ram_progress >= 0.95 and load_state == Load.AT_MUZZLE:
		load_state = Load.RAMMED
		Sfx.play_at(self, Sfx.ramrod(), -2.0)
		hand.pulse(0.5, 0.06)
		if held_by:
			held_by.pulse(0.3, 0.05)
		_refresh()


func end_secondary_grab(hand: VRHand) -> void:
	if hand == support_hand:
		support_hand = null
	if hand == _ram_hand:
		_ram_hand = null
		_ram_progress = 0.0


# --- Animation and firing ---

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _ignite_left >= 0.0:
		_ignite_left -= delta
		if _ignite_left < 0.0:
			_fire_shot()
	if _auto_ram >= 0.0:
		_auto_ram += delta
		if _auto_ram >= AUTO_RAM_TIME:
			_auto_ram = -1.0
			if load_state == Load.AT_MUZZLE:
				load_state = Load.RAMMED
			if held_by:
				held_by.pulse(0.35, 0.05)
			_refresh()
	if _message_left > 0.0:
		_message_left -= delta
		if _message_left <= 0.0:
			_refresh()


func _fire_shot() -> void:
	load_state = Load.EMPTY
	fire_round(_ignite_hand if is_instance_valid(_ignite_hand) else held_by)
	_smoke(muzzle.global_position, -muzzle.global_basis.z, 16, 0.28, 2.6)
	_refresh()


func _update_visuals(delta: float) -> void:
	var hammer_target := HAMMER_COCKED_DEG if cocked else HAMMER_DOWN_DEG
	# Falls fast, cocks a bit slower.
	var hammer_rate := 2400.0 if hammer_target < _hammer_angle else 600.0
	_hammer_angle = move_toward(_hammer_angle, hammer_target, hammer_rate * delta)
	hammer.rotation.x = deg_to_rad(_hammer_angle)
	if frizzen:
		var frizzen_target := 0.0 if primed else FRIZZEN_OPEN_DEG
		_frizzen_angle = move_toward(_frizzen_angle, frizzen_target, 900.0 * delta)
		frizzen.rotation.x = deg_to_rad(_frizzen_angle)
	if pan_powder:
		pan_powder.visible = primed
	_update_ramrod()


func _update_ramrod() -> void:
	if ramrod == null:
		return
	var push := -1.0
	if _ram_hand != null:
		push = _ram_progress
	elif _auto_ram >= 0.0:
		# Two strokes down the barrel.
		var stroke := _auto_ram / AUTO_RAM_TIME
		push = 0.5 - 0.5 * cos(stroke * TAU * 2.0)
	if push < 0.0:
		ramrod.transform = _rod_rest
		return
	# Turned around, tip first, sliding into the muzzle.
	var tip_z := loading_port.position.z + ram_depth * push
	ramrod.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, loading_port.position.y, tip_z - ROD_HALF))


func _pan_flash() -> void:
	var where := pan_flash_point.global_position if pan_flash_point else global_position
	_smoke(where, global_basis.y * 0.6 + global_basis.x * 0.4, 6, 0.1, 0.6)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.3)
	light.light_energy = 3.0
	light.omni_range = 2.0
	add_child(light)
	light.global_position = where
	get_tree().create_timer(0.07).timeout.connect(light.queue_free)


## A puff of white powder smoke that drifts and fades.
func _smoke(where: Vector3, direction: Vector3, amount: int, size: float, speed: float) -> void:
	_make_smoke_resources()
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.amount = amount
	puff.lifetime = 3.0
	puff.explosiveness = 0.85
	puff.local_coords = false
	var mesh := _smoke_mesh.duplicate() as QuadMesh
	mesh.size = Vector2(size, size)
	puff.mesh = mesh
	puff.direction = direction.normalized()
	puff.spread = 14.0
	puff.initial_velocity_min = speed * 0.4
	puff.initial_velocity_max = speed
	puff.damping_min = 2.5
	puff.damping_max = 4.0
	puff.gravity = Vector3(0, 0.12, 0)
	puff.scale_amount_min = 0.6
	puff.scale_amount_max = 1.1
	puff.scale_amount_curve = _smoke_curve
	puff.color_ramp = _smoke_ramp
	var tree := get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	parent.add_child(puff)
	puff.global_position = where
	puff.emitting = true
	tree.create_timer(puff.lifetime + 0.5).timeout.connect(puff.queue_free)


static func _make_smoke_resources() -> void:
	if _smoke_mesh:
		return
	var texture := GradientTexture2D.new()
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 1))
	soft.set_color(1, Color(1, 1, 1, 0))
	texture.gradient = soft
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.disable_receive_shadows = true
	_smoke_mesh = QuadMesh.new()
	_smoke_mesh.material = material
	_smoke_ramp = Gradient.new()
	_smoke_ramp.set_color(0, Color(0.92, 0.92, 0.9, 0.75))
	_smoke_ramp.set_color(1, Color(0.85, 0.85, 0.85, 0.0))
	_smoke_curve = Curve.new()
	_smoke_curve.max_value = 3.0
	_smoke_curve.add_point(Vector2(0.0, 0.4))
	_smoke_curve.add_point(Vector2(1.0, 2.6))


func _say(text: String) -> void:
	_message = text
	_message_left = 1.5


func _refresh() -> void:
	if ammo_label == null:
		return
	var text := "EMPTY"
	var good := false
	match load_state:
		Load.AT_MUZZLE:
			text = "RAM IT  (B/Y)"
		Load.RAMMED:
			text = "COCKED" if cocked else "LOADED - COCK (B/Y)"
			good = true
	if load_state == Load.EMPTY and cocked:
		text = "EMPTY (COCKED)"
	if _message_left > 0.0:
		text = _message
		good = false
	ammo_label.text = text
	ammo_label.modulate = Color(0.7, 1.0, 0.65) if good else Color(1, 0.55, 0.3)
