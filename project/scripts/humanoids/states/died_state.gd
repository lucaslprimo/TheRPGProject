class_name DiedState
extends State

## Morte: corpo visível com animação, mas fora de combate (sem grupo,
## colisão ou hurtbox). Corpo de INIMIGO some com fade out depois de
## alguns segundos (playtest 28/12/2026: depois de algumas waves o
## mapa ficava confuso de corpos). Flecha grudada é filha do corpo,
## então some junto. O corpo do player (modo manual) fica, como antes.
## O ExpeditionManager também chama begin_fade() no fim da wave para
## limpar todos os corpos restantes antes da próxima onda.

@export var sprite: Sprite2D
## Tempo que o corpo fica no mapa antes de começar o fade.
@export var corpse_linger_seconds: float = 6.0
## Duração do fade out até sumir de vez.
@export var corpse_fade_seconds: float = 1.0

var _is_enemy_corpse: bool = false
var _corpse_age: float = 0.0
var _fading: bool = false
var _fade_left: float = 0.0
var _fade_total: float = 1.0

func enter():
	state_machine.animator.play_anim(&"died")
	Utils.flash(sprite)
	# Grupo ainda presente aqui: é assim que sabemos que é inimigo
	# (o cleanup abaixo tira do grupo para ninguém mirar no corpo).
	_is_enemy_corpse = owner != null and owner.is_in_group(&"enemies")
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

## Começa o fade agora (fim da wave / limpeza do andar), com a
## duração pedida. Idempotente: chamar de novo não reinicia o fade.
func begin_fade(duration: float = -1.0) -> void:
	if _fading or owner == null:
		return
	_fading = true
	_fade_total = maxf(0.05, corpse_fade_seconds if duration < 0.0 \
		else duration)
	_fade_left = _fade_total

func physics_process(delta: float):
	if owner is CharacterBody2D:
		owner.velocity = state_machine.movcp.get_velocity(Vector2.ZERO)
		owner.move_and_slide()
	if not _is_enemy_corpse or owner == null:
		return
	if not _fading:
		_corpse_age += delta
		if _corpse_age >= corpse_linger_seconds:
			begin_fade()
		return
	_fade_left -= delta
	if owner is CanvasItem:
		var item := owner as CanvasItem
		var c := item.modulate
		c.a = clampf(_fade_left / _fade_total, 0.0, 1.0)
		item.modulate = c
	if _fade_left <= 0.0:
		owner.queue_free()
