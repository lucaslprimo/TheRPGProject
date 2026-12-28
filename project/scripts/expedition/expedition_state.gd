extends Node

## Estado do modo idle que sobrevive ao reload da cena entre expedições
## (autoload "ExpeditionState"): pesos de treinamento do herói, contagem
## de expedições e resultado da última. Outros modos não usam isto.

var weights: Dictionary = {
	"aggression": 1.0,
	"caution": 1.0,
	"greed": 0.8,
	"skill_use": 1.0,
}

var expedition_number: int = 0
var total_kills: int = 0
var last_result: Dictionary = {}
var game_speed: float = 1.0
