extends Node

## Estado do modo idle que sobrevive ao reload da cena entre expedições
## (autoload "ExpeditionState"): postura de cada aventureiro, moedas,
## contagem de expedições e resultado da última. Outros modos não
## usam isto.
##
## O time é fixo (AdventurerClass.FIXED_TEAM: Warrior, Archer,
## Healer, Mage). `team_classes` ficou só como espelho dessa lista
## para compatibilidade; quem manda é a constante.

var team_classes: Array[int] = AdventurerClass.FIXED_TEAM.duplicate()

## Postura configurada no laboratório, por classe:
## {class_id: {"stance": -1..1, "support": -1..1}}.
## stance: -1 cauteloso <-> +1 agressivo (uma balança só).
## support: -1 front/egoísmo <-> +1 suporte (protege aliados).
## Sem entrada = padrão da classe (AdventurerClass.default_posture).
var postures: Dictionary = {}

## Moedas acumuladas entre expedições (a run soma aqui ao coletar).
## Loja/progressão ainda não existe; por enquanto é só o cofrinho
## para a futura compra de personagens/buffs.
var coins_total: int = 0

## Modo de jogo escolhido no laboratório: 0 = Arena (waves),
## 1 = Dungeon (exploração), -1 = ainda não escolhido (vale o
## padrão da cena). Sobrevive ao reload entre expedições.
var game_mode: int = -1

var expedition_number: int = 0
var total_kills: int = 0
var last_result: Dictionary = {}
var game_speed: float = 1.0

## Seed da dungeon procedural: 0 = sorteia uma nova a cada cena.
## Definir forced_seed reproduz um mapa específico (teste/debug ou
## rejogar a seed que apareceu no relatório).
var forced_seed: int = 0
var last_seed: int = 0

func get_posture(class_id: int) -> Dictionary:
	var posture := AdventurerClass.default_posture(class_id)
	var saved: Dictionary = postures.get(class_id, {})
	for key in saved:
		posture[key] = clampf(float(saved[key]), -1.0, 1.0)
	return posture

func set_posture(class_id: int, key: String, value: float) -> void:
	var posture := get_posture(class_id)
	posture[key] = clampf(value, -1.0, 1.0)
	postures[class_id] = posture
