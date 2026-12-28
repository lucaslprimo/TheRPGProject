class_name SkillManager
extends Node2D

var selected_weapon: WeaponData
@export var skills_axe: Dictionary[String, SkillBase] = {}
@export var skills_bow: Dictionary[String, SkillBase] = {}
@export var skills_hand: Dictionary[String, SkillBase] = {}
@export var skills_sword: Dictionary[String, SkillBase] = {}

@export var anim_ctrl: AnimController
@export var input_handler: InputHandler = InputHandler.new()

signal skill_finished()

func _ready() -> void:
	# O mesmo no pode aparecer em varios dicionarios; registra cada skill
	# uma unica vez.
	var registered: Array[SkillBase] = []
	for skills in [skills_axe, skills_bow, skills_hand, skills_sword]:
		for skill in skills.values():
			if skill in registered:
				continue
			registered.append(skill)
			skill.input_handler = input_handler
			skill.anim_ctrl = anim_ctrl
			if not skill.finished.is_connected(on_skill_finished):
				skill.finished.connect(on_skill_finished)

func _get_skill(skill_name: String) -> SkillBase:
	if selected_weapon == null:
		return null
	match selected_weapon.weapon_type:
		WeaponData.WeaponType.AXE:
			return skills_axe.get(skill_name)
		WeaponData.WeaponType.BOW:
			return skills_bow.get(skill_name)
		WeaponData.WeaponType.HAND:
			return skills_hand.get(skill_name)
		WeaponData.WeaponType.SWORD:
			return skills_sword.get(skill_name)
	return null

func use_skill(
	skill_name: String,
	direction: Vector2 = Vector2.ZERO,
	target_pos: Vector2 = Vector2.ZERO):
	var skill := _get_skill(skill_name)

	# Skill inexistente para a arma (ex.: "utility" no W) ou em cooldown:
	# avisa que terminou para o jogador nunca ficar preso no estado de skill.
	# Deferred porque use_skill e chamado de dentro do enter() do estado.
	if skill == null or not skill.is_ready():
		skill_finished.emit.call_deferred()
		return

	skill.direction = direction
	skill.target_pos = target_pos
	skill.use()

func on_skill_finished():
	skill_finished.emit()
