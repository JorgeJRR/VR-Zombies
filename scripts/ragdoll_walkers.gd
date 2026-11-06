extends Node3D
## Living ragdolls that wander around the main map: the lobby, the lobby building (foyer, hall
## and rooms) and the courtyard. They only exist while you're on the main map (not in an
## activity or seated in a vehicle). At most MAX_WALKERS at a time; dead ones vanish after
## CORPSE_TIME seconds and new ones walk in to replace them.
##
## They follow a network of waypoints that keeps them around the edges of the lobby (away from
## the gun tables and off the bowling lane) and through the doorways.
##
## Fights: a walker that comes near you has a 50% chance to attack. It punches you, or if a loose
## gun or blade is close it grabs that and uses it (a gun is fired from in front of it).
## "Joel the mini" are small blue walkers. When one is hurt, the other minis nearby go and fight
## whoever hurt it, most of the time.

const RAGDOLL_SCENE := preload("res://scenes/props/ragdoll.tscn")
## Each walker is about a dozen physics bodies with muscles, so keep this low for VR frame rate.
const MAX_WALKERS := 12
const CORPSE_TIME := 60.0
const SPAWN_INTERVAL := 1.0
## Don't pop into existence right next to the player.
const MIN_SPAWN_DISTANCE := 9.0
const ACTIVITY_GROUPS := [
	"survival", "city_mode", "plank_mode", "marksman_range", "sniper_range",
	"car_mode", "bank_chase", "fortress_defense", "flight_mode",
]
const COLORS := [Color(0.95, 0.55, 0.15), Color(0.3, 0.6, 0.95), Color(0.4, 0.8, 0.4), Color(0.9, 0.85, 0.3),
		Color(0.85, 0.4, 0.75), Color(0.6, 0.6, 0.62), Color(0.9, 0.35, 0.3), Color(0.35, 0.8, 0.8)]

## Joel the minis: a share of the spawns, smaller and a deeper blue than the other colours.
const MINI_CHANCE := 0.2
const MINI_SIZE := 0.6
const MINI_COLOR := Color(0.1, 0.35, 1.0)
## Chance that a nearby mini joins the fight when another mini is hurt.
const MINI_HELP_CHANCE := 0.8
const MINI_HELP_RANGE := 8.0
const MINI_HELP_TIME := 12.0
## A mini that was just hurt waits this long before calling for help again.
const MINI_CALL_COOLDOWN := 2.0

## A walker near you gets one chance to attack, then waits this long before the next chance.
const ATTACK_RANGE := 9.0
const ATTACK_CHANCE := 0.5
const ATTACK_COOLDOWN := 25.0
## Give up after this long, or once you are this far away.
const ATTACK_TIME := 40.0
const ATTACK_GIVE_UP := 30.0
## How far a loose gun or blade can be from a walker and still be picked up.
const WEAPON_SEARCH_RANGE := 5.0
const GUN_RANGE := 12.0
const STRIKE_RANGE := 1.0
const GUN_INTERVAL := 1.2
const STRIKE_INTERVAL := 1.0
## Swings: how long a slash or a punch takes (s), how far round the body the arm starts (radians)
## and where a slash ends. A blow lands only if the blade tip or fist gets within HIT_RADIUS of the target.
const SLASH_TIME := 0.5
const PUNCH_TIME := 0.35
const SLASH_FROM := 0.9
const SLASH_TO := -0.4
const BLADE_REACH := 0.6
const PUNCH_REACH := 0.25
const HIT_RADIUS := 0.7
## A gun is only fired once it points this close to the target (dot product of muzzle and target directions).
const AIM_TOLERANCE := 0.92
const GUN_DAMAGE := 8.0
const MELEE_DAMAGE := 14.0
const PUNCH_DAMAGE := 6.0
const ATTACK_LINES := ["Gimme your stuff!", "You're going down!", "Hyah!", "Come here, you!"]
const GUN_LINES := ["Got a gun! Freeze!", "Say bye bye!", "Hands up!"]
const MELEE_LINES := ["Swing time!", "Let's see how you like this!"]
const MINI_HELP_LINES := ["Hang on, I'm coming!", "Leave them alone!", "Joel to the rescue!", "Not on my watch!"]
## Hits on the weapon or its arm (shots, blows, punches) that knock it out of the walker's hand.
const DISARM_HITS := 4.0
const DISARM_LINES := ["Hey, give that back!", "My gun!", "Ow, my hand!"]

