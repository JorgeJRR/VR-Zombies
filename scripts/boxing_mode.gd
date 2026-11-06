class_name BoxingMode
extends Node3D
## BOXING ARENA: step into the ring and fight a boxer. Stand on the FIGHT pad in your corner
## to ring the bell. Knock the opponent out to move up to a tougher one.
##
## VR: punch with empty hands (you get gloves). Fast punches hurt more. Hit the head for big
## damage, the body for less. His gloves block your punches while his guard is up - go around
## them, or hit him while he punches or rests.
## When his glove pulls back and glows he is about to punch where your head is right now:
## move your head (slip / duck) or put your gloves in the way to block.
##
## PC: left click punch, hold right click to block, move with WASD to dodge.
##
## Everything is built in code when the game starts.

const SAVE_PATH := "user://boxing_mode.cfg"
const WORLD_POSITION := Vector3(0.0, 0.0, -1500.0)
## Half the size of the ring inside the ropes.
const RING_HALF := 3.0
const PLAYER_CORNER := Vector3(-2.3, 0.0, 2.3)
const OPPONENT_CORNER := Vector3(2.3, 0.0, -2.3)
const OPPONENT_MAX_HEALTH := 100.0
## How fast your hand must move (m/s) for a punch to count.
const MIN_PUNCH_SPEED := 1.8
const GLOVE_RADIUS := 0.075
const HEAD_RADIUS := 0.12
## How far his glove reaches from his shoulder (before scaling).
const ARM_REACH := 0.8
const NAMES := ["Rookie Rick", "Iron Ivan", "Fast Fiona", "Big Bruno", "Lightning Lee", "The Champ"]

var player: XRPlayer = null
var active := false
## "idle", "countdown", "fight", "won", "lost"
var state := "idle"
var level := 1
var best_level := 1
var wins := 0

var _sandbox_spawn: Transform3D
var _rng := RandomNumberGenerator.new()
var _state_time := 0.0
var _board: Label3D
var _banner: Label3D
var _player_gloves: Array[MeshInstance3D] = []
var _hand_cooldown := {}
var _pc_punch_time := 0.0
var _pc_punch_left := false
var _pc_block := false

# Opponent.
var _opp: Node3D
var _opp_body: Node3D
var _opp_head: MeshInstance3D
var _opp_torso: MeshInstance3D
var _opp_gloves: Array[MeshInstance3D] = []
var _opp_arms: Array[MeshInstance3D] = []
var _opp_glove_materials: Array[StandardMaterial3D] = []
var _opp_shorts_material: StandardMaterial3D
var _opp_health := OPPONENT_MAX_HEALTH
var _opp_velocity := Vector3.ZERO
var _opp_scale := 1.0
var _opp_strafe := 1.0
var _opp_strafe_time := 0.0
## "guard", "windup", "strike", "recover", "rest", "stagger", "down"
var _opp_action := "guard"
var _opp_action_time := 0.0
var _opp_next_attack := 2.0
var _opp_punch_hand := 0
var _opp_punch_target := Vector3.ZERO
var _opp_punch_body := false
var _opp_punch_start := Vector3.ZERO
var _opp_punch_resolved := false
var _opp_combo := 0
var _opp_head_snap := Vector3.ZERO
## Glove positions in the opponent's local space (before scaling).
var _glove_local: Array[Vector3] = [Vector3(-0.12, 1.5, -0.22), Vector3(0.12, 1.5, -0.22)]


func _ready() -> void:
	add_to_group("boxing_mode")
	position = WORLD_POSITION
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	_rng.randomize()
	_load_progress()
	_build_arena()
	# Before the opponent is built: he moves, the arena doesn't.
	StaticMerge.merge(self)
	_build_opponent()
	_reset_opponent()
	_update_board()


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	player = who
	active = true
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	_sandbox_spawn = player.get_spawn()
	var spawn := _corner_spawn()
	player.set_spawn(spawn)
	player.full_heal()
	player.teleport(spawn)
	_add_player_gloves()
	_set_state("idle")
	_reset_opponent()
	_show_banner("Stand on FIGHT in your corner to ring the bell", 5.0)


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	_remove_player_gloves()
	player.set_spawn(_sandbox_spawn)
	player.teleport(_sandbox_spawn)
	player.full_heal()
	player.set_status("")
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


