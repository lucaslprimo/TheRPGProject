extends State

@export var skillManager: SkillManager
@export var equipmentCtrl: EquipmentController

var current_skill: String

func enter():
	# Skill tem direção própria no contrato: no manual segue a mira
	# (mouse); na IA, o dash de desvio aponta para a fuga sem virar a mira.
	var direction = state_machine.input_handler.get_skill_dir()
	skillManager.skill_finished.connect(_on_anim_finished)
	skillManager.selected_weapon = equipmentCtrl.get_selected_weapon()
	skillManager.use_skill(current_skill, direction,
		state_machine.input_handler.get_aim_pos())
	
func process(_delta: float):
	pass
	
func _on_anim_finished():
	state_machine.pop_state()
	
func exit():
	state_machine.input_handler.reset_movement()
	skillManager.skill_finished.disconnect(_on_anim_finished)
