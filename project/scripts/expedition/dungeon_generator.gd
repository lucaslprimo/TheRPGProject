class_name DungeonGenerator
extends RefCounted

## Gerador procedural da dungeon do modo expedição.
##
## Algoritmo: BSP (Binary Space Partitioning) clássico de roguelike —
## divide o retângulo do mapa recursivamente, coloca uma sala em cada
## folha e liga as salas irmãs com corredores em L, mais alguns
## corredores extras para criar loops (sem beco único). Escolhido em
## vez de cellular automata/random walk porque produz salas legíveis
## com corredores largos, que é o que o steering atual (sem
## pathfinding completo) consegue navegar; WFC seria exagero para o
## tileset simples do projeto. Implementação própria, inspirada só
## no conceito (referências MIT pesquisadas em 28/12/2026:
## github.com/vincenzopaolo/bsp-dungeon-demo-godot e
## github.com/brewery31/godot-procedural-generation).
##
## Visual: reaproveita o tileset que já está no projeto
## (Dungeon_Tileset.png, source 6 do tileset.tres): chão nas
## variações (6..9, 0..2) e a moldura de parede (0..5, 0..4), cujos
## tiles de borda já têm colisão na layer "Wall". Nenhum asset novo.
##
## Seed: generate(seed) é determinístico — mesma seed, mesmo mapa.
## O ExpeditionManager sorteia a seed de cada expedição, mostra no
## HUD/relatório e aceita seed forçada via ExpeditionState.forced_seed
## (para reproduzir um mapa ou testar).
##
## Arena (28/12/2026): generate_arena(seed) gera UMA grande sala com
## paredes só no perímetro — cenário padrão da expedição por enquanto,
## para testar mecânicas/waves sem a dungeon aleatória. O BSP continua
## aqui, desligado pela configuração do ExpeditionManager
## (scenario_mode), para voltar quando a exploração estiver melhor.

const TILE_SIZE := 16
const SOURCE_ID := 6 # Dungeon_Tileset.png no tileset.tres
const FLOOR_TILES: Array[Vector2i] = [
	Vector2i(6, 0), Vector2i(7, 0), Vector2i(8, 0), Vector2i(9, 0),
	Vector2i(6, 1), Vector2i(7, 1), Vector2i(8, 1), Vector2i(9, 1),
	Vector2i(6, 2), Vector2i(7, 2), Vector2i(8, 2), Vector2i(9, 2),
]
## Tile escuro de "vazio" fora das salas (sem colisão, inalcançável
## atrás do anel de paredes).
const VOID_TILE := Vector2i(2, 2)

## Configuração num lugar só. Corredores de 3 tiles (48px) e salas
## grandes de propósito: o steering desliza em parede, mas não faz
## pathfinding, então corredor estreito viraria armadilha.
var map_size := Vector2i(72, 52)
var min_leaf_size := Vector2i(17, 15)
var room_min_size := Vector2i(10, 8)
var room_margin := 2
var corridor_width := 3
var extra_loop_corridors := 2
## Distância mínima (em tiles, BFS) do spawn do time para um ponto
## de spawn de inimigo ser considerado "longe".
var enemy_spawn_min_distance := 22

var seed_value: int = 0
## true quando o mapa é a arena de sala única (generate_arena).
var is_arena: bool = false
var rooms: Array[Rect2i] = []
## Grafo de salas: índice -> Array[int] de salas vizinhas por corredor.
var room_graph: Dictionary = {}
## Linha central de cada corredor: "min-max" -> Array[Vector2i] de
## células do centro de uma sala ao centro da outra. É por ela que
## os inimigos atravessam entre salas sem raspar na parede.
var connection_paths: Dictionary = {}
## Células de chão (salas + corredores).
var floor_cells: Dictionary = {}
## Célula de chão -> sala mais próxima (BFS multi-fonte); usado para
## rotear inimigos de sala em sala até o time.
var cell_room: Dictionary = {}
var team_room: int = 0
var team_spawn_cell: Vector2i
## Pontos de spawn de inimigos, do mais longe para o mais perto.
var enemy_spawn_cells: Array[Vector2i] = []

var _rng := RandomNumberGenerator.new()

func _reset(p_seed: int) -> void:
	seed_value = p_seed
	_rng.seed = p_seed
	rooms.clear()
	room_graph.clear()
	connection_paths.clear()
	floor_cells.clear()
	cell_room.clear()
	enemy_spawn_cells.clear()

