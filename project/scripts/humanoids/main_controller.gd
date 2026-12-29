class_name MainController
extends Node

const UNARMED_NAME := "unarmed"

@export var player_ui: PlayerUI:
	set(value):
		player_ui = value

@export var equipment_ctrl: EquipmentController
@export var hpcp: HealthComponent
@export var atkcp: AttackingComponent
@export var rangedcp: ShootingComponent
@export var collectorcp: CollectorComponent
@export var item_drop_template: PackedScene

@export var starting_weapon_primary: WeaponData
@export var starting_weapon_secondary: WeaponData

## Controlador que produz as intenções deste personagem (teclado no modo
## manual, HeroBrain no modo idle, rede no futuro). Ver InputHandler.
@export var controller: InputHandler


func _ready() -> void:
	equipment_ctrl.set_starting_weapons(starting_weapon_primary, starting_weapon_secondary)
	_equip_weapon(starting_weapon_primary)
	
	collectorcp.allow_pickup.connect(_on_allow_pickup)
	collectorcp.deny_pickup.connect(_on_deny_pickup)
	
	hpcp.hp_changed.connect(_on_health_changed)

	if controller:
		controller.interact.connect(_on_interact)
		controller.swap_weapons.connect(_on_swap_weapons)
	
	if player_ui:
		player_ui.setup_hp(hpcp.max_hp)
		player_ui.update_primary_slot(starting_weapon_primary)
		player_ui.update_primary_slot(starting_weapon_secondary)
	
func _needs_swaping():
	return equipment_ctrl.get_selected_weapon().name != UNARMED_NAME and equipment_ctrl.get_unselected_weapon().name == UNARMED_NAME
	
func _equip_weapon(_weapon: WeaponData):
	if _needs_swaping():
		equipment_ctrl.swap_weapon()
		if player_ui:
			player_ui.swap_slots()
	elif equipment_ctrl.get_selected_weapon() != _weapon:
		_drop_weapon(equipment_ctrl.get_selected_weapon())
	
	equipment_ctrl.equip_new_weapon(_weapon)
	
	match _weapon.range_type:
		WeaponData.RangeType.MELEE:
			atkcp.damage = _weapon.damage
			atkcp.knockback_force = _weapon.knockback_force
		WeaponData.RangeType.RANGED:
			rangedcp.damage = _weapon.damage
			rangedcp.knockback_force = _weapon.knockback_force
			rangedcp.healing = _weapon.weapon_type == WeaponData.WeaponType.HEALING_ROD
			if _weapon.projectile_scene:
				rangedcp.projectile = _weapon.projectile_scene
			rangedcp.fx_texture = _weapon.projectile_fx_texture
			rangedcp.fx_color = _weapon.projectile_fx_color
			rangedcp.fx_frames = _weapon.projectile_fx_frames
			rangedcp.aoe_radius = _weapon.projectile_aoe_radius
			rangedcp.aoe_damage_ratio = _weapon.projectile_aoe_damage_ratio
			rangedcp.projectile_scale = _weapon.projectile_scale
	
	if player_ui:
		player_ui.update_primary_slot(_weapon)
		
func _drop_weapon(_weapon: WeaponData):
	if _weapon.name != UNARMED_NAME:
		var drop: Item = item_drop_template.instantiate()
		drop.data = _weapon
		drop.global_position = owner.global_position
		get_tree().root.add_child.call_deferred(drop)

func _on_interact() -> void:
	var item = collectorcp.pickup()
	if item is Item:
		if item.data is WeaponData:
			_equip_weapon(item.data)

func _on_swap_weapons() -> void:
	equipment_ctrl.swap_weapon()
	if player_ui:
		player_ui.swap_slots()


func _update_primary_weapon_ui(_weapon: WeaponData):
	if not player_ui:
		return
	
	player_ui.update_primary_slot(_weapon)
	
func _on_swaped_weapon():
	if not player_ui:
		return
		
	player_ui.swap_slots()
	
func _on_dropped_weapon():
	if not player_ui:
		return
		
	player_ui.clear_primary_slot()
		
	
func _on_health_changed(_old_hp, _new_hp):
	if not player_ui:
		return
		
	player_ui.update_hp(_new_hp)
	
func _on_allow_pickup(_info: String):
	equipment_ctrl.allow_pickup(_info)
	
func _on_deny_pickup():
	equipment_ctrl.deny_pickup()
