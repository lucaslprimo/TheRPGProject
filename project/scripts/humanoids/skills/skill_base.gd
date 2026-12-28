class_name SkillBase
extends Node2D

## Tempo (segundos) ate a skill poder ser usada de novo, contado a partir
## do momento em que ela e disparada. Ajustavel no editor por skill.
@export var cooldown: float = 1.0

var can_use: bool = true
var cooldown_timer: Timer

var direction: Vector2 = Vector2.ZERO
var target_pos: Vector2 = Vector2.ZERO

var anim_ctrl: AnimController
var input_handler: InputHandler

signal finished

func _ready():
	cooldown_timer = Timer.new()
	add_child(cooldown_timer)
	cooldown_timer.timeout.connect(_on_cooldown_timeout)
	cooldown_timer.one_shot = true

func _on_cooldown_timeout():
	can_use = true

func is_ready() -> bool:
	return can_use

## Direcao de uso com fallback, para a skill nunca "andar" para lugar nenhum
## quando o mouse esta exatamente sobre o personagem.
func get_use_direction() -> Vector2:
	if direction.length_squared() < 0.01:
		return Vector2.DOWN
	return direction.normalized()

## Marca a skill como usada e inicia o cooldown.
## Retorna false (sem fazer nada) se ela ainda estiver em cooldown;
## quem chama e responsavel por emitir `finished` nesse caso.
func use() -> bool:
	if not can_use:
		return false
	can_use = false
	cooldown_timer.wait_time = maxf(cooldown, 0.01)
	cooldown_timer.start()
	return true