## Waypoints (x, z) on the ground.
const POINTS := [
	# 0-7: lobby, around the edges. The west side keeps east of the bowling lane (x = -16).
	Vector2(-16, -16), Vector2(0, -16.5), Vector2(16, -16), Vector2(16.5, 0),
	Vector2(16, 16), Vector2(0, 16.5), Vector2(-12, 16.5), Vector2(-12.5, 2),
	# 8-9: west opening and foyer.
	Vector2(-21, 0), Vector2(-25, 0),
	# 10-12: hall.
	Vector2(-35.67, 0), Vector2(-47, 0), Vector2(-58.33, 0),
	# 13-18: just inside each room (north then south).
	Vector2(-35.67, -6.5), Vector2(-47, -6.5), Vector2(-58.33, -6.5),
	Vector2(-35.67, 6.5), Vector2(-47, 6.5), Vector2(-58.33, 6.5),
	# 19: south opening. 20-27: courtyard.
	Vector2(-15, 21.5), Vector2(-15, 30), Vector2(-20, 45), Vector2(5, 40), Vector2(-33, 63),
	Vector2(-18, 70), Vector2(0, 95), Vector2(-33, 100), Vector2(20, 58),
	# 28-29: foyer corners.
	Vector2(-25, -5), Vector2(-26, 6),
	# 30-31: around the pin end of the bowling lane, to the west opening.
	Vector2(-13, -4.2), Vector2(-18.6, -4.2),
]
const LINKS := [
	[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 7], [7, 30], [30, 0],
	[30, 31], [31, 8], [0, 31], [8, 9], [9, 10], [9, 28], [9, 29], [10, 11], [11, 12],
	[10, 13], [11, 14], [12, 15], [10, 16], [11, 17], [12, 18],
	[6, 19], [19, 20], [20, 21], [20, 22], [21, 23], [21, 24], [24, 25], [23, 26], [24, 26],
	[22, 27], [27, 25], [27, 24],
]

var _player: XRPlayer
var _walkers: Array = []
var _spawn_timer := 0.0
var _check_timer := 0.0
var _chat_timer := 0.0
var _attack_timer := 0.0
var _on_map := false
var _neighbours: Array = []


func _ready() -> void:
	_neighbours.resize(POINTS.size())
	for i in POINTS.size():
		_neighbours[i] = []
	for link: Array in LINKS:
		(_neighbours[link[0]] as Array).append(link[1])
		(_neighbours[link[1]] as Array).append(link[0])


func _physics_process(delta: float) -> void:
	# Ragdolls removed by the remover (or freed some other way) go first, so nothing below touches them.
	_prune_removed()
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.5
		var was_on_map := _on_map
		_on_map = _player_on_main_map()
		if was_on_map and not _on_map:
			_clear_all()
	if not _on_map:
		return

	# Remove ragdolls that are gone, and dead ones after a minute.
	for i in range(_walkers.size() - 1, -1, -1):
		var walker: Dictionary = _walkers[i]
		var doll: Ragdoll = walker.doll
		if not is_instance_valid(doll):
			_drop_weapon(walker)
			_walkers.remove_at(i)
			continue
		if doll.is_dead():
			walker.dead_time = float(walker.dead_time) + delta
			if float(walker.dead_time) >= CORPSE_TIME:
				doll.queue_free()
				_walkers.remove_at(i)
			continue
		_carry_weapon(walker)
		_steer(walker, delta)

	_chat_timer -= delta
	if _chat_timer <= 0.0:
		_chat_timer = 0.5
		_find_conversations()

	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = 0.5
		_roll_attacks()

	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and _walkers.size() < MAX_WALKERS:
		_spawn_timer = SPAWN_INTERVAL
		_spawn()


## Forgets walkers whose ragdoll no longer exists, and lets go of the weapon they were holding.
## Checks the raw dictionary value: a freed ragdoll can't be assigned to a typed variable.
func _prune_removed() -> void:
	for i in range(_walkers.size() - 1, -1, -1):
		var walker: Dictionary = _walkers[i]
		if not is_instance_valid(walker.doll):
			_drop_weapon(walker)
			_walkers.remove_at(i)


## Follows the path; picks a new destination after a short pause; re-routes when stuck.
## Also: chats with others, walks along with a friend, runs to help or runs away.
func _steer(walker: Dictionary, delta: float) -> void:
	var doll: Ragdoll = walker.doll
	var hips := doll.get_hip_position()
	var flat_hips := Vector2(hips.x, hips.z)
	walker.talked = maxf(float(walker.talked) - delta, 0.0)
	walker.react = maxf(float(walker.react) - delta, 0.0)
	walker.attack_cd = maxf(float(walker.attack_cd) - delta, 0.0)
	walker.call_cd = maxf(float(walker.call_cd) - delta, 0.0)
	if walker.conv != null:
		_update_conversation(walker, delta)
		return
	if walker.help != null:
		if _update_help(walker, delta):
			return
	if walker.defend != null:
		if _update_defend(walker, delta):
			return
	if walker.attack != null:
		if _update_attack(walker, delta):
			return
	if float(walker.flee) > 0.0:
		walker.flee = float(walker.flee) - delta
		if float(walker.flee) <= 0.0:
			doll.walk_speed = float(walker.speed)
	if walker.leader != null:
		if _update_follow(walker):
			return
	var path: Array = walker.path
	if path.is_empty():
		walker.pause = float(walker.pause) - delta
		if float(walker.pause) <= 0.0:
			var from := _nearest_point(flat_hips)
			walker.path = _route(from, randi() % POINTS.size())
			walker.progress_time = 0.0
			walker.best = INF
		return
	var goal: Vector2 = POINTS[path[0]] + Vector2(walker.offset)
	var distance := flat_hips.distance_to(goal)
	if distance < 0.9:
		path.pop_front()
		if path.is_empty():
			doll.stop_walking()
			walker.pause = randf_range(1.5, 6.0)
			return
		goal = POINTS[path[0]] + Vector2(walker.offset)
		distance = flat_hips.distance_to(goal)
		walker.best = INF
		walker.progress_time = 0.0
	doll.walk_to(Vector3(goal.x, hips.y, goal.y))
	# Stuck (bumping into something, or lying on the floor for long): try another way.
	if distance < float(walker.best) - 0.3:
		walker.best = distance
		walker.progress_time = 0.0
	else:
		walker.progress_time = float(walker.progress_time) + delta
		if float(walker.progress_time) > 6.0:
			walker.offset = Vector2(randf_range(-1.2, 1.2), randf_range(-1.2, 1.2))
			walker.path = _route(_nearest_point(flat_hips), randi() % POINTS.size())
			walker.progress_time = 0.0
			walker.best = INF


