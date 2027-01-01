class_name World
extends Node2D

## Tile-based world for Cozy Town.
## All visuals are drawn in code (no external art assets). The map is
## generated from a fixed seed so every peer builds the identical world
## locally; only changes to it (gathering, building, removing) are sent
## over the network.
##
## Milestone 2: every change to the world goes through the host.
##   1. A peer REQUESTS a change (request_*_rpc, sent to the host only).
##   2. The host VALIDATES it against its own world and the requester's
##      inventory, and charges / pays the requester.
##   3. Only then does the host BROADCAST the result (apply_*_rpc).
##      Those are "authority" RPCs: Godot refuses them from anyone but
##      the host, so a client can't skip steps 1-2.
## Solo mode runs the same path: with no network, this game is the
## "host" (peer 1) and the RPCs are plain local calls.

## Emitted when keys 1-4 change the selected building (HUD listens).
signal selection_changed(label: String)
## Emitted when the host tells this peer something (e.g. "not enough
## wood"). Main connects it to the toast line.
signal notice(text: String)

const TILE_SIZE: int = 32
const MAP_WIDTH: int = 64
const MAP_HEIGHT: int = 64
const WORLD_SEED: int = 20261206

const TREE_COUNT: int = 60
const ROCK_COUNT: int = 30
const FLOWER_COUNT: int = 40
const SPAWN_CLEAR_RADIUS: int = 4

## New tiles go at the END so the milestone-1 values keep their numbers
## (BLOCK is still 3, and is the Wood Wall).
enum Tile { GRASS, TREE, ROCK, BLOCK, FLOWER, FLOOR, STONE_BLOCK, FENCE }

## Resources per tree / rock, and what right-click gives back.
const GATHER_AMOUNT: int = 3
const REFUND_AMOUNT: int = 1

## What keys 1-4 build. One table drives the cost check, the HUD text,
## whether the tile gets a collision body, and the refund on removal.
const BUILDINGS: Array = [
	{"name": "Wood Wall", "tile": Tile.BLOCK, "resource": "wood", "cost": 2, "solid": true},
	{"name": "Wood Floor", "tile": Tile.FLOOR, "resource": "wood", "cost": 1, "solid": false},
	{"name": "Stone Wall", "tile": Tile.STONE_BLOCK, "resource": "stone", "cost": 2, "solid": true},
	{"name": "Fence", "tile": Tile.FENCE, "resource": "wood", "cost": 1, "solid": false},
]

# tile (Vector2i) -> Tile value
var grid: Dictionary = {}
# tile (Vector2i) -> StaticBody2D for solid tiles (trees, rocks, walls)
var solid_bodies: Dictionary = {}

## Set to true once the game has started (host / join / solo) so clicks
## on the menu don't place blocks.
var input_enabled: bool = false

## Index into BUILDINGS of what left-click places. Purely local: it is
## just this player's choice. The host gets it with each request and
## checks it like any other client input.
var selected_building: int = 0

func _ready() -> void:
	_generate()

## Go back to the starting map, so a town from an earlier game doesn't
## carry over into the next one.
func reset() -> void:
	for body in solid_bodies.values():
		body.queue_free()
	solid_bodies.clear()
	_generate()
	queue_redraw()

func _generate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = WORLD_SEED
	var spawn := Vector2i(MAP_WIDTH / 2, MAP_HEIGHT / 2)
	for y in MAP_HEIGHT:
		for x in MAP_WIDTH:
			grid[Vector2i(x, y)] = Tile.GRASS
	_scatter(rng, Tile.TREE, TREE_COUNT, spawn)
	_scatter(rng, Tile.ROCK, ROCK_COUNT, spawn)
	_scatter(rng, Tile.FLOWER, FLOWER_COUNT, spawn)
	for tile in grid.keys():
		if grid[tile] == Tile.TREE or grid[tile] == Tile.ROCK:
			_add_solid_body(tile)

func _scatter(rng: RandomNumberGenerator, tile_type: int, count: int, spawn: Vector2i) -> void:
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 20:
		attempts += 1
		var tile := Vector2i(
			rng.randi_range(0, MAP_WIDTH - 1),
			rng.randi_range(0, MAP_HEIGHT - 1)
		)
		if grid[tile] != Tile.GRASS:
			continue
		# Keep the spawn area clear (Manhattan distance).
		if absi(tile.x - spawn.x) + absi(tile.y - spawn.y) <= SPAWN_CLEAR_RADIUS:
			continue
		grid[tile] = tile_type
		placed += 1