func _corner_spawn() -> Transform3D:
	# In your corner, facing the middle of the ring.
	var where := to_global(PLAYER_CORNER * 0.5 + Vector3(0, 0.05, 0))
	var facing := (global_position - where) * Vector3(1, 0, 1)
	return Transform3D(Basis.looking_at(facing.normalized(), Vector3.UP), where)


func start_fight() -> void:
	if not active or state == "countdown" or state == "fight":
		return
	player.full_heal()
	_reset_opponent()
	_set_state("countdown")
	_show_banner("Round 1 vs %s\nGet ready..." % _opponent_name(), 3.0)


# --- Game loop ---

func _physics_process(delta: float) -> void:
	if not active or player == null:
		return
	_state_time += delta
	match state:
		"countdown":
			if _state_time >= 3.0:
				_set_state("fight")
				_bell()
				_show_banner("FIGHT!", 1.2)
		"fight":
			_update_opponent(delta)
			_check_player_punches(delta)
			if player.health <= 0.0:
				_player_knocked_out()
		"won":
			_animate_knockdown(delta)
			if _state_time > 4.0:
				_set_state("idle")
				_reset_opponent()
				_show_banner("Next up: %s (level %d)\nStand on FIGHT when ready" % [_opponent_name(), level], 6.0)
		"lost":
			_pose_opponent(delta)
			if _state_time > 4.0:
				player.full_heal()
				_set_state("idle")
				_reset_opponent()
				_show_banner("Stand on FIGHT for a rematch", 6.0)
		_:
			_pose_opponent(delta)
	_update_pc_punch(delta)
	_update_status()


func _set_state(new_state: String) -> void:
	state = new_state
	_state_time = 0.0
	_update_board()


func _player_knocked_out() -> void:
	_set_state("lost")
	_bell()
	_show_banner("KNOCKED OUT!\n%s wins" % _opponent_name(), 4.0)
	_opp_action = "guard"


func _opponent_knocked_out() -> void:
	var beaten := _opponent_name()
	_opp_action = "down"
	_opp_action_time = 0.0
	wins += 1
	level += 1
	best_level = maxi(best_level, level)
	_save_progress()
	_set_state("won")
	_bell()
	Sfx.play_at(_opp, Sfx.ding(), 4.0)
	_show_banner("KNOCKOUT! You beat %s!" % beaten, 4.0)


func _opponent_name() -> String:
	var base: String = NAMES[mini(level - 1, NAMES.size() - 1)]
	if level > NAMES.size():
		base += " %d" % (level - NAMES.size() + 1)
	return base


# --- Your punches ---

func _check_player_punches(delta: float) -> void:
	for key: Variant in _hand_cooldown.keys():
		_hand_cooldown[key] = float(_hand_cooldown[key]) - delta
	if _opp_action == "down":
		return
	for hand: VRHand in [player.left_hand, player.right_hand]:
		if hand.held != null or float(_hand_cooldown.get(hand, 0.0)) > 0.0:
			continue
		if player.desktop_mode:
			continue
		var speed := hand.linear_velocity.length()
		if speed < MIN_PUNCH_SPEED:
			continue
		var fist := hand.hold_point.global_position
		_try_hit(hand, fist, hand.linear_velocity, speed)


## Checks one fist against the opponent. Returns true if it touched him.
func _try_hit(hand: VRHand, fist: Vector3, velocity: Vector3, speed: float) -> bool:
	# His gloves block first while they are up.
	for i in 2:
		if _opp_action in ["strike", "windup"] and i == _opp_punch_hand:
			continue
		if fist.distance_to(_opp_gloves[i].global_position) < GLOVE_RADIUS * _opp_scale + GLOVE_RADIUS + 0.01:
			Sfx.play_at(_opp_gloves[i], Sfx.thud(), -2.0, 0.1)
			if hand:
				_hand_cooldown[hand] = 0.3
				hand.pulse(0.35, 0.05)
			return true
	var head := _opp_head.global_position
	if fist.distance_to(head) < HEAD_RADIUS * _opp_scale + GLOVE_RADIUS:
		_land_hit(hand, clampf(speed * 3.2, 5.0, 22.0), velocity, true)
		return true
	var local := _opp_torso.global_transform.affine_inverse() * fist
	var half := (_opp_torso.mesh as BoxMesh).size * 0.5 + Vector3.ONE * GLOVE_RADIUS
	if absf(local.x) < half.x and absf(local.y) < half.y and absf(local.z) < half.z:
		_land_hit(hand, clampf(speed * 2.0, 3.0, 12.0), velocity, false)
		return true
	return false


