extends Node

## Estado do modo idle que sobrevive ao reload da cena entre expedições
## (autoload "ExpeditionState"): composição do time, contagem de
## expedições e resultado da última. Outros modos não usam isto.
##
## A personalidade de cada aventureiro vem da classe
## (AdventurerClass); `weights` ficou só por compatibilidade.

var weights: Dictionary = {
	"aggression": 1.0,
	"caution": 1.0,
	"greed": 0.0,
	"skill_use": 1.0,
	"support": 0.0,
}

## Classes do time (SkinManager.SkinHumanoid), na ordem de envio.
## Começa com um aventureiro; o jogador adiciona mais no laboratório.
var team_classes: Array[int] = [SkinManager.SkinHumanoid.ARCHER]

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
