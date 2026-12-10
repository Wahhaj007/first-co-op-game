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

var body_color: Color = COLORS[0]
var player_name: String = "Player"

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
		# later, carries the newer position. In solo mode there is
		# no multiplayer peer, so this RPC is silently dropped.
		_sync_timer += delta
		if _sync_timer >= SYNC_INTERVAL:
			_sync_timer = 0.0
			receive_position_rpc.rpc(position)
		return

	# Not our player: glide toward the latest position its owner sent.
	# Never run move_and_slide here — the owner is the only peer that
	# simulates this body; everyone else just displays it.
	if position.distance_to(_target_position) > SNAP_DISTANCE:
		position = _target_position
	else:
		position = position.lerp(_target_position, clampf(delta * LERP_SPEED, 0.0, 1.0))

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