func _land_hit(hand: VRHand, damage: float, velocity: Vector3, head: bool) -> void:
	if hand:
		_hand_cooldown[hand] = 0.35
		hand.pulse(clampf(damage / 18.0, 0.4, 1.0), 0.08)
	_opp_health = maxf(_opp_health - damage, 0.0)
	Sfx.play_at(_opp_head if head else _opp_torso, Sfx.impact_flesh(), 4.0, 0.12)
	Sfx.play_at(_opp_head if head else _opp_torso, Sfx.thud(), 0.0, 0.1)
	var push := velocity * Vector3(1, 0, 1)
	if push.length_squared() > 0.001:
		_opp_velocity += push.normalized() * clampf(damage * 0.08, 0.3, 1.6)
	if head:
		_opp_head_snap = _opp.global_basis.inverse() * velocity.normalized() * clampf(damage / 40.0, 0.1, 0.5)
	# A big hit stops his punch.
	if damage >= 12.0 and _opp_action in ["windup", "guard", "recover"]:
		_opp_action = "stagger"
		_opp_action_time = 0.0
		_set_glove_glow(-1)
	_update_board()
	if _opp_health <= 0.0:
		_opponent_knocked_out()


# --- PC mode ---

func _unhandled_input(event: InputEvent) -> void:
	if not active or player == null or not player.desktop_mode:
		return
	var mouse := event as InputEventMouseButton
	if mouse == null or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if mouse.button_index == MOUSE_BUTTON_RIGHT:
		_pc_block = mouse.pressed
	elif mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed and _pc_punch_time <= 0.0:
		var hand := player.left_hand if _pc_punch_left else player.right_hand
		if hand.held != null:
			return
		_pc_punch_time = 0.3
		_pc_punch_left = not _pc_punch_left
		if state == "fight":
			var cam := player.camera.global_transform
			var forward := -cam.basis.z
			var hit := false
			# Step along the punch until it touches something.
			for i in range(4, 15):
				var point := cam.origin + forward * (i * 0.08)
				if _try_hit(null, point, forward * 6.0, 5.0):
					hit = true
					break
			if not hit:
				Sfx.play_at(hand, Sfx.pull_hum(), -18.0, 0.2)


func _update_pc_punch(delta: float) -> void:
	if not player.desktop_mode:
		return
	_pc_punch_time = maxf(_pc_punch_time - delta, 0.0)
	var cam := player.camera.global_transform
	# Desktop controls placed the hands this frame already; push them out for a punch or a block.
	if _pc_block:
		player.left_hand.global_position = cam * Vector3(-0.09, -0.04, -0.3)
		player.right_hand.global_position = cam * Vector3(0.09, -0.04, -0.3)
	elif _pc_punch_time > 0.0:
		var hand := player.right_hand if _pc_punch_left else player.left_hand
		var reach := sin((0.3 - _pc_punch_time) / 0.3 * PI)
		hand.global_position = hand.global_position.lerp(cam * Vector3(0.0, -0.05, -0.75), reach)


# --- Opponent AI ---

