extends State

@export var sprite: Sprite2D

func enter():
	state_machine.animator.play_anim(&"died")
	Utils.flash(sprite)
	_cleanup_corpse()

## O corpo continua visível (animação de morte), mas deixa de ser alvo e
## obstáculo: sai do grupo "enemies" (ninguém mira/ataca um morto), para
## de colidir com quem passa e a hurtbox/awareness desligam.
func _cleanup_corpse() -> void:
	if owner == null:
		return
	owner.remove_from_group(&"enemies")
	if owner is CollisionObject2D:
		owner.set_deferred("collision_layer", 0)
		owner.set_deferred("collision_mask", 0)
	for area_name in ["Hurtbox", "AwarenessRange"]:
		var area := owner.get_node_or_null(area_name) as Area2D
		if area:
			area.set_deferred("monitoring", false)
			area.set_deferred("monitorable", false)

func physics_process(_delta: float):
	if owner is CharacterBody2D:
		owner.velocity = state_machine.movcp.get_velocity(Vector2.ZERO)
		owner.move_and_slide()
