class_name AnimController
extends Node

signal attack_animation_finished()
signal animation_finished()

## direction = para onde o sprite olha; ZERO = direção de movimento
## do controlador (andar/parado). Ataque passa a direção da mira.
func play_anim(_name: StringName, direction: Vector2 = Vector2.ZERO):
	pass
	
func play_attack_anim(_name: StringName):
	pass
	
func play_ranged_attack_anim(_name: StringName, _aiming:bool = false):
	pass

func reset():
	pass
