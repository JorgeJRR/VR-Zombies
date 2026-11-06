class_name Cartridge
extends Grabbable
## A single round (9mm, rifle calibers, 12 gauge or a musket ball), or an empty casing when spent.
## Push it into an open revolver chamber, a shotgun loading port, an open break-action barrel
## or the top of a matching magazine to load it.

const SPENT_LIFETIME := 20.0
const MAX_SPENT := 40

## Which guns / magazines it fits: "9mm", "556", "762", "12ga" or "musket".
@export var caliber := "9mm"
## Distance from the centre to the front tip (used when pushing it into chambers).
@export var tip_offset := 0.014
## Colour of the casing after it's fired.
@export var spent_color := Color(0.55, 0.42, 0.2)
## Shells make a plastic thud when they land instead of a brass clink.
@export var plastic := false
## Empty casing (already fired).
@export var spent := false:
	set(value):
		spent = value
		_update_look()

static var _spent_casings: Array = []
static var _spent_materials: Dictionary = {}

var _age := 0.0
var _clinks := 0


func _ready() -> void:
	super._ready()
	_update_look()
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)
	if spent:
		_spent_casings.append(self)
		while _spent_casings.size() > MAX_SPENT:
			var old: Variant = _spent_casings.pop_front()
			if is_instance_valid(old) and not (old as Cartridge).is_held():
				(old as Cartridge).queue_free()


## The point of the bullet (or the mouth of an empty casing).
func get_tip_position() -> Vector3:
	return to_global(Vector3(0, 0, -tip_offset))


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if held_by != null:
		for receiver in get_tree().get_nodes_in_group("cartridge_receiver"):
			if receiver.call("try_accept_cartridge", self):
				return
	elif spent and holstered_in == null:
		_age += delta
		if _age > SPENT_LIFETIME:
			queue_free()


func _on_body_entered(_body: Node) -> void:
	if is_held() or _clinks >= 4 or linear_velocity.length() < 0.6:
		return
	_clinks += 1
	var volume := -14.0 + minf(linear_velocity.length(), 4.0) * 2.0
	Sfx.play_at(self, Sfx.shell_drop() if plastic else Sfx.casing_clink(), volume, 0.12)


func _update_look() -> void:
	if not is_node_ready():
		return
	$Bullet.visible = not spent
	if spent:
		var key := spent_color.to_html()
		if not _spent_materials.has(key):
			var material := StandardMaterial3D.new()
			material.albedo_color = spent_color
			material.metallic = 0.0 if plastic else 0.7
			material.roughness = 0.5
			_spent_materials[key] = material
		$Case.material_override = _spent_materials[key]
	else:
		$Case.material_override = null
