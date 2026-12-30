@tool
class_name HumanoidBase
extends CharacterBody2D

@onready var skin: SkinManager = $Skin

## Skin selecionada (1-based, posição no array `skins` do SkinManager).
## O setter aplica a textura na hora, em runtime também: quem troca a
## skin depois do _ready (ex.: membro adicionado no laboratório do
## modo idle) precisa ver a troca, não só gravar o número.
@export var selected_skin:int = 1:
	set(value):
		selected_skin = value
		var skin_node := skin if skin != null \
			else get_node_or_null("Skin") as SkinManager
		if skin_node != null and skin_node.skins \
				and value > 0 and value <= skin_node.skins.size():
			skin_node.update_skin(value)

func _ready():
	skin.update_skin(selected_skin)