## Arena: uma grande sala única, paredes no perímetro, time no
## centro e inimigos entrando por todas as bordas em waves
## (playtest 28/12/2026: sem voltar para a esquerda entre ondas).
## Mesmo contrato do BSP (rooms, floor_cells, spawns, paint),
## então manager/IA não mudam.
func generate_arena(p_seed: int) -> void:
	_reset(p_seed)
	is_arena = true
	var arena := Rect2i(Vector2i(3, 3), map_size - Vector2i(6, 6))
	rooms.append(arena)
	room_graph[0] = []
	_carve_rect(arena)
	team_room = 0
	team_spawn_cell = _center(arena)
	_assign_cells_to_rooms()
	# Todas as bordas, espaçadas para a wave não nascer empilhada:
	# colunas oeste/leste + fileiras norte/sul, longe do centro.
	var dist := bfs_distances(team_spawn_cell)
	var candidates: Array[Vector2i] = []
	var west_x := arena.position.x + 3
	var east_x := arena.position.x + arena.size.x - 4
	for y in range(arena.position.y + 3,
			arena.position.y + arena.size.y - 3, 6):
		candidates.append(Vector2i(west_x, y))
		candidates.append(Vector2i(east_x, y))
	for x in range(arena.position.x + 6,
			arena.position.x + arena.size.x - 6, 8):
		candidates.append(Vector2i(x, arena.position.y + 3))
		candidates.append(Vector2i(x, arena.position.y + arena.size.y - 4))
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return int(dist.get(a, 0)) > int(dist.get(b, 0)))
	enemy_spawn_cells = candidates

func generate(p_seed: int) -> void:
	_reset(p_seed)
	is_arena = false

	var leaves: Array[Rect2i] = []
	_split(Rect2i(Vector2i(1, 1), map_size - Vector2i(2, 2)), leaves)
	for leaf in leaves:
		rooms.append(_room_in_leaf(leaf))
	for i in rooms.size():
		room_graph[i] = []
		_carve_rect(rooms[i])
	# Liga salas vizinhas no espaço (cadeia por proximidade) e adiciona
	# loops extras. Conectar cada sala à vizinha mais próxima ainda não
	# conectada garante um grafo conexo sem corredor cruzando o mapa todo.
	var connected: Array[int] = [0]
	while connected.size() < rooms.size():
		var best_a := -1
		var best_b := -1
		var best_dist := INF
		for a in connected:
			for b in rooms.size():
				if b in connected:
					continue
				var d := _center(rooms[a]).distance_squared_to(_center(rooms[b]))
				if d < best_dist:
					best_dist = d
					best_a = a
					best_b = b
		_connect_rooms(best_a, best_b)
		connected.append(best_b)
	for i in extra_loop_corridors:
		var a := _rng.randi_range(0, rooms.size() - 1)
		var b := _rng.randi_range(0, rooms.size() - 1)
		if a != b and not (b in room_graph[a]):
			_connect_rooms(a, b)

	# Sala do time: a mais perto do canto inferior esquerdo, para o
	# time começar "na entrada" e as ondas virem do fundo da dungeon.
	team_room = 0
	var best_score := INF
	for i in rooms.size():
		var c := _center(rooms[i])
		var score := float(c.x) + float(map_size.y - c.y)
		if score < best_score:
			best_score = score
			team_room = i
	team_spawn_cell = _center(rooms[team_room])

	_assign_cells_to_rooms()
	_pick_enemy_spawn_cells()

func _split(rect: Rect2i, leaves: Array[Rect2i]) -> void:
	var can_split_x := rect.size.x >= min_leaf_size.x * 2
	var can_split_y := rect.size.y >= min_leaf_size.y * 2
	if not can_split_x and not can_split_y:
		leaves.append(rect)
		return
	var split_x := can_split_x and (not can_split_y \
		or rect.size.x > rect.size.y or _rng.randf() < 0.5)
	if split_x:
		var cut := _rng.randi_range(min_leaf_size.x, rect.size.x - min_leaf_size.x)
		_split(Rect2i(rect.position, Vector2i(cut, rect.size.y)), leaves)
		_split(Rect2i(rect.position + Vector2i(cut, 0),
			Vector2i(rect.size.x - cut, rect.size.y)), leaves)
	else:
		var cut := _rng.randi_range(min_leaf_size.y, rect.size.y - min_leaf_size.y)
		_split(Rect2i(rect.position, Vector2i(rect.size.x, cut)), leaves)
		_split(Rect2i(rect.position + Vector2i(0, cut),
			Vector2i(rect.size.x, rect.size.y - cut)), leaves)

