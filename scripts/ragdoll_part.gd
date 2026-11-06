class_name RagdollPart
extends Grabbable
## One body part of a Ragdoll. Passes hits on to the ragdoll, which decides what they do
## (wounds, bleeding, knockdown, headshots).

## "head", "chest", "pelvis", "arm", "forearm", "thigh" or "shin".
var region := "chest"
var ragdoll: Ragdoll


## Bullets, blades, swings and explosions all arrive here (see Ballistics, MeleeWeapon, Explosion).
func take_damage(amount: float, hit_position := Vector3.ZERO, direction := Vector3.ZERO, force := 0.0,
		source: Node3D = null) -> void:
	shot.emit(hit_position, direction, force)
	if not freeze and direction != Vector3.ZERO:
		apply_impulse(direction * force, hit_position - global_position)
	if is_instance_valid(ragdoll):
		ragdoll.on_part_hit(self, amount, hit_position, direction, force, source)


## Things without damage (a thrown item, an old-style hit) only push.
func on_bullet_hit(hit_position: Vector3, direction: Vector3, force: float) -> void:
	take_damage(0.0, hit_position, direction, force, null)