func _update_opponent(delta: float) -> void:
	var head := player.camera.global_position
	var to_player := (head - _opp.global_position) * Vector3(1, 0, 1)
	var distance := to_player.length()
	var forward := to_player / maxf(distance, 0.001)
	var speed_factor := 1.0 + (level - 1) * 0.12

	# Movement: keep at punching distance and circle around you.
	_opp_strafe_time -= delta
	if _opp_strafe_time <= 0.0:
		_opp_strafe = [-1.0, 0.0, 1.0][_rng.randi() % 3]
		_opp_strafe_time = _rng.randf_range(0.8, 2.0)
	var wanted := Vector3.ZERO
	if _opp_action in ["guard", "rest", "recover"]:
		var keep := 0.8 if _opp_action != "rest" else 1.5
		wanted = forward * clampf((distance - keep) * 2.0, -1.0, 1.0) * 1.2 * speed_factor
		wanted += forward.cross(Vector3.UP) * _opp_strafe * 0.45
	_opp_velocity = _opp_velocity.move_toward(wanted, delta * 6.0)
	var pos := _opp.position + _opp_velocity * delta
	var limit := RING_HALF - 0.45
	pos.x = clampf(pos.x, -limit, limit)
	pos.z = clampf(pos.z, -limit, limit)
	_opp.position = pos
	if distance > 0.05:
		var target_basis := Basis.looking_at(forward, Vector3.UP).scaled(Vector3.ONE * _opp_scale)
		_opp.global_basis = _opp.global_basis.orthonormalized().slerp(Basis.looking_at(forward, Vector3.UP), minf(delta * 8.0, 1.0)).scaled(Vector3.ONE * _opp_scale)
		if _opp_action == "windup":
			_opp.global_basis = target_basis

	# Attacks.
	_opp_action_time += delta
	match _opp_action:
		"guard":
			_opp_next_attack -= delta * speed_factor
			if _opp_next_attack <= 0.0 and distance < 1.25:
				_start_punch(head)
		"windup":
			if _opp_action_time >= _windup_time():
				_opp_action = "strike"
				_opp_action_time = 0.0
				_opp_punch_start = _opp_gloves[_opp_punch_hand].global_position
				_opp_punch_resolved = false
		"strike":
			if _opp_action_time >= 0.11 and not _opp_punch_resolved:
				_opp_punch_resolved = true
				_resolve_punch()
			if _opp_action_time >= 0.22:
				_set_glove_glow(-1)
				if _opp_combo > 0 and distance < 1.3:
					_opp_combo -= 1
					_start_punch(head, 1 - _opp_punch_hand)
				else:
					_opp_action = "recover"
					_opp_action_time = 0.0
		"recover":
			if _opp_action_time >= 0.35:
				# Sometimes he drops his guard to rest: your chance.
				if _rng.randf() < 0.35:
					_opp_action = "rest"
				else:
					_opp_action = "guard"
				_opp_action_time = 0.0
				_opp_next_attack = _rng.randf_range(0.9, 2.2)
		"rest":
			if _opp_action_time >= maxf(1.3 - level * 0.12, 0.5):
				_opp_action = "guard"
				_opp_action_time = 0.0
		"stagger":
			if _opp_action_time >= 0.6:
				_opp_action = "guard"
				_opp_action_time = 0.0
				_opp_next_attack = _rng.randf_range(0.4, 1.2)
	_pose_opponent(delta)


## Where his punch ends (his local space): your head when he started, or arm's length.
func _opp_punch_end_local(hand: int) -> Vector3:
	var side := -1.0 if hand == 0 else 1.0
	var shoulder := Vector3(side * 0.21, 1.38, 0.0)
	var target := _opp.global_transform.affine_inverse() * _opp_punch_target
	var arm := target - shoulder
	return shoulder + arm.limit_length(ARM_REACH)


func _windup_time() -> float:
	return maxf(0.55 - (level - 1) * 0.05, 0.28)


func _start_punch(head: Vector3, hand := -1) -> void:
	_opp_punch_hand = hand if hand >= 0 else _rng.randi() % 2
	_opp_punch_body = _rng.randf() < 0.25
	if hand < 0:
		_opp_combo = 1 if _rng.randf() < 0.15 + level * 0.07 else 0
	# He aims at where your head is now. Move it before the punch lands.
	_opp_punch_target = head
	if _opp_punch_body:
		_opp_punch_target = head - Vector3(0, 0.45, 0)
	_opp_action = "windup"
	_opp_action_time = 0.0
	_set_glove_glow(_opp_punch_hand)