func _room_in_leaf(leaf: Rect2i) -> Rect2i:
	var max_w := leaf.size.x - room_margin * 2
	var max_h := leaf.size.y - room_margin * 2
	var w := _rng.randi_range(mini(room_min_size.x, max_w), max_w)
	var h := _rng.randi_range(mini(room_min_size.y, max_h), max_h)
	var x := leaf.position.x + _rng.randi_range(room_margin,
		leaf.size.x - room_margin - w)
	var y := leaf.position.y + _rng.randi_range(room_margin,
		leaf.size.y - room_margin - h)
	return Rect2i(x, y, w, h)

func _center(rect: Rect2i) -> Vector2i:
	return rect.position + rect.size / 2

func _carve_rect(rect: Rect2i) -> void:
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			floor_cells[Vector2i(x, y)] = true

func _connect_rooms(a: int, b: int) -> void:
	if not (b in room_graph[a]):
		(room_graph[a] as Array).append(b)
		(room_graph[b] as Array).append(a)
	var from := _center(rooms[a])
	var to := _center(rooms[b])
	# Corredor em L: horizontal depois vertical (ou o contrário).
	var bend: Vector2i
	if _rng.randf() < 0.5:
		bend = Vector2i(to.x, from.y)
		_carve_h_corridor(from.x, to.x, from.y)
		_carve_v_corridor(from.y, to.y, to.x)
	else:
		bend = Vector2i(from.x, to.y)
		_carve_v_corridor(from.y, to.y, from.x)
		_carve_h_corridor(from.x, to.x, to.y)
	var key := "%d-%d" % [mini(a, b), maxi(a, b)]
	if not connection_paths.has(key):
		# Guardado sempre do índice menor para o maior.
		connection_paths[key] = [from, bend, to] if a < b \
			else [to, bend, from]

func _carve_h_corridor(x1: int, x2: int, y: int) -> void:
	var half := corridor_width / 2
	for x in range(mini(x1, x2), maxi(x1, x2) + 1):
		for dy in range(-half, corridor_width - half):
			floor_cells[Vector2i(x, y + dy)] = true

func _carve_v_corridor(y1: int, y2: int, x: int) -> void:
	var half := corridor_width / 2
	for y in range(mini(y1, y2), maxi(y1, y2) + 1):
		for dx in range(-half, corridor_width - half):
			floor_cells[Vector2i(x + dx, y)] = true

## BFS a partir de uma célula sobre o chão: célula -> distância.
func bfs_distances(from: Vector2i) -> Dictionary:
	var dist: Dictionary = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for dir in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var next: Vector2i = cell + dir
			if floor_cells.has(next) and not dist.has(next):
				dist[next] = int(dist[cell]) + 1
				queue.append(next)
	return dist

## Todo o chão é alcançável a partir do spawn do time?
func is_fully_connected() -> bool:
	return bfs_distances(team_spawn_cell).size() == floor_cells.size()

func _assign_cells_to_rooms() -> void:
	var queue: Array[Vector2i] = []
	for i in rooms.size():
		var c := _center(rooms[i])
		cell_room[c] = i
		queue.append(c)
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for dir in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var next: Vector2i = cell + dir
			if floor_cells.has(next) and not cell_room.has(next):
				cell_room[next] = cell_room[cell]
				queue.append(next)

func _pick_enemy_spawn_cells() -> void:
	var dist := bfs_distances(team_spawn_cell)
	var candidates: Array[Vector2i] = []
	for i in rooms.size():
		if i == team_room:
			continue
		# Centro e cantos internos da sala: vários pontos por sala
		# para a onda não nascer empilhada num tile só.
		var r := rooms[i]
		var points := [
			_center(r),
			r.position + Vector2i(2, 2),
			r.position + Vector2i(r.size.x - 3, 2),
			r.position + Vector2i(2, r.size.y - 3),
			r.position + Vector2i(r.size.x - 3, r.size.y - 3),
		]
		for p in points:
			if int(dist.get(p, 0)) >= enemy_spawn_min_distance:
				candidates.append(p)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return int(dist[a]) > int(dist[b]))
	enemy_spawn_cells = candidates

## Rota de salas (índices) de uma sala até outra, BFS no grafo.
func room_route(from_room: int, to_room: int) -> Array[int]:
	if from_room == to_room:
		return [from_room]
	var prev: Dictionary = {from_room: -1}
	var queue: Array[int] = [from_room]
	var head := 0
	while head < queue.size():
		var room := queue[head]
		head += 1
		if room == to_room:
			break
		for next in room_graph.get(room, []):
			if not prev.has(next):
				prev[next] = room
				queue.append(next)
	if not prev.has(to_room):
		return []
	var route: Array[int] = []
	var cur := to_room
	while cur != -1:
		route.push_front(cur)
		cur = int(prev[cur])
	return route