func _spawn() -> void:
	var player_pos := _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	var start := -1
	for attempt in 12:
		var candidate := randi() % POINTS.size()
		var point: Vector2 = POINTS[candidate]
		if Vector2(player_pos.x, player_pos.z).distance_to(point) >= MIN_SPAWN_DISTANCE:
			start = candidate
			break
	if start < 0:
		return
	var doll := RAGDOLL_SCENE.instantiate() as Ragdoll
	doll.in_reset_group = false
	if randf() < MINI_CHANCE:
		doll.display_name = Ragdoll.MINI_NAME
		doll.size_scale = MINI_SIZE
		doll.body_color = MINI_COLOR
	else:
		doll.body_color = COLORS[randi() % COLORS.size()]
	doll.walk_speed = randf_range(0.8, 1.25)
	var point: Vector2 = POINTS[start]
	var offset := Vector2(randf_range(-0.8, 0.8), randf_range(-0.8, 0.8))
	doll.position = Vector3(point.x + offset.x, 0.0, point.y + offset.y)
	doll.rotation.y = randf() * TAU
	add_child(doll)
	var walker := {"doll": doll, "path": [], "pause": randf_range(0.0, 2.0), "offset": offset,
			"dead_time": 0.0, "best": INF, "progress_time": 0.0,
			"speed": doll.walk_speed, "conv": null, "leader": null, "help": null, "flee": 0.0,
			"talked": randf_range(3.0, 12.0), "react": 0.0,
			"attack": null, "defend": null, "armed": null, "attack_cd": randf_range(0.0, 4.0), "call_cd": 0.0,
			"disarm": 0.0, "shot_cb": null}
	_walkers.append(walker)
	doll.hurt.connect(func(_doll: Ragdoll, damage: float) -> void: _on_hurt(walker, damage))
	doll.died.connect(func(_doll: Ragdoll) -> void: _on_died(walker))
	doll.arm_hit.connect(func(_doll: Ragdoll, _damage: float) -> void: _count_disarm_hit(walker))


# --- Talking ---

## Conversations: [speaker (0 = the one who starts, 1 = the other), line]. {a} / {b} are their
## names, {song} is the music playing. Lines marked with "*" make the speaker smile.
const CHATS := [
	[[0, "Hey {b}!"], [1, "Oh hi {a}! How's it going?"], [0, "*Pretty good! Nice day today."], [1, "*Perfect for bowling."]],
	[[0, "Did you see the guy with all the guns?"], [1, "Yeah... he looks dangerous."], [0, "Let's stay out of his way."], [1, "Good idea."]],
	[[0, "{b}! Is this {song}?"], [1, "*I think so! I love this one."], [0, "*Me too!"]],
	[[0, "Want to go for a walk, {b}?"], [1, "*Sure, let's go!"]],
	[[0, "I heard there's a SWAT raid tonight."], [1, "In that dark house? No thanks."], [0, "Same."]],
	[[0, "Have you met Liam De gargantuan?"], [1, "The huge red guy?"], [0, "*He's actually really nice."], [1, "I'm still scared of him."]],
	[[0, "What's for lunch, {b}?"], [1, "*The cafe has pancakes today!"], [0, "*Let's go!"]],
	[[0, "Do you ever feel like someone is watching us?"], [1, "...yes. All the time."], [0, "Creepy."]],
	[[0, "*{b}! Long time no see!"], [1, "*{a}! You look great!"], [0, "*Thanks! You too!"]],
	[[0, "Who keeps knocking over the bowling pins?"], [1, "Not me!"], [0, "Hmm..."]],
]
const BIG_CHATS := [
	[[0, "I AM LIAM DE GARGANTUAN."], [1, "Hi Liam..."], [0, "*WOULD YOU LIKE A HUG?"], [1, "No thanks!"]],
	[[0, "*{b}. YOU ARE MY FRIEND."], [1, "*Aww, thanks Liam!"]],
	[[1, "Wow Liam, you're so big!"], [0, "*I EAT MY VEGETABLES."]],
]
## Reactions when someone nearby gets hurt / dies: {v} is the victim's name.
const HURT_REACTIONS := ["{v}! Are you okay?!", "Hey! Leave {v} alone!", "AAH!", "What was that?!", "Run!", "Call the police!"]
const DEATH_REACTIONS := ["NOOO! {v}!", "They got {v}!", "{v}!!!", "Somebody help!", "RUN!", "Oh no oh no oh no"]
const FRIEND_HELP := ["I've got you, {v}!", "Hang in there {v}!", "Are you hurt?!"]