func _resolve_punch() -> void:
	var glove := _opp.global_transform * _opp_punch_end_local(_opp_punch_hand)
	var head := player.camera.global_position
	var damage := 7.0 + level * 1.5
	# Blocked: one of your gloves is in the way, near the end of the punch.
	var blockers: Array[Vector3] = []
	if player.desktop_mode:
		if _pc_block:
			blockers.append(head + (-player.camera.global_basis.z) * 0.25)
	else:
		for hand: VRHand in [player.left_hand, player.right_hand]:
			if hand.held == null:
				blockers.append(hand.hold_point.global_position)
	for point in blockers:
		var on_line := Geometry3D.get_closest_point_to_segment(point, _opp_punch_start, glove)
		var from_end := on_line.distance_to(glove)
		if point.distance_to(on_line) < 0.17 and from_end < 0.55:
			Sfx.play_at(player.camera, Sfx.thud(), -2.0, 0.1)
			for hand: VRHand in [player.left_hand, player.right_hand]:
				hand.pulse(0.35, 0.06)
			_show_banner("Blocked!", 0.6)
			return
	var hit := false
	if _opp_punch_body:
		var body := Vector2(head.x, head.z)
		hit = body.distance_to(Vector2(glove.x, glove.z)) < 0.32 and absf(glove.y - (head.y - 0.45)) < 0.35
		damage *= 0.6
	else:
		hit = glove.distance_to(head) < 0.21
	if hit:
		player.take_damage(damage, glove, (head - glove).normalized(), 2.0, _opp)
		Sfx.play_at(player.camera, Sfx.thud(), 4.0, 0.1)
	elif not _opp_punch_body:
		_show_banner("Dodged!", 0.6)


func _set_glove_glow(index: int) -> void:
	for i in 2:
		var material := _opp_glove_materials[i]
		material.emission_energy_multiplier = 2.5 if i == index else 0.0


## Moves his gloves, arms and head to match what he is doing.
func _pose_opponent(delta: float) -> void:
	var rest := _opp_action in ["rest", "recover", "stagger"] or state == "lost"
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var wanted := Vector3(side * 0.12, 1.5, -0.22)
		if rest:
			wanted = Vector3(side * 0.2, 1.2, -0.18)
		if state == "lost":
			# Arms up, celebrating.
			wanted = Vector3(side * 0.3, 2.0, -0.05)
		var follow := 12.0
		if i == _opp_punch_hand and state == "fight":
			if _opp_action == "windup":
				wanted = Vector3(side * 0.18, 1.45 if not _opp_punch_body else 1.15, 0.0)
				follow = 10.0
			elif _opp_action == "strike":
				var reach := minf(_opp_action_time / 0.11, 1.0)
				wanted = wanted.lerp(_opp_punch_end_local(i), reach)
				follow = 60.0
		_glove_local[i] = _glove_local[i].lerp(wanted, minf(delta * follow, 1.0))
		_opp_gloves[i].position = _glove_local[i]
		# Arm: a box from the shoulder to the glove.
		var shoulder := Vector3(side * 0.21, 1.38, 0.0)
		var arm := _glove_local[i] - shoulder
		var length := maxf(arm.length(), 0.05)
		var up := Vector3.UP if absf(arm.normalized().dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
		_opp_arms[i].transform = Transform3D(Basis.looking_at(arm / length, up).scaled_local(Vector3(1, 1, length)), shoulder + arm * 0.5)
	# Head snaps back when hit, then recovers. Bobs a little.
	_opp_head_snap = _opp_head_snap.move_toward(Vector3.ZERO, delta * 1.5)
	var bob := sin(Time.get_ticks_msec() * 0.006) * 0.015 if state != "won" else 0.0
	_opp_head.position = Vector3(0, 1.6 + bob, 0) + _opp_head_snap * 0.3
	_opp_body.position.y = bob * 0.5


func _animate_knockdown(delta: float) -> void:
	# He falls backwards onto the canvas.
	_opp_action_time += delta
	var fall := clampf(_opp_action_time / 0.8, 0.0, 1.0)
	_opp_body.rotation.x = lerpf(0.0, PI * 0.5, fall * fall)
	_opp_body.position.y = 0.12 * fall


func _reset_opponent() -> void:
	if _opp == null:
		return
	_opp_health = OPPONENT_MAX_HEALTH
	_opp_action = "guard"
	_opp_action_time = 0.0
	_opp_next_attack = 2.0
	_opp_velocity = Vector3.ZERO
	_opp_head_snap = Vector3.ZERO
	_opp_body.rotation = Vector3.ZERO
	_opp_body.position = Vector3.ZERO
	_set_glove_glow(-1)
	# About your height, so his head is where you can reach it.
	_opp_scale = 1.0
	if player:
		var head_height := player.camera.global_position.y - global_position.y
		_opp_scale = clampf(head_height / 1.6, 0.8, 1.15)
	_opp.position = OPPONENT_CORNER + Vector3(-0.35, 0, 0.35)
	var facing := (Vector3.ZERO - _opp.position).normalized()
	_opp.basis = Basis.looking_at(facing, Vector3.UP).scaled(Vector3.ONE * _opp_scale)
	var hue := fmod(0.0 + (level - 1) * 0.17, 1.0)
	_opp_shorts_material.albedo_color = Color.from_hsv(hue, 0.75, 0.75)
	for material in _opp_glove_materials:
		material.albedo_color = Color.from_hsv(hue, 0.85, 0.8)
		material.emission = Color(1.0, 0.85, 0.2)
	_update_board()


# --- Board, banner, status ---

func _update_board() -> void:
	if _board == null:
		return
	var bar := ""
	var filled := int(round(_opp_health / OPPONENT_MAX_HEALTH * 20.0))
	for i in 20:
		bar += "|" if i < filled else "."
	_board.text = "BOXING ARENA\nLevel %d: %s\n[%s]\nWins: %d   Best level: %d" % [level, _opponent_name(), bar, wins, best_level]


func _update_status() -> void:
	player.set_status("BOXING  L%d\nYou %d  |  %s %d" % [level, int(player.health), _opponent_name(), int(_opp_health)])


func _show_banner(text: String, seconds: float) -> void:
	_banner.text = text
	_banner.visible = true
	var shown := text
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if _banner.text == shown:
			_banner.visible = false)