## Pontos do mundo para atravessar da sala atual até a sala alvo:
## centro da sala atual, dobras dos corredores e centro de cada sala
## do caminho. Seguir esses pontos em ordem nunca exige atravessar
## parede, porque cada trecho é horizontal/vertical dentro de sala
## ou corredor.
func room_route_points(from_room: int, to_room: int) -> Array[Vector2]:
	var route := room_route(from_room, to_room)
	var points: Array[Vector2] = []
	if route.is_empty():
		return points
	points.append(room_center_world(route[0]))
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var key := "%d-%d" % [mini(a, b), maxi(a, b)]
		var path: Array = connection_paths.get(key, [])
		if a > b:
			path = path.duplicate()
			path.reverse()
		for cell in path:
			var point := cell_to_world(cell)
			if points.is_empty() or points[-1].distance_to(point) > 1.0:
				points.append(point)
	return points

func room_at_world(world_pos: Vector2) -> int:
	var cell := world_to_cell(world_pos)
	if cell_room.has(cell):
		return int(cell_room[cell])
	# Fora do chão (ex.: encostado na parede): sala do centro mais perto.
	var best := team_room
	var best_dist := INF
	for i in rooms.size():
		var d := cell_to_world(_center(rooms[i])).distance_squared_to(world_pos)
		if d < best_dist:
			best_dist = d
			best = i
	return best

func cell_to_world(cell: Vector2i) -> Vector2:
	# Mapa centrado na origem, como a DungeonMap fixa era.
	return (Vector2(cell) - Vector2(map_size) / 2.0 + Vector2(0.5, 0.5)) \
		* TILE_SIZE

func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local := world_pos / TILE_SIZE + Vector2(map_size) / 2.0
	return Vector2i(floori(local.x), floori(local.y))

func team_spawn_world() -> Vector2:
	return cell_to_world(team_spawn_cell)

func room_center_world(room: int) -> Vector2:
	return cell_to_world(_center(rooms[room]))

## Retângulo jogável (chão) em coordenadas de mundo: clamp de
## segurança para ninguém sair do cenário, mesmo se um deslocamento
## escapar da colisão.
func playable_bounds_world() -> Rect2:
	if floor_cells.is_empty():
		return bounds_world()
	var min_cell := Vector2i(99999, 99999)
	var max_cell := Vector2i(-99999, -99999)
	for cell in floor_cells:
		min_cell.x = mini(min_cell.x, cell.x)
		min_cell.y = mini(min_cell.y, cell.y)
		max_cell.x = maxi(max_cell.x, cell.x)
		max_cell.y = maxi(max_cell.y, cell.y)
	var top_left := cell_to_world(min_cell) - Vector2.ONE * TILE_SIZE / 2.0
	var bottom_right := cell_to_world(max_cell) + Vector2.ONE * TILE_SIZE / 2.0
	return Rect2(top_left, bottom_right - top_left)

func bounds_world() -> Rect2:
	return Rect2(cell_to_world(Vector2i(-2, -2)),
		Vector2(map_size + Vector2i(4, 4)) * TILE_SIZE)

## Pinta o mapa nas layers Floor/Walls existentes da DungeonMap.
## Chão com variação aleatória (seed própria, não muda o layout);
## anel de parede ao redor do chão com o tile de moldura certo para
## o lado exposto; resto vira vazio escuro.
func paint(floor_layer: TileMapLayer, wall_layer: TileMapLayer) -> void:
	var paint_rng := RandomNumberGenerator.new()
	paint_rng.seed = seed_value * 31 + 7
	floor_layer.clear()
	wall_layer.clear()
	var offset := -map_size / 2
	for cell in floor_cells:
		var tile: Vector2i = FLOOR_TILES[paint_rng.randi_range(0,
			FLOOR_TILES.size() - 1)]
		floor_layer.set_cell(cell + offset, SOURCE_ID, tile)
	for x in range(-2, map_size.x + 2):
		for y in range(-2, map_size.y + 2):
			var cell := Vector2i(x, y)
			if floor_cells.has(cell):
				continue
			wall_layer.set_cell(cell + offset, SOURCE_ID,
				_wall_tile_for(cell, paint_rng))

## Máscara de vizinhos com chão, para a seleção de tile de parede.
const MASK_N := 1
const MASK_E := 2
const MASK_S := 4
const MASK_W := 8
const MASK_NE := 16
const MASK_SE := 32
const MASK_SW := 64
const MASK_NW := 128

