class_name AdventurerClass
extends RefCounted

## Definição única das classes de aventureiro do modo idle (28/12/2026).
##
## Classe -> skin, arma pré-equipada, HP, velocidade, cast e
## personalidade (pesos da utility AI). A interface principal do jogador é montar o time com
## estas classes; os sliders viraram ajuste fino/debug por membro.
##
## HP: as armas dão o mesmo dano em players e inimigos (espada 20,
## arco 30, machado 50) e o HP antigo de 100 caía em ~2 hits de
## machado. Os valores abaixo aguentam vários hits típicos, com o
## Warrior bem mais tanque que os outros.

const ARCHER := SkinManager.SkinHumanoid.ARCHER
const WARRIOR := SkinManager.SkinHumanoid.WARRIOR
const HEALER := SkinManager.SkinHumanoid.HEALER
const MAGE := SkinManager.SkinHumanoid.MAGE

const MAX_TEAM_SIZE := 6

const DEFINITIONS := {
	ARCHER: {
		"label": "Archer",
		"skin": 1, # Hunter
		"weapon_path": "res://project/resources/weapons/bow.tres",
		"max_hp": 180,
		"move_speed": 165, # mais rápido: kite e reposicionamento
		"cast_time": 0.0,
		"weights": {"aggression": 1.0, "caution": 1.35, "greed": 0.0,
			"skill_use": 1.2, "support": 0.0},
		"ranged_attack_range": 160.0,
		"ranged_preferred_distance": 115.0,
		"formation_offset": Vector2(-28, -26),
		"description": "Arco, cauteloso, atira de longe",
	},
	WARRIOR: {
		"label": "Warrior",
		"skin": 2, # Knight
		"weapon_path": "res://project/resources/weapons/sword.tres",
		"max_hp": 320,
		"move_speed": 120, # tanque pesado, mais lento que o Archer
		"cast_time": 0.0,
		"weights": {"aggression": 1.6, "caution": 0.45, "greed": 0.0,
			"skill_use": 0.7, "support": 0.0},
		"ranged_attack_range": 160.0,
		"ranged_preferred_distance": 115.0,
		"formation_offset": Vector2(24, 0),
		"description": "Espada, tanque de linha de frente",
	},
	HEALER: {
		"label": "Healer",
		"skin": 3, # CamouflageGreen
		"weapon_path": "res://project/resources/weapons/healing_rod.tres",
		"max_hp": 170,
		"move_speed": 115, # castador lento
		"cast_time": 1.0, # parado castando; cura instantânea no fim
		"cast_range": 220.0, # range máximo da cura instantânea
		"weights": {"aggression": 0.45, "caution": 1.6, "greed": 0.0,
			"skill_use": 1.3, "support": 2.0},
		"ranged_attack_range": 220.0,
		"ranged_preferred_distance": 150.0,
		"formation_offset": Vector2(-44, 0),
		"description": "Cura instantânea com cast, suporte atrás do time",
	},
	MAGE: {
		"label": "Mage",
		"skin": 4, # Master
		"weapon_path": "res://project/resources/weapons/mage_wand.tres",
		"max_hp": 160,
		"move_speed": 115, # castador lento
		"cast_time": 1.6, # cast longo balanceia o dano em área
		"weights": {"aggression": 1.35, "caution": 1.1, "greed": 0.0,
			"skill_use": 1.0, "support": 0.0},
		"ranged_attack_range": 155.0,
		"ranged_preferred_distance": 100.0,
		"formation_offset": Vector2(-28, 26),
		"description": "Varinha mágica, cast longo e dano em área",
	},
}

static func definition(class_id: int) -> Dictionary:
	return DEFINITIONS.get(class_id, DEFINITIONS[ARCHER])

static func label(class_id: int) -> String:
	return definition(class_id).get("label", "Archer")

static func weapon(class_id: int) -> WeaponData:
	return load(definition(class_id)["weapon_path"]) as WeaponData
