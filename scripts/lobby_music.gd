extends Node
## Lobby music: a small playlist that plays while you're in the lobby, the room wing or the
## courtyard, and fades out during activities and while seated (cars, plane).
## Each track loops a few times, then crossfades into the next one.
## The jukebox in the lounge calls next_track() and toggle_pause().

signal track_changed(title: String)

const TRACKS := [
	{"title": "Lobby Lounge", "path": "res://audio/lobby_ambient.wav"},
	{"title": "Courtyard Stroll", "path": "res://audio/lobby_courtyard.wav"},
	{"title": "Night Radio", "path": "res://audio/lobby_night.wav"},
	# Made by tools/compose_songs.py.
	{"title": "Sunny Plaza", "path": "res://audio/song_sunny_plaza.wav"},
	{"title": "Neon Arcade", "path": "res://audio/song_neon_arcade.wav"},
	{"title": "Rainy Window", "path": "res://audio/song_rainy_window.wav"},
	{"title": "Funky Garage", "path": "res://audio/song_funky_garage.wav"},
	{"title": "Campfire Waltz", "path": "res://audio/song_campfire_waltz.wav"},
]
## How many times a track loops before the next one starts.
const LOOPS_PER_TRACK := 3
const CROSSFADE_TIME := 3.0
const AREA_FADE_TIME := 2.0
const ACTIVITY_GROUPS := [
	"survival", "city_mode", "plank_mode", "marksman_range", "sniper_range",
	"car_mode", "bank_chase", "fortress_defense", "flight_mode",
]

var paused := false

var _player: XRPlayer
var _streams: Array[AudioStream] = []
var _decks: Array[AudioStreamPlayer] = []
var _deck_gain: Array[float] = [0.0, 0.0]
var _live_deck := 0
var _track := 0
var _loops := 0
var _last_position := 0.0
var _level := 0.5
var _area_gain := 0.0
var _in_area := false
var _area_check := 0.0


func _ready() -> void:
	var bus := "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	for entry: Dictionary in TRACKS:
		var stream := load(String(entry.path)) as AudioStream
		if stream is AudioStreamWAV:
			var wav := stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * wav.mix_rate))
		if stream == null:
			push_error("LobbyMusic could not load %s." % entry.path)
		_streams.append(stream)
	for i in 2:
		var deck := AudioStreamPlayer.new()
		deck.name = "MusicDeck%d" % i
		deck.bus = bus
		deck.volume_db = -80.0
		add_child(deck)
		_decks.append(deck)
	_start_track(0, _live_deck)


func _process(delta: float) -> void:
	if _decks.is_empty():
		return
	_area_check -= delta
	if _area_check <= 0.0:
		_area_check = 0.25
		_in_area = _is_in_lobby()
	var area_target := 1.0 if _in_area and not paused else 0.0
	_area_gain = move_toward(_area_gain, area_target, delta / AREA_FADE_TIME)

	# Count loops of the live track; after a few, crossfade to the next one.
	var live := _decks[_live_deck]
	if live.playing:
		var position := live.get_playback_position()
		if position + 1.0 < _last_position:
			_loops += 1
			if _loops >= LOOPS_PER_TRACK:
				next_track()
		_last_position = position

	for i in _decks.size():
		var target := 1.0 if i == _live_deck else 0.0
		_deck_gain[i] = move_toward(_deck_gain[i], target, delta / CROSSFADE_TIME)
		var gain := _deck_gain[i] * _area_gain * _level
		var deck := _decks[i]
		deck.volume_db = linear_to_db(gain) - 4.0 if gain > 0.0005 else -80.0
		if i != _live_deck and _deck_gain[i] <= 0.0 and deck.playing:
			deck.stop()
		# Don't burn CPU on a silent player; resume where it was when you come back.
		deck.stream_paused = gain <= 0.0005 and i == _live_deck and _area_gain <= 0.0


func set_music_level(level: int) -> void:
	_level = float(clampi(level, 0, 10)) / 10.0


func next_track() -> void:
	if _decks.is_empty():
		return
	var next_deck := 1 - _live_deck
	_start_track((_track + 1) % TRACKS.size(), next_deck)


func toggle_pause() -> void:
	paused = not paused


func get_track_title() -> String:
	return String(TRACKS[_track].title)


func _start_track(index: int, deck_index: int) -> void:
	_track = index
	_loops = 0
	_last_position = 0.0
	var deck := _decks[deck_index]
	deck.stream = _streams[index]
	deck.stream_paused = false
	if deck.stream:
		deck.play()
	_live_deck = deck_index
	track_changed.emit(get_track_title())


func _is_in_lobby() -> bool:
	# The player joins its group in its own _ready, which runs after ours, so look it up late.
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as XRPlayer
	if not is_instance_valid(_player) or _player.seat != null:
		return false
	var where := _player.global_position
	var in_lobby := absf(where.x) <= 21.0 and absf(where.z) <= 21.0
	var in_room_wing := where.x >= -64.0 and where.x <= -19.0 and absf(where.z) <= 17.0
	var in_courtyard := where.x >= -57.0 and where.x <= 37.0 and where.z >= 18.0 and where.z <= 122.0
	if not in_lobby and not in_room_wing and not in_courtyard:
		return false
	for group: String in ACTIVITY_GROUPS:
		for mode in get_tree().get_nodes_in_group(group):
			if mode.get("active") == true:
				return false
	return true