## Every so often, two people standing or walking close together start a chat.
func _find_conversations() -> void:
	for a: Dictionary in _walkers:
		if not _can_chat(a):
			continue
		for b: Dictionary in _walkers:
			if is_same(b, a) or not _can_chat(b):
				continue
			var da: Ragdoll = a.doll
			var db: Ragdoll = b.doll
			if da.get_hip_position().distance_to(db.get_hip_position()) < 2.6 and randf() < 0.5:
				_start_conversation(a, b)
				return


func _can_chat(walker: Dictionary) -> bool:
	var doll: Ragdoll = walker.doll
	return is_instance_valid(doll) and doll.alive and walker.conv == null and walker.help == null \
			and walker.attack == null and walker.defend == null \
			and float(walker.flee) <= 0.0 and float(walker.talked) <= 0.0 and walker.leader == null


func _start_conversation(a: Dictionary, b: Dictionary) -> void:
	var da: Ragdoll = a.doll
	var db: Ragdoll = b.doll
	var bank: Array = CHATS
	if da.display_name == Ragdoll.BIG_NAME:
		bank = BIG_CHATS
	elif db.display_name == Ragdoll.BIG_NAME:
		# Let Liam lead.
		var swap := a
		a = b
		b = swap
		bank = BIG_CHATS
	var music := get_tree().current_scene.get_node_or_null("LobbyMusic") if get_tree().current_scene else null
	var song: String = music.call("get_track_title") if music else "this song"
	var lines: Array = []
	for entry: Array in bank.pick_random():
		var text := String(entry[1]).format({"a": (a.doll as Ragdoll).display_name, "b": (b.doll as Ragdoll).display_name, "song": song})
		lines.append([entry[0], text])
	var conv := {"a": a, "b": b, "lines": lines, "index": 0, "timer": 0.4}
	a.conv = conv
	b.conv = conv
	for w: Dictionary in [a, b]:
		(w.doll as Ragdoll).stop_walking()
		w.path = []


func _update_conversation(walker: Dictionary, delta: float) -> void:
	var conv: Dictionary = walker.conv
	var a: Dictionary = conv.a
	var b: Dictionary = conv.b
	var da: Ragdoll = a.doll
	var db: Ragdoll = b.doll
	if not is_instance_valid(da) or not is_instance_valid(db) or not da.alive or not db.alive \
			or da.get_hip_position().distance_to(db.get_hip_position()) > 4.0:
		_end_conversation(conv, false)
		return
	# Face each other (both turn every tick).
	(walker.doll as Ragdoll).turn_to(((b.doll if is_same(walker, a) else a.doll) as Ragdoll).get_hip_position())
	if not is_same(walker, a):
		return
	conv.timer = float(conv.timer) - delta
	if float(conv.timer) > 0.0:
		return
	var index: int = conv.index
	var lines: Array = conv.lines
	if index >= lines.size():
		_end_conversation(conv, true)
		return
	var line: Array = lines[index]
	var speaker: Ragdoll = da if int(line[0]) == 0 else db
	var text: String = line[1]
	if text.begins_with("*"):
		text = text.substr(1)
		speaker.cheer(2.5)
	speaker.say(text, 2.4)
	conv.index = index + 1
	conv.timer = 2.6


func _end_conversation(conv: Dictionary, finished: bool) -> void:
	var a: Dictionary = conv.a
	var b: Dictionary = conv.b
	a.conv = null
	b.conv = null
	a.talked = randf_range(20.0, 40.0)
	b.talked = randf_range(20.0, 40.0)
	a.pause = 0.0
	b.pause = 0.0
	# Often they head off together: the first one leads, the other walks beside them.
	if finished and is_instance_valid(a.doll) and is_instance_valid(b.doll) and randf() < 0.5:
		var hips := (a.doll as Ragdoll).get_hip_position()
		a.path = _route(_nearest_point(Vector2(hips.x, hips.z)), randi() % POINTS.size())
		b.leader = a
		b.path = []


## Walking along with a friend. Returns true while following.
func _update_follow(walker: Dictionary) -> bool:
	var leader: Dictionary = walker.leader
	var leader_doll: Ragdoll = leader.doll
	var doll: Ragdoll = walker.doll
	if not is_instance_valid(leader_doll) or not leader_doll.alive or leader.conv != null or (leader.path as Array).is_empty():
		walker.leader = null
		doll.stop_walking()
		walker.pause = randf_range(1.0, 3.0)
		return true
	var lead := leader_doll.get_hip_position()
	var goal: Vector2 = POINTS[(leader.path as Array)[0]]
	var heading := (Vector3(goal.x, lead.y, goal.y) - lead)
	heading.y = 0.0
	var side := heading.normalized().cross(Vector3.UP) * 0.9 if heading.length() > 0.1 else Vector3.RIGHT * 0.9
	var spot := lead + side
	if doll.get_hip_position().distance_to(spot) > 0.6:
		doll.walk_speed = float(walker.speed) * 1.15
		doll.walk_to(spot)
	else:
		doll.stop_walking()
	return true


