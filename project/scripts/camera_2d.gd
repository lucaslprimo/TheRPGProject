extends Camera2D
class_name CameraHandler

## Câmera que segue `player`. No modo expedição o jogador pode
## soltar a câmera arrastando com o botão direito ou do meio do
## mouse (cliques na UI não chegam aqui: _unhandled_input só recebe
## o que nenhum controle consumiu) e voltar a seguir clicando num
## membro no painel do time (ExpeditionManager chama follow()).
## No modo manual free_camera_enabled fica desligado e ela só segue.

@export var player: Node2D
## Ligado pelo ExpeditionManager; manual continua só seguindo.
var free_camera_enabled: bool = false
var follow_enabled: bool = true
var _dragging: bool = false

func _physics_process(_delta: float) -> void:
	_update_pos()

func _update_pos() -> void:
	if follow_enabled and player:
		global_position = player.global_position
	_clamp_to_limits()

## Volta a seguir o alvo atual (clique num membro do painel).
func follow() -> void:
	follow_enabled = true
	_dragging = false
	_update_pos()

## Solta a câmera no ponto atual (começo do arrasto).
func begin_free_drag() -> void:
	follow_enabled = false
	_dragging = true

func end_free_drag() -> void:
	_dragging = false

## Arrasta a câmera: relative é o movimento do mouse em px de tela;
## arrastar para a direita puxa o mundo junto (câmera vai p/ esquerda).
func drag_by(relative: Vector2) -> void:
	if follow_enabled:
		begin_free_drag()
	global_position -= relative / zoom
	_clamp_to_limits()

func _unhandled_input(event: InputEvent) -> void:
	if not free_camera_enabled:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if button.pressed:
				begin_free_drag()
			else:
				end_free_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		drag_by((event as InputEventMouseMotion).relative)

## Não deixa a câmera passar dos limites do cenário.
func _clamp_to_limits() -> void:
	global_position = Vector2(
		clampf(global_position.x, limit_left, limit_right),
		clampf(global_position.y, limit_top, limit_bottom))