func _bell() -> void:
	for i in 3:
		get_tree().create_timer(i * 0.28).timeout.connect(func() -> void:
			if active:
				Sfx.play_at(_banner, Sfx.ding(), 6.0))


# --- Player gloves ---

func _add_player_gloves() -> void:
	_remove_player_gloves()
	var material := LevelBuilder.color_material(Color(0.15, 0.3, 0.85), 0.45)
	for hand: VRHand in [player.left_hand, player.right_hand]:
		var mesh := SphereMesh.new()
		mesh.radius = GLOVE_RADIUS
		mesh.height = GLOVE_RADIUS * 2.0
		var glove := MeshInstance3D.new()
		glove.name = "BoxingGlove"
		glove.mesh = mesh
		glove.material_override = material
		glove.scale = Vector3(1.0, 1.0, 1.25)
		glove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hand.hold_point.add_child(glove)
		_player_gloves.append(glove)


func _remove_player_gloves() -> void:
	for glove in _player_gloves:
		if is_instance_valid(glove):
			glove.queue_free()
	_player_gloves.clear()


# --- Building ---

func _build_arena() -> void:
	var floor_material := LevelBuilder.grid_material(Color(0.16, 0.16, 0.19), Color(0.22, 0.22, 0.26), 2.0)
	var canvas := LevelBuilder.color_material(Color(0.82, 0.84, 0.88), 0.9)
	var apron := LevelBuilder.color_material(Color(0.12, 0.14, 0.35), 0.8)
	var rope := LevelBuilder.color_material(Color(0.85, 0.1, 0.1), 0.5)
	var post := LevelBuilder.color_material(Color(0.2, 0.2, 0.22), 0.4)
	var red_pad := LevelBuilder.color_material(Color(0.85, 0.12, 0.12), 0.6)
	var blue_pad := LevelBuilder.color_material(Color(0.12, 0.3, 0.9), 0.6)
	var white_pad := LevelBuilder.color_material(Color(0.92, 0.92, 0.92), 0.6)
	var seat_material := LevelBuilder.color_material(Color(0.25, 0.27, 0.32), 0.8)

	LevelBuilder.block(self, Vector3(60, 1, 60), Vector3(0, -0.5, 0), floor_material)
	# Canvas and apron (visual; you walk on the floor underneath).
	LevelBuilder.visual_box(self, Vector3(RING_HALF * 2.0 + 0.6, 0.02, RING_HALF * 2.0 + 0.6), Vector3(0, 0.01, 0), canvas)
	LevelBuilder.visual_box(self, Vector3(RING_HALF * 2.0 + 1.0, 0.012, RING_HALF * 2.0 + 1.0), Vector3(0, 0.004, 0), apron)
	LevelBuilder.label(self, "BOXING", Vector3(0, 0.025, 0), 0.02, false, 96).rotation_degrees.x = -90.0

	# Corner posts and ropes.
	var corner := RING_HALF + 0.1
	var pads := {Vector2(-1, 1): blue_pad, Vector2(1, -1): red_pad, Vector2(-1, -1): white_pad, Vector2(1, 1): white_pad}
	for c: Vector2 in pads:
		LevelBuilder.cylinder(self, 0.07, 1.5, Vector3(c.x * corner, 0.75, c.y * corner), post)
		LevelBuilder.visual_box(self, Vector3(0.18, 1.1, 0.18), Vector3(c.x * (corner - 0.08), 0.85, c.y * (corner - 0.08)), pads[c])
	for height in [0.5, 0.85, 1.2]:
		for side in [-1.0, 1.0]:
			LevelBuilder.visual_box(self, Vector3(corner * 2.0, 0.04, 0.04), Vector3(0, height, side * corner), rope)
			LevelBuilder.visual_box(self, Vector3(0.04, 0.04, corner * 2.0), Vector3(side * corner, height, 0), rope)
	# Invisible walls behind the ropes keep you in the ring.
	for side in [-1.0, 1.0]:
		_wall(Vector3(corner * 2.0, 2.2, 0.1), Vector3(0, 1.1, side * (corner + 0.05)))
		_wall(Vector3(0.1, 2.2, corner * 2.0), Vector3(side * (corner + 0.05), 1.1, 0))

	# Pads in your corner.
	LevelBuilder.stand_pad(self, PLAYER_CORNER, "FIGHT", 2.0).activated.connect(start_fight)
	LevelBuilder.stand_pad(self, Vector3(-2.3, 0.0, -2.3), "EXIT TO SANDBOX", 4.0).activated.connect(exit_to_sandbox)

	# Lights over the ring.
	LevelBuilder.visual_box(self, Vector3(4.0, 0.25, 4.0), Vector3(0, 6.0, 0), post)
	for x in [-1.6, 1.6]:
		for z in [-1.6, 1.6]:
			LevelBuilder.visual_box(self, Vector3(0.5, 0.06, 0.5), Vector3(x, 5.86, z), LevelBuilder.color_material(Color(1.0, 0.97, 0.88), 0.3, 3.0))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 5.0, 0)
	lamp.omni_range = 12.0
	lamp.light_energy = 2.0
	lamp.light_color = Color(1.0, 0.96, 0.88)
	add_child(lamp)

	# Scoreboard and banner.
	_board = LevelBuilder.label(self, "", Vector3(0, 4.3, 0), 0.006, true, 56)
	_board.modulate = Color(1.0, 0.92, 0.5)
	_banner = LevelBuilder.label(self, "", Vector3(0, 2.6, 0), 0.006, true, 64)
	_banner.modulate = Color(1.0, 1.0, 1.0)
	_banner.no_depth_test = true
	_banner.visible = false
	var help := LevelBuilder.label(self,
			"HOW TO BOX\nPunch with empty hands. Head = big damage.\nHis gloves block - go around them,\nor hit him while he punches or rests.\nGLOWING GLOVE = punch coming:\nmove your head or block with your gloves.\nPC: left click punch, hold right click block",
			Vector3(-RING_HALF - 1.2, 1.7, 0.8), 0.0035, false, 44)
	help.rotation_degrees.y = 90.0

	# Crowd on bleachers around the ring.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for side in 4:
		var yaw := side * 90.0
		var turn := Basis(Vector3.UP, deg_to_rad(yaw))
		for row in 4:
			var distance := 7.0 + row * 1.3
			var height := row * 0.55
			var step := LevelBuilder.block(self, Vector3(16.0, 0.5 + height, 1.2), turn * Vector3(0, (0.5 + height) * 0.5, distance), seat_material)
			step.rotation_degrees.y = yaw
			for i in 14:
				if rng.randf() < 0.25:
					continue
				var x := -7.0 + i + rng.randf_range(-0.2, 0.2)
				var base := turn * Vector3(x, 0.5 + height, distance)
				var shirt := LevelBuilder.color_material(Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.8), rng.randf_range(0.4, 0.9)), 0.8)
				var fan := LevelBuilder.visual_box(self, Vector3(0.4, 0.6, 0.3), base + Vector3(0, 0.3, 0), shirt)
				fan.rotation_degrees.y = yaw
				var head := MeshInstance3D.new()
				var sphere := SphereMesh.new()
				sphere.radius = 0.12
				sphere.height = 0.24
				head.mesh = sphere
				head.material_override = LevelBuilder.color_material(Color.from_hsv(0.07, rng.randf_range(0.3, 0.6), rng.randf_range(0.35, 0.9)), 0.7)
				head.position = base + Vector3(0, 0.75, 0)
				add_child(head)