# --- Reactions ---

func _on_hurt(victim: Dictionary, damage: float) -> void:
	if victim.conv != null:
		_end_conversation(victim.conv, false)
	_react(victim, damage > 8.0, HURT_REACTIONS, 9.0)
	if (victim.doll as Ragdoll).is_mini():
		_call_for_help(victim)


func _on_died(victim: Dictionary) -> void:
	if victim.conv != null:
		_end_conversation(victim.conv, false)
	_stop_fighting(victim)
	_react(victim, true, DEATH_REACTIONS, 12.0)


## People nearby get scared and shout. Friends (who were chatting or walking with the victim)
## run over to help; everyone else might run away.
func _react(victim: Dictionary, serious: bool, lines: Array, reach: float) -> void:
	var victim_doll: Ragdoll = victim.doll
	if not is_instance_valid(victim_doll):
		return
	var at := victim_doll.get_hip_position()
	var victim_name := victim_doll.display_name
	for w: Dictionary in _walkers:
		if is_same(w, victim):
			continue
		var doll: Ragdoll = w.doll
		# Fighters keep fighting: they don't run off when something nearby gets hit.
		if not is_instance_valid(doll) or not doll.alive or float(w.react) > 0.0 \
				or w.attack != null or w.defend != null:
			continue
		var distance := doll.get_hip_position().distance_to(at)
		if distance > reach:
			continue
		w.react = 2.5
		doll.scare(5.0)
		if w.conv != null:
			_end_conversation(w.conv, false)
		var friend: bool = is_same(w.leader, victim) or is_same(victim.leader, w)
		if friend and victim_doll.alive:
			w.help = {"victim": victim, "time": 8.0, "said": false}
			w.leader = null
			doll.say(String(FRIEND_HELP.pick_random()).format({"v": victim_name}), 2.2)
			continue
		if randf() < 0.6:
			doll.say(String(lines.pick_random()).format({"v": victim_name}), 2.2)
		if serious and randf() < 0.7:
			_flee(w, at)
		else:
			doll.stop_walking()
			doll.turn_to(at)
			w.path = []
			w.pause = randf_range(2.0, 4.0)


## Run to the waypoint furthest from `danger`.
func _flee(walker: Dictionary, danger: Vector3) -> void:
	var doll: Ragdoll = walker.doll
	var hips := doll.get_hip_position()
	var best := 0
	var best_distance := -1.0
	var start := _nearest_point(Vector2(hips.x, hips.z))
	for i in POINTS.size():
		var point: Vector2 = POINTS[i]
		var d := point.distance_to(Vector2(danger.x, danger.z))
		if d > best_distance and point.distance_to(Vector2(hips.x, hips.z)) < 45.0:
			best_distance = d
			best = i
	walker.path = _route(start, best)
	walker.leader = null
	walker.flee = 8.0
	walker.best = INF
	walker.progress_time = 0.0
	doll.walk_speed = float(walker.speed) * 1.8


## A friend runs over to the victim and checks on them. Returns true while helping.
func _update_help(walker: Dictionary, delta: float) -> bool:
	var help: Dictionary = walker.help
	var victim: Dictionary = help.victim
	var doll: Ragdoll = walker.doll
	var victim_doll: Ragdoll = victim.doll
	help.time = float(help.time) - delta
	if not is_instance_valid(victim_doll) or float(help.time) <= 0.0:
		walker.help = null
		return false
	var target := victim_doll.get_hip_position()
	if doll.get_hip_position().distance_to(target) > 1.2:
		doll.walk_speed = float(walker.speed) * 1.6
		doll.walk_to(target)
		return true
	doll.stop_walking()
	doll.turn_to(target)
	if not help.said:
		help.said = true
		if victim_doll.alive:
			doll.say("Can you walk, %s?" % victim_doll.display_name, 2.2)
			victim_doll.say(["I'll live...", "Get me out of here!", "It hurts so much..."].pick_random(), 2.4)
			# Then they leave together, away from here.
			walker.help = null
			doll.walk_speed = float(walker.speed)
			_flee(victim, target + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 5.0)
			walker.leader = victim
		else:
			doll.say("No... %s..." % victim_doll.display_name, 3.0)
	return true


func _clear_all() -> void:
	for walker: Dictionary in _walkers:
		_stop_fighting(walker)
		var doll: Ragdoll = walker.doll
		if is_instance_valid(doll):
			for part in doll.parts:
				if is_instance_valid(part) and part.held_by and is_instance_valid(part.held_by):
					part.held_by.force_release()
			doll.queue_free()
	_walkers.clear()


