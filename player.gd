class_name Player
extends CharacterBody2D

## A cozy little placeholder adventurer, drawn entirely in code.
## Only the peer that owns this player (its multiplayer authority) reads
## input and moves it; its position is broadcast explicitly to everyone
## else with an unreliable RPC, 20 times a second (see below). There is
## deliberately no MultiplayerSynchronizer in this version — the old one
## looked right on paper but movement did not replicate live, and an
## explicit broadcast is debuggable: you can print every send and every
## receive and see exactly where it stops.

const SPEED: float = 220.0

## How often the owning peer broadcasts its position (seconds).
const SYNC_INTERVAL: float = 0.05
## If a remote player is further than this from its last received
## position, snap instead of gliding (covers spawn / first update).
const SNAP_DISTANCE: float = 200.0
## How fast a remote player glides toward its latest received position.
const LERP_SPEED: float = 15.0

## Distinct colors so friends can tell each other apart.
const COLORS: Array[Color] = [
	Color(0.95, 0.62, 0.35),
	Color(0.45, 0.74, 0.55),
	Color(0.45, 0.65, 0.95),
	Color(0.95, 0.55, 0.65),
	Color(0.75, 0.55, 0.95),
	Color(0.95, 0.85, 0.4),
]

## Emitted on every peer whenever the host sends this player's new
## inventory. Main connects it to the HUD for the local player only.
signal inventory_changed(wood: int, stone: int)

var body_color: Color = COLORS[0]
var player_name: String = "Player"

## Inventory. The HOST owns the real numbers; every other peer keeps a
## read-only copy that the host refreshes with receive_inventory_rpc.
## (Not position-style ownership: the owning peer can't change these.)
var wood: int = 0
var stone: int = 0

## Latest position received for this player, from its owning peer.
## Only used on peers that do NOT own this player.
var _target_position: Vector2
var _sync_timer: float = 0.0

func _ready() -> void:
	# Collision body (24x28, shifted slightly down so the head can
	# overlap the tile above).
	var collision := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(24, 28)
	collision.shape = rect
	collision.position = Vector2(0, 2)
	add_child(collision)

	# Name tag above the head.
	var label := Label.new()
	label.text = player_name
	label.position = Vector2(-24, -46)
	add_child(label)

	# The camera follows only the local player. Authority is set by Main
	# before this node enters the tree, so this check is valid here.
	if is_multiplayer_authority():
		var camera := Camera2D.new()
		camera.position_smoothing_enabled = true
		camera.position_smoothing_speed = 10.0
		camera.limit_left = 0
		camera.limit_top = 0
		camera.limit_right = World.MAP_WIDTH * World.TILE_SIZE
		camera.limit_bottom = World.MAP_HEIGHT * World.TILE_SIZE
		add_child(camera)
		camera.make_current()

	# Start at the spawn position Main already set (before add_child),
	# so a remote player never glides in from (0, 0).
	_target_position = position

func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		var direction := Vector2.ZERO
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			direction.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			direction.x += 1.0
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			direction.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			direction.y += 1.0
		if direction.length() > 0.0:
			velocity = direction.normalized() * SPEED
		else:
			velocity = Vector2.ZERO
		move_and_slide()

		# Broadcast our position 20 times a second. Unreliable: a
		# dropped packet is harmless because the next one, 50 ms
		# later, carries the newer position. In solo mode there
		# are no other peers, so nothing is sent.
		_sync_timer += delta
		if _sync_timer >= SYNC_INTERVAL:
			_sync_timer = 0.0
			for peer_id in _joined_peers():
				receive_position_rpc.rpc_id(peer_id, position)
		return

	# Not our player: glide toward the latest position its owner sent.
	# Never run move_and_slide here — the owner is the only peer that
	# simulates this body; everyone else just displays it.
	if position.distance_to(_target_position) > SNAP_DISTANCE:
		position = _target_position
	else:
		position = position.lerp(_target_position, clampf(delta * LERP_SPEED, 0.0, 1.0))

## The other peers that have finished joining: their player exists here.
## Someone still joining has no player yet and hasn't created ours either,
## so sending to them would only log "Node not found" on their side.
func _joined_peers() -> Array[int]:
	var joined: Array[int] = []
	for peer_id in multiplayer.get_peers():
		if get_parent().has_node(str(peer_id)):
			joined.append(peer_id)
	return joined

## The owning peer calls this on everyone else with its position.
## `any_peer` because the sender is whichever peer owns this player
## (host or client); `unreliable` because position updates are
## frequent and a dropped one is superseded 50 ms later.
@rpc("any_peer", "call_remote", "unreliable")
func receive_position_rpc(new_position: Vector2) -> void:
	# Only accept positions from the peer that owns this player.
	# Anything else is a stale or spoofed packet — ignore it.
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	if is_multiplayer_authority():
		return
	_target_position = new_position

func has_resource(resource: String, amount: int) -> bool:
	return (wood if resource == "wood" else stone) >= amount

## HOST ONLY: send this player's current totals to one peer, for someone
## who joined after they last changed.
func host_send_inventory(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	receive_inventory_rpc.rpc_id(peer_id, wood, stone)

## HOST ONLY: add (or, with a negative amount, spend) a resource, then
## send the new totals to every peer — the host included, via
## call_local, so the host's own copy changes immediately and the next
## request it validates already sees it.
func host_add_resource(resource: String, amount: int) -> void:
	if not multiplayer.is_server():
		return
	var new_wood := wood
	var new_stone := stone
	if resource == "wood":
		new_wood += amount
	else:
		new_stone += amount
	# The host itself first, then everyone who has joined. Someone still
	# joining gets the totals from host_send_inventory.
	receive_inventory_rpc.rpc_id(1, new_wood, new_stone)
	for peer_id in _joined_peers():
		receive_inventory_rpc.rpc_id(peer_id, new_wood, new_stone)

## Same explicit-RPC pattern as receive_position_rpc, with two
## differences:
## - The trusted sender is the HOST (peer 1), not this player's owner.
##   That's why this can't be an "authority" RPC: this node's
##   multiplayer authority is its owner (for movement), so "authority"
##   would let the owner set its own inventory.
## - "reliable", because each update is an event that must arrive. It
##   carries full totals, not "+3", so a repeated or late update can
##   never double-count.
@rpc("any_peer", "call_local", "reliable")
func receive_inventory_rpc(new_wood: int, new_stone: int) -> void:
	if multiplayer.get_remote_sender_id() != MultiplayerPeer.TARGET_PEER_SERVER:
		return
	wood = new_wood
	stone = new_stone
	inventory_changed.emit(wood, stone)

func _draw() -> void:
	# Soft shadow.
	draw_circle(Vector2(0, 15), 11.0, Color(0, 0, 0, 0.18))
	# Round body.
	draw_circle(Vector2(0, 2), 12.0, body_color)
	# Head.
	draw_circle(Vector2(0, -12), 9.0, Color(1.0, 0.85, 0.7))
	# Eyes.
	draw_circle(Vector2(-3.5, -13), 1.6, Color(0.15, 0.12, 0.1))
	draw_circle(Vector2(3.5, -13), 1.6, Color(0.15, 0.12, 0.1))
