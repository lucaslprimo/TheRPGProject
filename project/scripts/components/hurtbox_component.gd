class_name Hurtbox
extends Area2D

@export var healthcp:HealthComponent
@export var knockcp:KnockbackComponent
@export var particles_fab:PackedScene

func take_damage(_damage:int, _push_force:float, _source_position:Vector2):
	# Sem efeito, sem popup/sangue: alvo ja morto (ex.: segundo
	# acerto no mesmo frame) nao gera numero subindo (playtest
	# 28/12/2026: segundo numero junto sem dano aplicado).
	if not healthcp.alive:
		return
	var old_hp: int = healthcp.current_hp
	healthcp.apply_damage(_damage)
	var actual_damage: int = old_hp - healthcp.current_hp
	if actual_damage <= 0:
		return
	var direction:Vector2 = owner.global_position - _source_position
	knockcp.apply_force(direction.normalized(), _push_force)
	
	instantiate_blood(_damage, _source_position)
	
	# Popup mostra o dano realmente aplicado (piso de resgate e
	# overkill limitam), um por efeito aplicado.
	PopupText.show(str(actual_damage), PopupText.InfoType.DAMAGE, owner.global_position)
	
	CameraShake.wiggle(float(_damage)/100)
	
func instantiate_blood(_amount:int, _hit_source_pos:Vector2):
	var direction_from_source = (owner.global_position - _hit_source_pos).normalized()
	
	var blood:BloodParticles = particles_fab.instantiate()
	blood.particles.amount = _amount
	blood.particles.direction = direction_from_source
	blood.global_position = owner.global_position
	get_tree().root.add_child(blood)
	blood.particles.emitting = true

func take_heal(_healing:int):
	var old_hp = healthcp.current_hp
	healthcp.apply_heal(_healing)
	var healed_amount = healthcp.current_hp - old_hp
	if healed_amount > 0:
		PopupText.show("+" + str(healed_amount), PopupText.InfoType.HEAL, owner.global_position)