# --- Fighting ---

## Every so often, a walker close to you gets one chance to attack.
func _roll_attacks() -> void:
	if not is_instance_valid(_player):
		return
	for walker: Dictionary in _walkers:
		var doll: Ragdoll = walker.doll
		if not doll.alive or float(walker.attack_cd) > 0.0 or not _is_free(walker):
			continue
		if _flat_distance(doll.get_hip_position(), _player.global_position) > ATTACK_RANGE:
			continue
		walker.attack_cd = ATTACK_COOLDOWN
		if randf() < ATTACK_CHANCE:
			_start_attack(walker)


## Not in a chat, a group, a fight or running away.
func _is_free(walker: Dictionary) -> bool:
	return walker.conv == null and walker.help == null and walker.attack == null and walker.defend == null \
			and float(walker.flee) <= 0.0


func _start_attack(walker: Dictionary) -> void:
	var doll: Ragdoll = walker.doll
	var weapon := _find_loose_weapon(doll.get_hip_position())
	walker.attack = {"time": ATTACK_TIME, "weapon": weapon, "cool": 0.0, "swing": -1.0, "hit": false}
	walker.path = []
	walker.leader = null
	var lines: Array = ATTACK_LINES
	if weapon is Gun:
		lines = GUN_LINES
	elif weapon is MeleeWeapon:
		lines = MELEE_LINES
	doll.say(String(lines.pick_random()), 2.2)


## Goes for the player: fetches a weapon if one is close, then shoots, swings or punches.
## Returns true while attacking.
func _update_attack(walker: Dictionary, delta: float) -> bool:
	var attack: Dictionary = walker.attack
	var doll: Ragdoll = walker.doll
	attack.time = float(attack.time) - delta
	if not is_instance_valid(_player) or float(attack.time) <= 0.0 \
			or _flat_distance(doll.get_hip_position(), _player.global_position) > ATTACK_GIVE_UP:
		_stop_fighting(walker)
		return false
	var hips := doll.get_hip_position()
	var target := _player.global_position

	# Not holding anything yet: go and pick up the weapon.
	var weapon = attack.weapon
	if walker.armed == null and weapon != null:
		if not is_instance_valid(weapon) or weapon.is_held() or weapon.freeze:
			attack.weapon = null
		elif _flat_distance(weapon.global_position, hips) < 0.9:
			_arm(walker, weapon)
			attack.weapon = null
		else:
			doll.walk_speed = float(walker.speed) * 1.4
			doll.walk_to(Vector3(weapon.global_position.x, hips.y, weapon.global_position.z))
			return true

	# No weapon (the player took it, or it was knocked out of the hand): fists from here on.
	var armed: Grabbable = walker.armed
	var gun := armed as Gun
	var reach := GUN_RANGE if gun else STRIKE_RANGE
	var chest := _chest_point(_player)
	# While attacking, the arm points at the player: a gun is aimed, a blade or fist is raised.
	doll.aim_arm(chest)
	if _flat_distance(hips, target) > reach:
		doll.walk_speed = float(walker.speed) * 1.3
		doll.walk_to(Vector3(target.x, hips.y, target.z))
		return true

	doll.stop_walking()
	doll.turn_to(target)
	if gun:
		attack.cool = float(attack.cool) - delta
		if float(attack.cool) <= 0.0 and _on_target(gun, chest):
			attack.cool = GUN_INTERVAL
			_shoot(gun, doll, chest)
		return true
	var source: Node3D = armed if armed else doll
	_strike_step(walker, attack, _player, MELEE_DAMAGE if armed else PUNCH_DAMAGE, source, armed is MeleeWeapon, delta)
	return true


## One punch or blade swing at `target`. The arm winds up, then sweeps through the target, and the
## blow only lands if the blade tip or fist actually passes through it. `state` holds cool, swing, hit.
func _strike_step(walker: Dictionary, state: Dictionary, target: Node3D, damage: float, source: Node3D,
		slash: bool, delta: float) -> void:
	var doll: Ragdoll = walker.doll
	var chest := _chest_point(target)
	if float(state.swing) < 0.0:
		# Winding up, or waiting between swings.
		state.cool = float(state.cool) - delta
		doll.aim_arm(chest, SLASH_FROM if slash else 0.0)
		if float(state.cool) > 0.0:
			return
		state.swing = 0.0
		state.hit = false
	state.swing = float(state.swing) + delta
	var progress := clampf(float(state.swing) / (SLASH_TIME if slash else PUNCH_TIME), 0.0, 1.0)
	doll.aim_arm(chest, lerpf(SLASH_FROM, SLASH_TO, progress) if slash else 0.0)
	if not bool(state.hit) and progress >= 0.25:
		var hand := doll.get_hand_transform()
		var tip := hand.origin - hand.basis.z * (BLADE_REACH if slash else PUNCH_REACH)
		if tip.distance_to(chest) < HIT_RADIUS:
			state.hit = true
			_land_blow(target, damage, source)
	if progress >= 1.0:
		state.swing = -1.0
		state.cool = STRIKE_INTERVAL