func _add_solid_body(tile: Vector2i) -> void:
	# One body per tile. A second would replace the first in solid_bodies,
	# leaving an invisible wall that nothing could ever remove.
	if solid_bodies.has(tile):
		return
	var body := StaticBody2D.new()
	body.position = tile_to_world_center(tile)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(TILE_SIZE, TILE_SIZE)
	shape.shape = rect
	body.add_child(shape)
	add_child(body)
	solid_bodies[tile] = body

func tile_to_world_center(tile: Vector2i) -> Vector2:
	return Vector2(
		tile.x * TILE_SIZE + TILE_SIZE * 0.5,
		tile.y * TILE_SIZE + TILE_SIZE * 0.5
	)

func world_to_tile(world_pos: Vector2) -> Vector2i:
	return Vector2i(floori(world_pos.x / TILE_SIZE), floori(world_pos.y / TILE_SIZE))

func is_inside(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < MAP_WIDTH and tile.y < MAP_HEIGHT

func get_tile(tile: Vector2i) -> int:
	return grid.get(tile, Tile.GRASS)

## Text for the HUD, e.g. "Wood Wall (2 wood)".
func get_selected_label() -> String:
	var building: Dictionary = BUILDINGS[selected_building]
	return "%s (%d %s)" % [building["name"], building["cost"], building["resource"]]

func _select_building(index: int) -> void:
	selected_building = index
	selection_changed.emit(get_selected_label())

## The BUILDINGS entry that places this tile type, or {} for anything
## players didn't build (grass, trees, rocks, flowers).
func _building_for_tile(tile_type: int) -> Dictionary:
	for building in BUILDINGS:
		if building["tile"] == tile_type:
			return building
	return {}

func _is_solid(tile_type: int) -> bool:
	if tile_type == Tile.TREE or tile_type == Tile.ROCK:
		return true
	var building := _building_for_tile(tile_type)
	return not building.is_empty() and building["solid"]

## Can something be built here? Grass or flower only. A solid building
## also needs the tile to be free of players (see bugfix bug 2) — a
## floor or fence can go right under someone's feet.
func _is_placeable(tile: Vector2i, solid: bool = true) -> bool:
	if not is_inside(tile):
		return false
	var current: int = grid[tile]
	if current != Tile.GRASS and current != Tile.FLOWER:
		return false
	# BUGFIX 2026-12-06 (bug 2): never place a solid block on a tile a
	# player is standing on — that trapped the player.
	return not solid or not _is_occupied(tile)

## True if any player avatar is currently standing on this tile.
## Since milestone 2 this only decides anything on the host, using the
## host's copy of player positions (a remote player can be ~50 ms
## stale there — fine for a cozy game).
func _is_occupied(tile: Vector2i) -> bool:
	var players_root := get_parent().get_node_or_null("Players")
	if players_root == null:
		return false
	for child in players_root.get_children():
		if child is Node2D and world_to_tile((child as Node2D).position) == tile:
			return true
	return false

func _is_gatherable(tile: Vector2i) -> bool:
	if not is_inside(tile):
		return false
	return grid[tile] == Tile.TREE or grid[tile] == Tile.ROCK

## Only things players built can be removed — never trees, rocks, flowers.
func _is_removable(tile: Vector2i) -> bool:
	if not is_inside(tile):
		return false
	return not _building_for_tile(grid[tile]).is_empty()

## The Player node for a peer id (nodes are named after their peer id).
func _player_for_peer(peer_id: int) -> Player:
	return get_parent().get_node_or_null("Players/%d" % peer_id) as Player

# ---------------------------------------------------------------------
# Step 1 — requests. Any peer may SEND these, but they are only ever
# sent to the host (rpc_id(1, ...)) and only the host acts on them.
# "call_local" lets the host (and solo mode) use the exact same path:
# its own click is a request to itself. get_remote_sender_id() is who
# clicked — the host pays / charges that peer, never anyone else.
# ---------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func request_gather_rpc(tile: Vector2i) -> void:
	if not multiplayer.is_server():
		return
	var player := _player_for_peer(multiplayer.get_remote_sender_id())
	if player == null or not _is_gatherable(tile):
		return
	var tile_type: int = grid[tile]
	player.host_add_resource("wood" if tile_type == Tile.TREE else "stone", GATHER_AMOUNT)
	apply_clear_rpc.rpc(tile)
	_schedule_regrow(tile, tile_type)

@rpc("any_peer", "call_local", "reliable")
func request_place_rpc(tile: Vector2i, building_index: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var player := _player_for_peer(sender)
	# The index comes from a client — check it like any other input.
	if player == null or building_index < 0 or building_index >= BUILDINGS.size():
		return
	var building: Dictionary = BUILDINGS[building_index]
	if not _is_placeable(tile, building["solid"]):
		return
	if not player.has_resource(building["resource"], building["cost"]):
		notice_rpc.rpc_id(sender, "Not enough %s — %s needs %d." % [
			building["resource"], building["name"], building["cost"]])
		return
	player.host_add_resource(building["resource"], -building["cost"])
	apply_place_rpc.rpc(tile, building["tile"])

@rpc("any_peer", "call_local", "reliable")
func request_remove_rpc(tile: Vector2i) -> void:
	if not multiplayer.is_server():
		return
	var player := _player_for_peer(multiplayer.get_remote_sender_id())
	if player == null or not _is_removable(tile):
		return
	var building := _building_for_tile(grid[tile])
	player.host_add_resource(building["resource"], REFUND_AMOUNT)
	apply_clear_rpc.rpc(tile)

# ---------------------------------------------------------------------
# Step 3 — results. "authority" = only the World's multiplayer
# authority (the host, peer 1) may call these; Godot drops the call if
# a client tries. "call_local" so the host applies it too. Peers apply
# them without re-checking: the host already decided.
# ---------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func apply_place_rpc(tile: Vector2i, tile_type: int) -> void:
	grid[tile] = tile_type
	if _is_solid(tile_type):
		_add_solid_body(tile)
	queue_redraw()

## Turn a tile back into grass and drop its collision body. Used both
## for gathering a tree/rock and for removing a building.
@rpc("authority", "call_local", "reliable")
func apply_clear_rpc(tile: Vector2i) -> void:
	grid[tile] = Tile.GRASS
	var body: Node = solid_bodies.get(tile)
	if body != null:
		solid_bodies.erase(tile)
		body.queue_free()
	queue_redraw()

## Bring a gathered tree or rock back: the reverse of apply_clear_rpc.
@rpc("authority", "call_local", "reliable")
func apply_regrow_rpc(tile: Vector2i, tile_type: int) -> void:
	grid[tile] = tile_type
	_add_solid_body(tile)
	queue_redraw()

# ---------------------------------------------------------------------
# Late joiners. Every peer generates the same starting map, but someone
# who joins later has missed every change since. So the host sends each
# newcomer its whole current map, once, when they ask for their spawn.
# ---------------------------------------------------------------------

## HOST ONLY: send the current map to one peer. One byte per tile, row by
## row, so the 64x64 map is 4096 bytes.
func host_send_world(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var tiles := PackedByteArray()
	tiles.resize(MAP_WIDTH * MAP_HEIGHT)
	for y in MAP_HEIGHT:
		for x in MAP_WIDTH:
			tiles[y * MAP_WIDTH + x] = grid[Vector2i(x, y)]
	receive_world_rpc.rpc_id(peer_id, tiles)

## Replace this peer's whole map with the host's. Reliable RPCs arrive in
## order, so changes made after this was sent are applied on top of it.
@rpc("authority", "reliable")
func receive_world_rpc(tiles: PackedByteArray) -> void:
	if tiles.size() != MAP_WIDTH * MAP_HEIGHT:
		push_error("Cozy Town: received a map of the wrong size")
		return
	for body in solid_bodies.values():
		body.queue_free()
	solid_bodies.clear()
	for y in MAP_HEIGHT:
		for x in MAP_WIDTH:
			var tile := Vector2i(x, y)
			grid[tile] = tiles[y * MAP_WIDTH + x]
			if _is_solid(grid[tile]):
				_add_solid_body(tile)
	queue_redraw()

## Host -> one peer: a message for its toast line.
@rpc("authority", "call_local", "reliable")
func notice_rpc(text: String) -> void:
	notice.emit(text)

# ---------------------------------------------------------------------
# Regrow. Called on the HOST ONLY, from request_gather_rpc above, right
# after a tree or rock was gathered and every peer turned `tile` to
# grass. Each call waits on its own, then regrows its tile on every peer.
#
# If someone has built on the tile or is standing on it, check again
# every few seconds until it is free, so nothing is lost or built over.
# Solo mode goes through here too.
# ---------------------------------------------------------------------
func _schedule_regrow(tile: Vector2i, tile_type: int) -> void:
	await get_tree().create_timer(60.0).timeout
	while not _is_placeable(tile):
		await get_tree().create_timer(5.0).timeout
	apply_regrow_rpc.rpc(tile, tile_type)

# ---------------------------------------------------------------------
# Input — read in one place, turned into requests to the host.
# ---------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			var index: int = key.physical_keycode - KEY_1
			if index >= 0 and index < BUILDINGS.size():
				_select_building(index)
		return
	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if not mouse_button.pressed:
			return
		var tile := world_to_tile(get_global_mouse_position())
		if mouse_button.button_index == MOUSE_BUTTON_LEFT:
			# Our own copy of the map only decides which request to send;
			# the host re-checks it against the real one.
			if _is_gatherable(tile):
				request_gather_rpc.rpc_id(MultiplayerPeer.TARGET_PEER_SERVER, tile)
			else:
				request_place_rpc.rpc_id(MultiplayerPeer.TARGET_PEER_SERVER, tile, selected_building)
		elif mouse_button.button_index == MOUSE_BUTTON_RIGHT:
			request_remove_rpc.rpc_id(MultiplayerPeer.TARGET_PEER_SERVER, tile)

# ---------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------

func _grass_color(tile: Vector2i) -> Color:
	return Color(0.48, 0.74, 0.38) if (tile.x + tile.y) % 2 == 0 else Color(0.44, 0.70, 0.34)

func _draw() -> void:
	for tile in grid.keys():
		var top_left := Vector2(tile.x * TILE_SIZE, tile.y * TILE_SIZE)
		var full := Rect2(top_left, Vector2(TILE_SIZE, TILE_SIZE))
		var center := tile_to_world_center(tile)
		match grid[tile]:
			Tile.GRASS:
				draw_rect(full, _grass_color(tile))
			Tile.FLOWER:
				draw_rect(full, Color(0.48, 0.74, 0.38))
				draw_circle(center + Vector2(-6, -4), 3.0, Color(0.95, 0.6, 0.7))
				draw_circle(center + Vector2(5, 3), 3.0, Color(0.95, 0.85, 0.4))
				draw_circle(center + Vector2(6, -6), 2.5, Color(0.7, 0.8, 0.95))
			Tile.TREE:
				draw_rect(full, Color(0.44, 0.70, 0.34))
				# Trunk, then a puffy canopy of three circles.
				draw_rect(Rect2(center.x - 3, center.y + 2, 6, 12), Color(0.45, 0.3, 0.18))
				draw_circle(center + Vector2(0, -4), 12.0, Color(0.25, 0.55, 0.28))
				draw_circle(center + Vector2(-6, 2), 8.0, Color(0.3, 0.62, 0.32))
				draw_circle(center + Vector2(6, 2), 8.0, Color(0.3, 0.62, 0.32))
			Tile.ROCK:
				draw_rect(full, Color(0.44, 0.70, 0.34))
				draw_colored_polygon(PackedVector2Array([
					center + Vector2(-10, 8),
					center + Vector2(-7, -7),
					center + Vector2(4, -10),
					center + Vector2(11, 2),
					center + Vector2(8, 9),
				]), Color(0.6, 0.62, 0.65))
			Tile.BLOCK:
				# Wood Wall — the milestone-1 brown block.
				draw_rect(full, Color(0.72, 0.55, 0.33))
				draw_rect(Rect2(top_left, Vector2(TILE_SIZE, 4)), Color(0.8, 0.63, 0.4))
				draw_rect(full, Color(0.5, 0.36, 0.2), false, 2.0)
			Tile.FLOOR:
				# Flat light planks, no outline, so it reads as walkable.
				draw_rect(full, Color(0.83, 0.68, 0.47))
				for i in range(1, 4):
					var y := top_left.y + i * 8
					draw_line(Vector2(top_left.x, y), Vector2(top_left.x + TILE_SIZE, y), Color(0.7, 0.55, 0.36), 1.0)
			Tile.STONE_BLOCK:
				# Stone Wall — grey block with a brick seam.
				draw_rect(full, Color(0.6, 0.62, 0.66))
				draw_rect(Rect2(top_left, Vector2(TILE_SIZE, 4)), Color(0.72, 0.74, 0.78))
				draw_line(top_left + Vector2(0, 17), top_left + Vector2(TILE_SIZE, 17), Color(0.45, 0.47, 0.5), 1.5)
				draw_line(top_left + Vector2(16, 4), top_left + Vector2(16, 17), Color(0.45, 0.47, 0.5), 1.5)
				draw_line(top_left + Vector2(8, 17), top_left + Vector2(8, TILE_SIZE), Color(0.45, 0.47, 0.5), 1.5)
				draw_line(top_left + Vector2(24, 17), top_left + Vector2(24, TILE_SIZE), Color(0.45, 0.47, 0.5), 1.5)
				draw_rect(full, Color(0.4, 0.42, 0.46), false, 2.0)
			Tile.FENCE:
				# Grass underneath, two posts and two rails on top.
				draw_rect(full, _grass_color(tile))
				var wood := Color(0.6, 0.43, 0.25)
				draw_rect(Rect2(top_left.x + 5, top_left.y + 8, 4, 20), wood)
				draw_rect(Rect2(top_left.x + 23, top_left.y + 8, 4, 20), wood)
				draw_rect(Rect2(top_left.x, top_left.y + 12, TILE_SIZE, 3), wood)
				draw_rect(Rect2(top_left.x, top_left.y + 20, TILE_SIZE, 3), wood)
