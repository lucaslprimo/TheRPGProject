class_name HealthComponent extends Node

@export var max_hp = 100
var current_hp = max_hp
var alive = true

## Regeneração fora de combate: depois de `regen_delay` segundos sem tomar
## dano, recupera `regen_per_second` de HP por segundo. Desligada por padrão
## (inimigos não regeneram); o modo idle liga no herói para a decisão de
## recuar/recuperar fazer sentido.
@export var regen_enabled: bool = false
@export var regen_delay: float = 4.0
@export var regen_per_second: float = 6.0

## Piso de resgate: se > 0, um dano que derrubaria o HP para <= piso é
## limitado ao piso e emite `rescue_requested` em vez de matar. É assim que
## o mago teleporta o aventureiro de volta antes da morte (modo idle).
@export var rescue_floor_hp: int = 0

var _time_since_damage: float = 999.0
var _regen_accumulator: float = 0.0

signal hp_changed(old_value,new_value)
signal hurt(value)
signal healed(value)
signal died()
signal rescue_requested()

func _ready() -> void:
	current_hp = max_hp

func _process(delta: float) -> void:
	_time_since_damage += delta
	if not regen_enabled or not alive:
		return
	if current_hp >= max_hp or _time_since_damage < regen_delay:
		return
	_regen_accumulator += regen_per_second * delta
	if _regen_accumulator >= 1.0:
		var amount := int(_regen_accumulator)
		_regen_accumulator -= amount
		apply_heal(amount)

func hp_ratio() -> float:
	if max_hp <= 0:
		return 0.0
	return clampf(float(current_hp) / float(max_hp), 0.0, 1.0)

func apply_damage(damage:int):
	if not alive:
		return
	var old_hp = current_hp
	current_hp -= damage
	_time_since_damage = 0.0
	_regen_accumulator = 0.0

	if rescue_floor_hp > 0 and current_hp <= rescue_floor_hp:
		current_hp = rescue_floor_hp
		hp_changed.emit(old_hp, current_hp)
		hurt.emit(damage)
		rescue_requested.emit()
		return

	if current_hp <= 0:
		current_hp = 0
		alive = false
		died.emit()

	hp_changed.emit(old_hp,current_hp)
	hurt.emit(damage)

func apply_heal(healing:int):
	if not alive or healing <= 0:
		return
	var old_hp = current_hp
	current_hp = mini(current_hp + healing, max_hp)
	if current_hp == old_hp:
		return
	hp_changed.emit(old_hp,current_hp)
	healed.emit(current_hp - old_hp)