func _floor_mask(cell: Vector2i) -> int:
	var mask := 0
	if floor_cells.has(cell + Vector2i.UP):
		mask |= MASK_N
	if floor_cells.has(cell + Vector2i.RIGHT):
		mask |= MASK_E
	if floor_cells.has(cell + Vector2i.DOWN):
		mask |= MASK_S
	if floor_cells.has(cell + Vector2i.LEFT):
		mask |= MASK_W
	if floor_cells.has(cell + Vector2i(1, -1)):
		mask |= MASK_NE
	if floor_cells.has(cell + Vector2i(1, 1)):
		mask |= MASK_SE
	if floor_cells.has(cell + Vector2i(-1, 1)):
		mask |= MASK_SW
	if floor_cells.has(cell + Vector2i(-1, -1)):
		mask |= MASK_NW
	return mask

## Tile de parede conforme os lados/diagonais expostos ao chão
## (função pura, testável). A moldura do tileset é um retângulo
## 6x5: cantos (0,0)/(5,0)/(0,4)/(5,4), topo (1..4,0), base
## (1..4,4), esquerda (0,1..3) e direita (5,1..3) — todos com
## colisão. `variant` só varia o tile reto (textura), nunca o canto.
##
## Correção dos cantos (28/12/2026): a versão anterior só olhava os
## 4 lados, então canto côncavo (degrau de corredor: chão de um lado
## e na diagonal) ganhava tile reto e célula só-diagonal ganhava
## sempre o tile de topo (2,0), quebrando a moldura nos cantos.
static func wall_tile_for_mask(mask: int, variant: int = 0) -> Vector2i:
	if mask == 0:
		return VOID_TILE
	var n := mask & MASK_N != 0
	var e := mask & MASK_E != 0
	var s := mask & MASK_S != 0
	var w := mask & MASK_W != 0
	var sides := int(n) + int(e) + int(s) + int(w)
	if sides == 0:
		# Só diagonal: canto da moldura voltado para o chão diagonal,
		# para fechar o anel sem tile reto fora do lugar.
		if mask & MASK_SE:
			return Vector2i(0, 0)
		if mask & MASK_SW:
			return Vector2i(5, 0)
		if mask & MASK_NE:
			return Vector2i(0, 4)
		return Vector2i(5, 4)
	if sides >= 3:
		# Ponta de parede cercada de chão: tile reto do lado livre
		# (ou de topo, se cercada dos 4 lados).
		if not n:
			return Vector2i(1 + variant % 4, 0)
		if not s:
			return Vector2i(1 + variant % 4, 4)
		if not w:
			return Vector2i(0, 1 + variant % 3)
		return Vector2i(5, 1 + variant % 3)
	if sides == 2:
		# Canto convexo (dois lados vizinhos) ou parede entre dois
		# chãos opostos (corredor dos dois lados: tile reto).
		if s and e:
			return Vector2i(0, 0)
		if s and w:
			return Vector2i(5, 0)
		if n and e:
			return Vector2i(0, 4)
		if n and w:
			return Vector2i(5, 4)
		if s and n:
			return Vector2i(1 + variant % 4, 0)
		return Vector2i(0, 1 + variant % 3)
	# Um lado só: se há chão na diagonal além do canto, é degrau
	# (canto côncavo) e o tile de canto fecha a moldura; senão reto.
	if s:
		if mask & MASK_SE and not (mask & MASK_SW):
			return Vector2i(5, 0)
		if mask & MASK_SW and not (mask & MASK_SE):
			return Vector2i(0, 0)
		return Vector2i(1 + variant % 4, 0)
	if n:
		if mask & MASK_NE and not (mask & MASK_NW):
			return Vector2i(5, 4)
		if mask & MASK_NW and not (mask & MASK_NE):
			return Vector2i(0, 4)
		return Vector2i(1 + variant % 4, 4)
	if e:
		if mask & MASK_NE and not (mask & MASK_SE):
			return Vector2i(0, 0)
		if mask & MASK_SE and not (mask & MASK_NE):
			return Vector2i(0, 4)
		return Vector2i(0, 1 + variant % 3)
	if mask & MASK_NW and not (mask & MASK_SW):
		return Vector2i(5, 0)
	if mask & MASK_SW and not (mask & MASK_NW):
		return Vector2i(5, 4)
	return Vector2i(5, 1 + variant % 3)

func _wall_tile_for(cell: Vector2i, rng: RandomNumberGenerator) -> Vector2i:
	return wall_tile_for_mask(_floor_mask(cell), rng.randi_range(0, 3))