## Whether the gun's muzzle is pointing at `aim`.
func _on_target(gun: Gun, aim: Vector3) -> bool:
	var muzzle := gun.muzzle.global_position
	var forward := -gun.muzzle.global_basis.z.normalized()
	return forward.dot((aim - muzzle).normalized()) > AIM_TOLERANCE


## Where a blow to this lands: the chest of a ragdoll, or the upper body of anything else.
func _chest_point(node: Node3D) -> Vector3:
	if node is Ragdoll:
		var doll := node as Ragdoll
		return doll.get_hip_position() + Vector3.UP * 0.5 * doll.size_scale
	return node.global_position + Vector3.UP * 1.1


## A mini that was hurt calls for help: each nearby mini joins in, most of the time.
func _call_for_help(victim: Dictionary) -> void:
	var victim_doll: Ragdoll = victim.doll
	var attacker := _culprit(victim_doll.last_attacker)
	if float(victim.call_cd) > 0.0 or attacker == null or attacker == victim_doll:
		return
	victim.call_cd = MINI_CALL_COOLDOWN
	var at := victim_doll.get_hip_position()
	for w: Dictionary in _walkers:
		if is_same(w, victim) or w.defend != null or w.conv != null or w.help != null:
			continue
		var doll: Ragdoll = w.doll
		if not is_instance_valid(doll) or not doll.alive or not doll.is_mini():
			continue
		if doll.get_hip_position().distance_to(at) > MINI_HELP_RANGE or randf() >= MINI_HELP_CHANCE:
			continue
		_stop_fighting(w)
		w.flee = 0.0
		w.defend = {"target": attacker, "time": MINI_HELP_TIME, "cool": 0.0, "swing": -1.0, "hit": false}
		doll.walk_speed = float(w.speed)
		doll.say(String(MINI_HELP_LINES.pick_random()), 2.2)


## Who a hit is blamed on. A gun or blade counts as whoever holds it (the player, or the walker
## that picked it up). Only things that can take a punch are returned, otherwise null.
func _culprit(source: Node) -> Node3D:
	if not is_instance_valid(source):
		return null
	var who: Node = source
	if source is VRHand:
		who = _player
	elif source is Grabbable:
		who = null
		var weapon := source as Grabbable
		if weapon.has_meta("wielder"):
			who = weapon.get_meta("wielder")
		elif is_instance_valid(weapon.held_by):
			who = _player
	if not is_instance_valid(who):
		return null
	if who is Ragdoll or who is XRPlayer or who.has_method("take_damage"):
		return who as Node3D
	return null


## Runs at whoever hurt a mini and punches them. Returns true while helping.
func _update_defend(walker: Dictionary, delta: float) -> bool:
	var defend: Dictionary = walker.defend
	var doll: Ragdoll = walker.doll
	var target = defend.target
	defend.time = float(defend.time) - delta
	if not is_instance_valid(target) or float(defend.time) <= 0.0 or _is_down(target):
		_stop_fighting(walker)
		return false
	var goal := _body_point(target)
	var hips := doll.get_hip_position()
	if _flat_distance(hips, goal) > STRIKE_RANGE:
		doll.walk_speed = float(walker.speed) * 1.6
		doll.walk_to(Vector3(goal.x, hips.y, goal.z))
		return true
	doll.stop_walking()
	doll.turn_to(goal)
	_strike_step(walker, defend, target, PUNCH_DAMAGE, doll, false, delta)
	return true


## Ends any attack or defence and lets go of the weapon.
func _stop_fighting(walker: Dictionary) -> void:
	_drop_weapon(walker)
	walker.attack = null
	walker.defend = null
	walker.path = []
	var doll: Ragdoll = walker.doll
	if is_instance_valid(doll):
		doll.walk_speed = float(walker.speed)
		doll.stop_walking()
		doll.stop_aiming()


func _is_down(target: Node3D) -> bool:
	if target is Ragdoll:
		return not (target as Ragdoll).alive
	if target is XRPlayer:
		return (target as XRPlayer).health <= 0.0
	return target.get("dead") == true


## Where a fighter should walk to: hips for ragdolls, the feet for anything else.
func _body_point(node: Node3D) -> Vector3:
	if node is Ragdoll:
		return (node as Ragdoll).get_hip_position()
	return node.global_position


## Hurts whatever it is: ragdolls take it on the chest, anything else takes a plain hit.
func _land_blow(target: Node3D, damage: float, source: Node3D) -> void:
	if target is Ragdoll:
		(target as Ragdoll).take_blow(damage, source)
	elif target.has_method("take_damage"):
		var at := target.global_position + Vector3(0, 1.2, 0)
		target.call("take_damage", damage, at, (at - source.global_position).normalized(), 4.0, source)


