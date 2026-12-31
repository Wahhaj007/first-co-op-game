extends Node2D

## Cozy Town — milestone 2 (gathering + building).
## Hosts or joins an ENet multiplayer session, spawns one Player per peer,
## and wires the UI to the world and the local player. Game rules live
## in world.gd (host-validated) and player.gd. Solo mode works with no
## networking.
##
## Quick-test launch flags (pass after `--`, e.g. `godot -- --solo`):
##   --solo          start in solo mode
##   --host          host immediately
##   --join=IP       join the host at IP immediately

const PORT: int = 7777
const MAX_PLAYERS: int = 8

@onready var world: World = $World
@onready var players_root: Node2D = $Players
@onready var ui: GameUI = $UI

## Peer id -> spawn slot, for every player in the game.
var _player_slots: Dictionary = {}

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	ui.host_requested.connect(host_game)
	ui.join_requested.connect(join_game)
	ui.solo_requested.connect(start_solo)
	# Milestone 2 HUD wiring (no networking): the world reports the
	# selected building and host notices; the local player's inventory
	# is connected in _spawn_player.
	world.selection_changed.connect(ui.set_selected_building)
	world.notice.connect(ui.show_message)
	ui.set_selected_building(world.get_selected_label())
	_handle_launch_flags()

func _handle_launch_flags() -> void:
	# User args are the ones passed after `--` on the command line.
	for arg in OS.get_cmdline_user_args():
		if arg == "--solo":
			call_deferred("start_solo")
		elif arg == "--host":
			call_deferred("host_game")
		elif arg.begins_with("--join="):
			call_deferred("join_game", arg.trim_prefix("--join="))

func host_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, MAX_PLAYERS)
	if error != OK:
		ui.show_message("Could not host (error %d). Is port %d already in use?" % [error, PORT])
		return
	multiplayer.multiplayer_peer = peer
	_spawn_player(multiplayer.get_unique_id())
	world.input_enabled = true
	print("Cozy Town: hosting on port %d" % PORT)
	ui.show_game_started("Hosting on port %d — friends on your Wi-Fi can join with your IP. Click trees and rocks to gather." % PORT)

func join_game(ip: String) -> void:
	var clean_ip := ip.strip_edges()
	if clean_ip.is_empty():
		ui.show_message("Enter the host's IP address first.")
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(clean_ip, PORT)
	if error != OK:
		ui.show_message("Could not start a connection to %s (error %d)." % [clean_ip, error])
		return
	multiplayer.multiplayer_peer = peer
	ui.show_message("Connecting to %s..." % clean_ip)

func start_solo() -> void:
	_go_offline() # Also cancels a join that is still connecting.
	_spawn_player(multiplayer.get_unique_id())
	world.input_enabled = true
	ui.show_game_started("Solo mode — click trees and rocks to gather wood and stone, then build with 1-4.")

func _on_connected_to_server() -> void:
	# The host spawns our player for us (see request_spawn_rpc).
	print("Cozy Town: connected to host as peer %d" % multiplayer.get_unique_id())
	# BUGFIX 2026-12-06 (bug 1): ask the host for our spawn instead of
	# relying on the host pushing it in _on_peer_connected. A request
	# sent now is guaranteed to arrive after this peer is fully
	# connected, so the host's reply (rpc_id to us + broadcast to
	# everyone else) can't miss us.
	request_spawn_rpc.rpc_id(1)
	world.input_enabled = true
	ui.show_game_started("Connected! Click trees and rocks to gather wood and stone, then build with 1-4.")

## Drop any connection. Not `null`: with no peer at all, is_server() is
## false and nothing would approve our own gathering and building in solo.
## The offline peer is Godot's default, and makes this game its own host.
func _go_offline() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func _on_connection_failed() -> void:
	print("Cozy Town: connection failed")
	_go_offline()
	ui.show_message("Connection failed — check the IP and that the host is running.")

func _on_server_disconnected() -> void:
	print("Cozy Town: disconnected from host")
	_go_offline()
	world.input_enabled = false
	for player in players_root.get_children():
		player.queue_free()
	_player_slots.clear()
	world.reset()
	ui.show_menu()
	ui.show_message("Disconnected from the host.")

func _on_peer_connected(peer_id: int) -> void:
	print("Cozy Town: peer %d connected" % peer_id)
	# BUGFIX 2026-12-06 (bug 1): the host no longer spawns anyone here.
	# The newcomer asks for its spawn itself in _on_connected_to_server
	# (request_spawn_rpc below), after its connection is fully ready.
	# Spawning on peer_connected could fire before the new peer was
	# ready to receive the broadcast, so the joiner never got its own
	# avatar. This handler is now log-only on every peer.