func _wall(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _build_opponent() -> void:
	var skin := LevelBuilder.color_material(Color(0.78, 0.56, 0.42), 0.6)
	var dark := LevelBuilder.color_material(Color(0.1, 0.1, 0.1), 0.5)
	_opp_shorts_material = LevelBuilder.color_material(Color(0.8, 0.15, 0.15), 0.6)
	_opp = Node3D.new()
	_opp.name = "Opponent"
	add_child(_opp)
	_opp_body = Node3D.new()
	_opp.add_child(_opp_body)
	for side in [-1.0, 1.0]:
		LevelBuilder.visual_box(_opp_body, Vector3(0.14, 0.82, 0.16), Vector3(side * 0.11, 0.41, 0.05), skin)
		LevelBuilder.visual_box(_opp_body, Vector3(0.15, 0.08, 0.26), Vector3(side * 0.11, 0.04, 0.0), dark)
	LevelBuilder.visual_box(_opp_body, Vector3(0.38, 0.24, 0.24), Vector3(0, 0.88, 0), _opp_shorts_material)
	_opp_torso = LevelBuilder.visual_box(_opp_body, Vector3(0.42, 0.48, 0.24), Vector3(0, 1.22, 0), skin)
	LevelBuilder.visual_box(_opp_body, Vector3(0.1, 0.08, 0.1), Vector3(0, 1.49, 0), skin)
	_opp_head = MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = HEAD_RADIUS
	head_mesh.height = HEAD_RADIUS * 2.2
	_opp_head.mesh = head_mesh
	_opp_head.material_override = skin
	_opp_head.position = Vector3(0, 1.6, 0)
	_opp_body.add_child(_opp_head)
	# Face: eyes and a headband, so you can see where he looks.
	for side in [-1.0, 1.0]:
		LevelBuilder.visual_box(_opp_head, Vector3(0.035, 0.02, 0.02), Vector3(side * 0.045, 0.03, -0.11), dark)
	LevelBuilder.visual_box(_opp_head, Vector3(0.25, 0.04, 0.25), Vector3(0, 0.07, 0), _opp_shorts_material)
	for i in 2:
		var material := LevelBuilder.color_material(Color(0.8, 0.1, 0.1), 0.45)
		material.emission_enabled = true
		material.emission = Color(1.0, 0.85, 0.2)
		material.emission_energy_multiplier = 0.0
		_opp_glove_materials.append(material)
		var glove := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = GLOVE_RADIUS
		sphere.height = GLOVE_RADIUS * 2.0
		glove.mesh = sphere
		glove.material_override = material
		glove.scale = Vector3(1.0, 1.0, 1.25)
		glove.position = _glove_local[i]
		_opp_body.add_child(glove)
		_opp_gloves.append(glove)
		var arm_mesh := BoxMesh.new()
		arm_mesh.size = Vector3(0.09, 0.09, 1.0)
		var arm := MeshInstance3D.new()
		arm.mesh = arm_mesh
		arm.material_override = skin
		_opp_body.add_child(arm)
		_opp_arms.append(arm)


# --- Saving ---

func _load_progress() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		level = int(config.get_value("boxing", "level", 1))
		best_level = int(config.get_value("boxing", "best_level", level))
		wins = int(config.get_value("boxing", "wins", 0))


func _save_progress() -> void:
	var config := ConfigFile.new()
	config.set_value("boxing", "level", level)
	config.set_value("boxing", "best_level", best_level)
	config.set_value("boxing", "wins", wins)
	config.save(SAVE_PATH)
