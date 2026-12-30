class_name AdventurerClass
extends RefCounted

## Definição única das classes de aventureiro do modo idle (28/12/2026).
##
## Classe -> skin, arma pré-equipada, HP, velocidade, cast e
## postura padrão. O time é FIXO (Warrior, Archer, Healer, Mage,
## sem duplicados — decisão do Lucas em 28/12/2026); o que o
## jogador configura no laboratório é a POSTURA de cada um:
##   stance  -1 (cauteloso) .. +1 (agressivo), uma balança só
##   support -1 (front/egoísmo) .. +1 (suporte/protege aliados)
## Progressão futura (desbloquear personagens/buffs com moedas)
## entra por cima disto, sem mudar as definições.
##
## HP: as armas dão o mesmo dano em players e inimigos (espada 20,
## arco 30, machado 50) e o HP antigo de 100 caía em ~2 hits de
## machado. Os valores abaixo aguentam vários hits típicos, com o
## Warrior bem mais tanque que os outros.

const ARCHER := SkinManager.SkinHumanoid.ARCHER
const WARRIOR := SkinManager.SkinHumanoid.WARRIOR
const HEALER := SkinManager.SkinHumanoid.HEALER
const MAGE := SkinManager.SkinHumanoid.MAGE

const MAX_TEAM_SIZE := 4
## Time fixo da expedição, nesta ordem (Warrior lidera).
const FIXED_TEAM: Array[int] = [WARRIOR, ARCHER, HEALER, MAGE]

const DEFINITIONS := {
	ARCHER: {
		"label": "Archer",
		"skin": 1, # Hunter
		"weapon_path": "res://project/resources/weapons/bow.tres",
		"max_hp": 180,
		"move_speed": 165, # mais rápido: kite e reposicionamento
		"cast_time": 0.0,
		"posture": {"stance": -0.45, "support": 0.1},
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
		"posture": {"stance": 0.65, "support": -0.35},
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
		"posture": {"stance": -0.7, "support": 0.9},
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
		"posture": {"stance": -0.35, "support": -0.1},
		"ranged_attack_range": 155.0,
		"ranged_preferred_distance": 100.0,
		"formation_offset": Vector2(-28, 26),
		"description": "Varinha mágica, cast longo e dano em área",
	},
}

static func definition(class_id: int) -> Dictionary:
	return DEFINITIONS.get(class_id, DEFINITIONS[ARCHER])

static func default_posture(class_id: int) -> Dictionary:
	return (definition(class_id)["posture"] as Dictionary).duplicate()

static func label(class_id: int) -> String:
	return definition(class_id).get("label", "Archer")

static func weapon(class_id: int) -> WeaponData:
	return load(definition(class_id)["weapon_path"]) as WeaponData