## A client asks the host for its player avatar, after connecting.
## Only the host acts on it; anyone else ignores the request.
@rpc("any_peer", "reliable")
func request_spawn_rpc() -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var slot := _slot_for(peer_id)
	_spawn_player(peer_id, slot)
	# Tell the newcomer about itself directly (can't miss), then tell
	# everyone else. _spawn_player is idempotent, so the double
	# delivery to the newcomer is harmless. The slot travels with the
	# RPC so every peer spawns this player on the same tile — a slot
	# computed from each peer's local list could disagree.
	spawn_player_rpc.rpc_id(peer_id, peer_id, slot)
	spawn_player_rpc.rpc(peer_id, slot)
	# Tell the newcomer about the players who are already here, and what
	# they are carrying.
	for existing_id in _player_slots:
		if existing_id != peer_id:
			spawn_player_rpc.rpc_id(peer_id, existing_id, _slot_for(existing_id))
			var existing := players_root.get_node(str(existing_id)) as Player
			existing.host_send_inventory(peer_id)
	# Send the map as it is now, with every tree chopped and wall built.
	world.host_send_world(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	print("Cozy Town: peer %d disconnected" % peer_id)
	if not multiplayer.is_server():
		return
	_despawn_player(peer_id)
	despawn_player_rpc.rpc(peer_id)

## Spawn a player avatar on every peer. Called by the host only.
## The slot is decided by the host and sent with the RPC so all peers
## agree on the spawn tile (see _slot_for).
@rpc("authority", "reliable")
func spawn_player_rpc(peer_id: int, slot: int) -> void:
	_spawn_player(peer_id, slot)

## Remove a player avatar on every peer. Called by the host only.
@rpc("authority", "reliable")
func despawn_player_rpc(peer_id: int) -> void:
	_despawn_player(peer_id)

func _spawn_player(peer_id: int, slot: int = -1) -> Player:
	var existing := players_root.get_node_or_null(str(peer_id))
	if existing != null:
		return existing as Player
	var player := Player.new()
	player.name = str(peer_id)
	player.set_multiplayer_authority(peer_id)
	# Colour is derived from the peer id (modulo only — safe for any id).
	player.body_color = Player.COLORS[peer_id % Player.COLORS.size()]
	# BUGFIX 2026-12-06 (bug 1 — the real cause): spawn position used
	# to be computed from peer_id itself:
	#   Vector2i(31 + peer_id % 3, 31 + peer_id / 3)
	# Godot gives clients a *random* positive peer id (server is always
	# 1), so peer_id / 3 was a huge number and the joiner spawned
	# millions of pixels off the map. The camera limits clamp the view
	# to the map, so you saw the landscape panning with WASD while the
	# player figure was nowhere in view. Spawn slot is now the
	# connection order (0, 1, 2, ...), never the network id — and the
	# host decides it and sends it in the RPC, so every peer agrees.
	if slot == -1:
		slot = _slot_for(peer_id)
	player.player_name = "Player %d" % (slot + 1)
	# Spawn near the middle of the map, offset so players don't stack.
	var spawn_tile := Vector2i(31 + slot % 3, 31 + slot / 3)
	player.position = world.tile_to_world_center(spawn_tile)
	players_root.add_child(player)
	# Only our own player's inventory goes on the HUD. (Checked after
	# add_child: is_multiplayer_authority() needs the node in the tree.)
	if player.is_multiplayer_authority():
		player.inventory_changed.connect(ui.set_inventory)
		# Show the new player's totals, not ones left from an earlier game.
		ui.set_inventory(player.wood, player.stone)
	_player_slots[peer_id] = slot
	print("Cozy Town: spawned player %d at slot %d" % [peer_id, slot])
	return player

## This peer's slot, or the lowest free one if it has none yet. A player
## keeps the same slot for as long as they are connected, even when others
## leave, so two players can never share a name or a spawn tile. Only the
## host's answer is authoritative — clients use the slot it sends them.
func _slot_for(peer_id: int) -> int:
	if _player_slots.has(peer_id):
		return _player_slots[peer_id]
	var slot := 0
	while _player_slots.values().has(slot):
		slot += 1
	return slot

func _despawn_player(peer_id: int) -> void:
	_player_slots.erase(peer_id)
	var node := players_root.get_node_or_null(str(peer_id))
	if node != null:
		node.queue_free()