## Fires the gun from the walker's hand. Pellets from its muzzle, aimed at the player.
func _shoot(gun: Gun, doll: Ragdoll, aim: Vector3) -> void:
	var from := gun.muzzle.global_position
	var direction := (aim - from).normalized()
	direction = (direction + Vector3(randf_range(-0.03, 0.03), randf_range(-0.03, 0.03), randf_range(-0.03, 0.03))).normalized()
	# The gun can't shoot itself or the walker's own body.
	var exclude: Array[RID] = [gun.get_rid()]
	for part in doll.parts:
		exclude.append(part.get_rid())
	Ballistics.fire(doll, from, direction, {"speed": 400.0, "drag": 0.0025, "damage": GUN_DAMAGE, "force": 3.0,
			"mask": 1 | 2 | 4 | 8 | 128, "exclude": exclude, "source": gun, "color": Color(1.0, 0.35, 0.2), "sound": false})
	Sfx.play_at_position(gun, from, Sfx.gunshot(gun.sound), -6.0, 0.06)
	get_tree().call_group("noise_listener", "on_gunshot", gun, from, 0.0)


## Nearest loose gun or blade within reach (on the floor or a table, not held or holstered).
func _find_loose_weapon(from: Vector3) -> Grabbable:
	var shape := SphereShape3D.new()
	shape.radius = WEAPON_SEARCH_RANGE
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.collision_mask = 4
	var best: Grabbable = null
	var best_distance := INF
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(query, 32):
		var item := hit.collider as Grabbable
		if item == null or not (item is Gun or item is MeleeWeapon):
			continue
		if item.freeze or item.is_held() or item.holstered_in != null:
			continue
		var distance := _flat_distance(item.global_position, from)
		if distance < best_distance:
			best = item
			best_distance = distance
	return best


## Holds the weapon in front of the walker's chest (it follows the walker every physics frame).
func _arm(walker: Dictionary, weapon: Grabbable) -> void:
	walker.armed = weapon
	walker.disarm = 0.0
	weapon.set_meta("wielder", walker.doll)
	weapon.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	weapon.freeze = true
	# Every bullet that hits the weapon counts towards knocking it out of the hand.
	var on_shot := func(_hit_position: Vector3, _direction: Vector3, _force: float) -> void: _count_disarm_hit(walker)
	weapon.shot.connect(on_shot)
	walker.shot_cb = on_shot
	(walker.doll as Ragdoll).walk_speed = float(walker.speed)
	_carry_weapon(walker)


## A hit on the weapon or its arm. Enough of them and the walker drops the weapon.
func _count_disarm_hit(walker: Dictionary) -> void:
	if walker.armed == null:
		return
	walker.disarm = float(walker.disarm) + 1.0
	if float(walker.disarm) < DISARM_HITS:
		return
	(walker.doll as Ragdoll).say(String(DISARM_LINES.pick_random()), 2.2)
	_drop_weapon(walker)


func _carry_weapon(walker: Dictionary) -> void:
	var weapon = walker.armed
	if weapon == null:
		return
	# Gone, grabbed by the player, or unfrozen by something else (a gravity gun): not the walker's any more.
	if not is_instance_valid(weapon) or weapon.is_held() or not weapon.freeze:
		_drop_weapon(walker)
		return
	# In the right fist: the arm carries it and points it wherever the arm is aimed.
	var doll: Ragdoll = walker.doll
	weapon.global_transform = doll.get_hand_transform()


## Lets go of the weapon, so it falls where it is (unless the player already grabbed it).
func _drop_weapon(walker: Dictionary) -> void:
	var weapon = walker.armed
	walker.armed = null
	if is_instance_valid(weapon):
		if walker.shot_cb != null and weapon.shot.is_connected(walker.shot_cb):
			weapon.shot.disconnect(walker.shot_cb)
		weapon.remove_meta("wielder")
		if not weapon.is_held():
			weapon.freeze = false
			weapon.sleeping = false
	walker.shot_cb = null


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _nearest_point(where: Vector2) -> int:
	var best := 0
	var best_distance := INF
	for i in POINTS.size():
		var d := where.distance_to(POINTS[i])
		if d < best_distance:
			best_distance = d
			best = i
	return best


## Shortest hop path (breadth-first) between two waypoints, not including the start.
func _route(from: int, to: int) -> Array:
	if from == to:
		return [to]
	var came_from := {from: -1}
	var queue := [from]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		if current == to:
			break
		for next: int in _neighbours[current]:
			if not came_from.has(next):
				came_from[next] = current
				queue.append(next)
	if not came_from.has(to):
		return []
	var path := []
	var step := to
	while step != from:
		path.push_front(step)
		step = came_from[step]
	return path


func _player_on_main_map() -> bool:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as XRPlayer
	if not is_instance_valid(_player) or _player.seat != null:
		return false
	var where := _player.global_position
	var in_lobby := absf(where.x) <= 21.0 and absf(where.z) <= 21.0
	var in_building := where.x >= -64.0 and where.x <= -19.0 and absf(where.z) <= 17.0
	var in_courtyard := where.x >= -57.0 and where.x <= 37.0 and where.z >= 18.0 and where.z <= 122.0
	if not in_lobby and not in_building and not in_courtyard:
		return false
	for group: String in ACTIVITY_GROUPS:
		for mode in get_tree().get_nodes_in_group(group):
			if mode.get("active") == true:
				return false
	return true
