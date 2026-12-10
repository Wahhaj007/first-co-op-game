# Cozy Town — Code Guide

A file-by-file walkthrough of the Godot project, written for someone who knows programming but not Godot or GDScript.

**Which code this describes.** The current code is the fixed version from the 2026-12-06 bugfix: `bugfix-2026-12-06/main.gd` and `bugfix-2026-12-06/world.gd`. Those are the files on your PC. The copies of `main.gd` and `world.gd` in the project root here are still the milestone-1 originals. Where the fix changed something, this guide says so under "Changed in the bugfix". Everything else (`project.godot`, `main.tscn`, `player.gd`, `ui.gd`) is unchanged.

**How to run it.** Two instances on your PC: `godot -- --host` in one terminal, `godot -- --join=127.0.0.1` in the other. Or `godot -- --solo` for one player with no networking. Or open the project in the Godot editor and use the Host / Join / Solo menu.

---

## The system in one page

Five ideas hold the whole project together. Each file below is one piece of one of these.

**1. The scene tree is the program structure.** Godot games are trees of nodes. `main.tscn` defines the tree: `Main` at the root, with `World`, `Players`, and `UI` as children. Scripts attach behaviour to nodes. A node's children inherit its position, and parents draw before children. Most cross-file communication is just one node reaching another through the tree (for example, `main.gd` reaches the world with `$World`).

**2. The host is the authority.** There is no dedicated server. One player's game instance is the host (peer id 1) and the others are clients. The host decides who spawns where, and in milestone 2 it will also validate resource costs. Clients ask; the host answers. Anything a client could lie about must be checked on the host.

**3. The world is never sent over the network.** Every peer builds the same world locally from a fixed seed (`WORLD_SEED = 20261206` in `world.gd`). Because the random generator is seeded identically, all peers scatter the same trees, rocks, and flowers in the same places. Only player actions (placing and removing blocks) are sent over the network, as RPCs. This is why the world can be large with almost no network traffic.

**4. Each player has one owner.** A `Player` node is created on every peer, but only the peer whose network id matches the player can move it. That is multiplayer authority: the owner reads input and moves the player locally, and the position is replicated to the other peers. Nobody else's machine moves your character.

**5. Spawn slots are connection order, not network ids.** Godot gives the host peer id 1 and gives each client a random positive integer. The original code used the peer id to compute the spawn tile, which put the joiner millions of pixels off the map. The fix assigns slots 0, 1, 2… in the order peers connect, and the host sends each player its slot. See `main.gd`, `_slot_for`.

---

## Reading GDScript

GDScript looks like Python with types. These constructs appear throughout the project.

- `extends Node2D` — this script inherits from the `Node2D` class. Every script extends a node type (or `RefCounted` for plain data).
- `class_name World` — registers a global type name. Any other script can then write `World.MAP_WIDTH` or declare a variable of type `World`. `player.gd` has `class_name Player`; `ui.gd` has `class_name GameUI`.
- `const PORT: int = 7777` — a compile-time constant with a type annotation.
- `var speed: float = 220.0` — a variable. `var x := 5` infers the type from the value (`:=` is "infer the type"). `var x: int = 5` states it explicitly.
- `func _ready() -> void:` — a function. `-> void` is the return type. Functions starting with `_` are callbacks the engine calls for you.
- `_ready()` runs once, when the node enters the scene tree. `@onready var world: World = $World` is a variable that is assigned just before `_ready()` runs — it is how you grab references to other nodes. `$World` means "the child node named World".
- `_physics_process(delta)` runs once per physics tick (60 times a second by default). Movement and collision go here, not in `_process()`, which runs once per rendered frame and varies with frame rate.
- `_draw()` runs when the engine needs to redraw the node. You call `queue_redraw()` to request it. Drawing is done with `draw_rect()`, `draw_circle()`, and similar calls, in the node's local coordinates.
- `_unhandled_input(event)` runs for input events no UI control consumed. Clicks on menu buttons are consumed by the buttons, so they never reach the world — that is part of why menu clicks do not place blocks.
- `signal host_requested` declares a signal; `host_requested.emit()` fires it; `ui.host_requested.connect(host_game)` in `main.gd` subscribes a function to it. Signals are Godot's observer pattern: the UI does not know about networking, it just announces "the host button was pressed".
- `@rpc("authority", "reliable")` marks a function as callable over the network. The first argument is who may call it: `"authority"` means only the node owner (here, the host); `"any_peer"` means any peer. `"reliable"` means delivery is guaranteed and ordered; `"unreliable"` means packets may be dropped (fine for position updates, wrong for block placement). `"call_local"` means the calling peer also runs the function locally.
- `Vector2` is a pair of floats (a position or velocity in pixels). `Vector2i` is a pair of ints (a tile coordinate). `Vector2(0, 2)` is a constructor call.
- `Dictionary` is a hash map. `Array[int]` is a typed array. `enum Tile { GRASS, TREE, ROCK, BLOCK, FLOWER }` defines named integer constants (GRASS = 0, TREE = 1, and so on).
- `match x:` is a switch statement. `for y in MAP_HEIGHT:` loops `y` from 0 to 63 — iterating an int iterates 0 up to that int.
- `"Player %d" % (slot + 1)` is printf-style string formatting: `%d` is replaced by the integer.
- `queue_free()` deletes a node safely at the end of the current frame (never delete a node in the middle of a callback; `queue_free()` is the deferred version).

---

## project.godot

The project settings file. You normally edit it through the editor UI, not by hand.

- `[application]` — `config/name="Cozy Town"` is the window title. `run/main_scene="res://main.tscn"` is the scene the game opens with. `res://` means "the project folder". `config/features=PackedStringArray("4.3", "GL Compatibility")` records the Godot version and renderer the project was made with.
- `[display]` — the window is 1280×720. `window/stretch/mode="canvas_items"` scales the 2D content if the window is resized; `aspect="expand"` lets the view grow instead of adding black bars.
- `[rendering]` — `renderer/rendering_method="gl_compatibility"` selects the OpenGL renderer, the one that runs on the widest range of PCs. That is the only renderer choice in this project; nothing else depends on it.

---

## main.tscn

The scene file. It is a text description of the node tree, not code. Four sections:

- `[gd_scene load_steps=4 format=3]` — the scene header. `load_steps` counts the resources the scene loads.
- The three `[ext_resource]` lines load the three scripts: `main.gd` (id `1_main`), `world.gd` (`2_world`), `ui.gd` (`3_ui`).
- `[node name="Main" type="Node2D"]` — the root node, with `main.gd` attached (`script = ExtResource("1_main")`).
- Three children of Main, in this order:
  - `World`, type `Node2D`, with `world.gd` attached. Draws the map.
  - `Players`, type `Node2D`, with no script. It is an empty container that `main.gd` adds `Player` nodes to at runtime.
  - `UI`, type `CanvasLayer`, with `ui.gd` attached. A `CanvasLayer` draws above the 2D world and is not moved by the camera — that is why the menu stays on screen while the world scrolls.

Order matters: children draw in tree order, so `World` draws first (at the back), `Players` draws on top of it, and `UI` draws on top of everything. That is also why the player figure is never hidden behind the ground.

`main.gd` reaches these children as `$World`, `$Players`, and `$UI` (see `@onready` below).

---

## main.gd

The coordinator. It owns the network session, spawns and despawns players, and connects the UI's signals to the networking functions. It contains no drawing and no movement code.

**Constants and references.**

- `const PORT: int = 7777` — the UDP port ENet listens on. `const MAX_PLAYERS: int = 8` — the server's player cap.
- `@onready var world: World = $World` — the World node, typed as `World` because `world.gd` declares `class_name World`. Same pattern for `players_root` (the empty `Players` container) and `ui` (typed `GameUI`).
- `var _player_ids: Array[int] = []` — the list of connected peer ids, in connection order. The underscore prefix is a convention for "private to this script". This list is what spawn slots are computed from (see `_slot_for`).

**`_ready()`** — runs once at startup. It connects five multiplayer signals and three UI signals, then checks the command-line flags:

- `multiplayer.peer_connected.connect(_on_peer_connected)` — fires on every peer when a new peer joins.
- `multiplayer.connected_to_server.connect(_on_connected_to_server)` — fires on a client when its connection to the host succeeds.
- `multiplayer.connection_failed` and `multiplayer.server_disconnected` — the two failure paths, handled by showing a message and resetting state.
- `ui.host_requested.connect(host_game)` and the two others — the menu buttons call these functions.

**`_handle_launch_flags()`** — reads the arguments passed after `--` on the command line (`OS.get_cmdline_user_args()`), so `godot -- --host` starts hosting immediately. Each action is wrapped in `call_deferred(...)`, which postpones the call until the current frame finishes — starting a server directly inside `_ready()` would run before the tree is fully set up.

**`host_game()`** — creates an `ENetMultiplayerPeer`, calls `peer.create_server(PORT, MAX_PLAYERS)`, and assigns it with `multiplayer.multiplayer_peer = peer`. That assignment is what turns this instance into a networked host. It then spawns the host's own player (`_spawn_player(multiplayer.get_unique_id())` — the host is always peer 1), enables world input, and tells the UI to show the game. If the port is already in use, `create_server` returns an error and the function shows a message instead.

**`join_game(ip)`** — same shape, but `peer.create_client(clean_ip, PORT)` connects to the host instead of listening. It does not spawn a player: the spawn is requested later, in `_on_connected_to_server`.

**`start_solo()`** — no networking at all. It spawns one player and enables input. Solo works because, with no `multiplayer_peer` assigned, `multiplayer.get_unique_id()` returns 1 and the player is its own authority, so movement and the camera behave exactly as they do for the host.

**`_on_connected_to_server()`** — runs on the client once the connection succeeds. It enables world input, shows the game UI, and sends the spawn request: `request_spawn_rpc.rpc_id(1)`. `rpc_id(1)` calls the RPC on peer 1 only — the host.

**Changed in the bugfix:** the original version did not send any request here. It relied on the host pushing the spawn from `_on_peer_connected`, which could fire before the newcomer was ready to receive the broadcast.

**`request_spawn_rpc()`** — `@rpc("any_peer", "reliable")`. Any peer may call it, but the first line, `if not multiplayer.is_server(): return`, means only the host acts on it. The host reads the sender with `multiplayer.get_remote_sender_id()`, computes the newcomer's slot with `_slot_for(peer_id)`, spawns the player locally, then tells everyone: `spawn_player_rpc.rpc_id(peer_id, peer_id, slot)` sends it directly to the newcomer (cannot miss), and `spawn_player_rpc.rpc(peer_id, slot)` broadcasts it to all peers. `_spawn_player` is idempotent — calling it twice for the same peer returns the existing node — so the double delivery to the newcomer is harmless. Finally, the host loops over `_player_ids` and sends the newcomer the spawn RPC for each player already in the game, so the joiner sees everyone, not just itself.

**`_on_peer_connected(peer_id)`** — log-only now. It prints the connection and does nothing else.

**Changed in the bugfix:** the original version did the spawning here — `_spawn_player(peer_id)` followed by a broadcast `spawn_player_rpc.rpc(peer_id)`. Two problems: the broadcast could arrive before the newcomer was ready, and the spawn position was computed from the peer id (see `_spawn_player`).

**`_on_peer_disconnected(peer_id)`** — host-only (returns early on clients). Removes the player locally and broadcasts `despawn_player_rpc.rpc(peer_id)` so every peer removes it.

**`spawn_player_rpc(peer_id, slot)`** — `@rpc("authority", "reliable")`. Only the host may call it; every peer runs it and spawns that player locally via `_spawn_player`. The slot travels with the RPC so every peer puts the player on the same tile.

**`despawn_player_rpc(peer_id)`** — same pattern for removal.

**`_spawn_player(peer_id, slot = -1)`** — creates one `Player` node:

1. `players_root.get_node_or_null(str(peer_id))` checks whether this peer already has a node (named by its peer id as a string). If so, it returns the existing one — this is the idempotency that makes the double RPC delivery safe.
2. `Player.new()` creates the node. `player.name = str(peer_id)` names it after the peer id so it can be found again by name.
3. `player.set_multiplayer_authority(peer_id)` marks this peer as the owner. Only the owner reads input and moves this player; every other peer treats it as a remote replica.
4. `player.body_color = Player.COLORS[peer_id % Player.COLORS.size()]` picks a colour from the six-colour list in `player.gd`. Modulo (`%`) is safe for any peer id, however large, and every peer computes the same colour for the same id.
5. `player.player_name = "Player %d" % (slot + 1)` — the name tag. Slot 0 is "Player 1", slot 1 is "Player 2".
6. `var spawn_tile := Vector2i(31 + slot % 3, 31 + slot / 3)` — the spawn tile, near the centre of the 64×64 map, offset by slot so players do not stack on one tile. `player.position = world.tile_to_world_center(spawn_tile)` converts the tile to a pixel position.
7. `players_root.add_child(player)` puts the node in the tree, which triggers the player's `_ready()` (collision shape, label, camera, synchronizer).
8. The peer id is appended to `_player_ids` if it is not already there, and the spawn is logged.

**Changed in the bugfix:** the original computed the tile as `Vector2i(31 + peer_id % 3, 31 + peer_id / 3)`. Godot assigns clients a random positive peer id, so `peer_id / 3` was a huge number and the joiner spawned millions of pixels off the map. The camera limits clamp the view to the map, which is why the joiner saw the landscape panning with WASD and no figure. The fix uses the connection-order slot instead. The original also named the player `"Player %d" % peer_id`, which showed the raw random id in the name tag.

**`_slot_for(peer_id)`** — new in the bugfix. Returns the peer's index in `_player_ids`, or `_player_ids.size()` (the next free slot) if it is not in the list yet. Only the host's answer is authoritative; clients use the slot the host sends them in the RPC.

**`_despawn_player(peer_id)`** — erases the id from `_player_ids` and calls `queue_free()` on the node, which deletes it at the end of the frame.

---

## world.gd

The map. It owns the tile grid, the solid collision bodies for trees, rocks, and placed blocks, all the drawing, and mouse input for placing and removing blocks. It knows nothing about players except through the occupancy check (below) and nothing about the menu.

**Constants and state.**

- `const TILE_SIZE: int = 32` — each tile is 32×32 pixels. `MAP_WIDTH` and `MAP_HEIGHT` are 64, so the world is 2048×2048 pixels.
- `const WORLD_SEED: int = 20261206` — the fixed random seed. Every peer generates the identical world from it; the world is never sent over the network.
- `TREE_COUNT = 60`, `ROCK_COUNT = 30`, `FLOWER_COUNT = 40`, `SPAWN_CLEAR_RADIUS = 4`.
- `enum Tile { GRASS, TREE, ROCK, BLOCK, FLOWER }` — the tile types. `BLOCK` is a player-placed block.
- `var grid: Dictionary = {}` — maps a tile (`Vector2i`) to a `Tile` value. This dictionary is the world's entire state.
- `var solid_bodies: Dictionary = {}` — maps a tile to its `StaticBody2D`, so a removed block's collision body can be found and freed.
- `var input_enabled: bool = false` — false until the game starts, so clicks on the menu cannot place blocks.

**`_ready()`** calls `_generate()`, which fills the whole grid with grass, then scatters trees, rocks, and flowers, then adds a solid body for every tree and rock tile.

**`_scatter(rng, tile_type, count, spawn)`** — places `count` tiles of a type at random positions from the seeded `RandomNumberGenerator`. It skips tiles that are not grass, skips tiles within Manhattan distance `SPAWN_CLEAR_RADIUS` of the centre spawn (`absi(tile.x - spawn.x) + absi(tile.y - spawn.y)` — Manhattan distance is the sum of the x and y differences, no diagonals), and gives up after `count * 20` attempts so it cannot loop forever if the map fills up.

**`_add_solid_body(tile)`** — creates a `StaticBody2D` at the tile's centre with a `RectangleShape2D` of 32×32 as its `CollisionShape2D`, adds it as a child of the world, and records it in `solid_bodies`. A `StaticBody2D` does not move; it exists only to collide with the player's `CharacterBody2D` in `move_and_slide()`. Trees, rocks, and placed blocks all get one. Grass and flowers do not.

**Coordinate helpers.** `tile_to_world_center(tile)` converts a tile to the pixel position of its centre. `world_to_tile(world_pos)` converts a pixel position back to a tile by dividing by 32 and flooring. `is_inside(tile)` is a bounds check. `get_tile(tile)` reads the grid, defaulting to grass for tiles that are not in the dictionary.

**`_is_placeable(tile)`** — a block may be placed only if the tile is inside the map, is currently grass or flower, and no player is standing on it.

**Changed in the bugfix:** the original checked only grass/flower. The fix adds `return not _is_occupied(tile)`. Without it, a client could place a solid block on the tile another player was standing on and trap them.

**`_is_occupied(tile)`** — new in the bugfix. It finds the `Players` node (`get_parent().get_node_or_null("Players")` — the world's parent is `Main`, so this reaches the sibling container), loops over its children, and returns true if any child's position converts to this tile. Each peer checks with its own copy of the player positions, which can be roughly 50 ms stale for a remote player; that is acceptable here. The authoritative version of this check belongs on the host, which is why milestone 2 moves placement validation there.

**`_is_removable(tile)`** — only player-placed `BLOCK` tiles can be removed. Trees and rocks are permanent in milestone 1.

**`_apply_place(tile)` / `_apply_remove(tile)`** — the local state changes. Placing sets the grid to `BLOCK`, adds a solid body, and calls `queue_redraw()` so `_draw()` runs again. Removing sets the grid back to grass, frees the solid body, and redraws. These functions contain no networking; the RPCs below call them on every peer.

**`place_block_rpc(tile)`** — `@rpc("any_peer", "call_local", "reliable")`. Any peer may call it, and `call_local` means the caller also runs it locally, so the block appears immediately on the machine that placed it. Every peer runs `_is_placeable` on its own copy and applies the placement only if it passes. Reliable delivery matters here: a lost placement would leave the peers' worlds out of sync.

**`remove_block_rpc(tile)`** — the same pattern for removal.

**`_unhandled_input(event)`** — mouse clicks. It returns early if `input_enabled` is false or the event is not a mouse button press. It converts the click to a tile with `world_to_tile(get_global_mouse_position())` — `get_global_mouse_position()` gives the mouse position in world coordinates, accounting for the camera — then left-click calls `place_block_rpc.rpc(tile)` and right-click calls `remove_block_rpc.rpc(tile)`. Note that the click itself is not validated here; the RPC's `_is_placeable` / `_is_removable` check runs on every peer, including the caller.

**`_draw()`** — draws the whole map, tile by tile, looping over `grid.keys()`. Grass is two alternating green shades in a checkerboard. Flowers are grass plus three coloured dots. Trees are a brown trunk rectangle and three green circles for the canopy. Rocks are a grey polygon. Placed blocks are a brown rectangle with a lighter top edge and a darker outline (the `false` argument in the last `draw_rect` call means "outline only, do not fill", and `2.0` is the line width). Because drawing is in the world's local coordinates, `_draw()` runs again after every placement or removal via `queue_redraw()`.

---

## player.gd

One player's avatar. It is created with `Player.new()` by `main.gd`, never placed in the scene file. It draws itself, reads movement input, and carries the camera — but only for its owner.

**Declarations.**

- `class_name Player` and `extends CharacterBody2D`. A `CharacterBody2D` is Godot's physics body for player-controlled movement: it has a `velocity` property and a `move_and_slide()` method that moves it while colliding with `StaticBody2D` shapes (trees, rocks, blocks).
- `const SPEED: float = 220.0` — movement speed in pixels per second.
- `const COLORS: Array[Color]` — six colours. `main.gd` picks one per player by peer id modulo six.
- `var body_color: Color` and `var player_name: String` — set by `main.gd` before the node enters the tree, so they are already correct when `_ready()` runs.

**`_ready()`** — builds the node from code, in four parts:

1. **Collision.** A `CollisionShape2D` with a `RectangleShape2D` of 24×28, shifted 2 pixels down so the head can overlap the tile above. Without this shape, `move_and_slide()` would have nothing to collide with and the player would walk through trees and blocks.
2. **Name tag.** A `Label` with `player_name`, positioned at `(-24, -46)` — above the head. `Label` is a UI control, but as a child of a `Node2D` it is drawn in world space, so it follows the player.
3. **Camera — owner only.** `if is_multiplayer_authority():` creates a `Camera2D` and calls `camera.make_current()`, making it the active camera for this instance. `position_smoothing_enabled` with `position_smoothing_speed = 10.0` makes the camera ease toward the player instead of snapping. The `limit_left/top/right/bottom` values clamp the camera's view to the 2048×2048 map, so it never shows the void outside the world. Remote players get no camera: this `if` is the reason each client sees the world from its own character's point of view. `is_multiplayer_authority()` compares the node's authority (set by `main.gd` with `set_multiplayer_authority`) against this peer's id.
4. **Synchronizer.** A `MultiplayerSynchronizer` is created with a `SceneReplicationConfig` that replicates one property: `.:position`. The `.` means "this node", so `.:position` is the player's own position. `replication_interval = 0.05` means updates are sent at most every 0.05 seconds (20 times per second). This is the only thing that carries a player's movement to other peers. See the movement-sync section below for its limitations.

**`_physics_process(_delta)`** — runs every physics tick, but returns immediately unless `is_multiplayer_authority()`. Only the owner reads input. It builds a direction vector from WASD and the arrow keys (`Input.is_physical_key_pressed` checks the physical key, so the layout works regardless of keyboard language), normalizes it so diagonal movement is not faster than straight movement, multiplies by `SPEED`, and assigns it to `velocity`. If no key is pressed, velocity is zero. `move_and_slide()` then moves the body and slides along anything it collides with. The leading underscore in `_delta` is a convention for "this parameter is intentionally unused".

**`_draw()`** — the figure, drawn in the player's local coordinates (the player is at 0,0 of its own space): a soft shadow circle at the feet, a round body in `body_color`, a skin-coloured head circle, and two small dark eyes. There are no image files in this project; the character and the whole world are drawn with these primitive calls.

---

## ui.gd

The menu and the on-screen text. It is built entirely in code and knows nothing about networking — it announces button presses through signals and `main.gd` decides what they mean.

**Declarations.**

- `class_name GameUI` and `extends CanvasLayer`. A `CanvasLayer` draws above the 2D world and ignores the camera, which is what a menu needs.
- Three signals: `host_requested` (no data), `join_requested(ip: String)` (carries the IP from the text field), `solo_requested`.
- Four member variables hold references to the built controls: `_menu` (the menu container), `_toast_label` (the one-line message at the top), `_hint_label` (the controls reminder), `_ip_input` (the IP text field).

**`_ready()`** calls the three builders: `_build_menu()`, `_build_toast()`, `_build_hint()`.

**`_build_menu()`** — constructs the menu from containers and controls, nested like HTML: a `CenterContainer` filling the screen, a `PanelContainer` for the box, a `MarginContainer` for padding, a `VBoxContainer` stacking children vertically with 12 pixels between them, then the title label, the subtitle, the local-IP line, the Host button, a join row (a `LineEdit` text field plus a Join button, in an `HBoxContainer`), and the Solo button. The buttons connect their `pressed` signal to small anonymous functions (`func() -> void: host_requested.emit()`) that emit this script's signals. `join_requested.emit(_ip_input.text)` passes the current text-field contents as the signal's argument.

**`_build_toast()` / `_build_hint()`** — two labels pinned to the top of the screen with `set_anchors_preset(Control.PRESET_TOP_WIDE)`. The toast shows status messages ("Connecting to…", "Connected!"). The hint shows the controls line and starts hidden.

**`show_message(message)`** — sets the toast text. **`show_game_started(message)`** — hides the menu, shows the hint, and shows the message. **`show_menu()`** — the reverse, used on disconnect.

**`_get_local_ip()`** — loops over `IP.get_local_addresses()` and returns the first IPv4 address that is not loopback (anything containing `.` but not starting with `127.`). It is shown in the menu so friends on the same Wi-Fi know what to type. It falls back to `127.0.0.1` if no LAN address is found.

---

## Known issue: movement does not replicate live

This is the bug you found in testing after the spawn fix: both figures appear, but moving in one client does not show live movement in the other, and positions look inaccurate. This is honest about what is known and what is not.

**What the code does.** `player.gd` `_ready()` creates a `MultiplayerSynchronizer` that replicates only `.:position`, with `replication_interval = 0.05`. The owning peer moves its player in `_physics_process`; the synchronizer sends the new position to the other peers at most 20 times per second; the remote peers set their copy of that player's `position` to the received value. Nothing else about movement is sent — no velocity, no input, no direction.

**Why that produces what you saw.** Three properties of this setup, all expected rather than broken:

1. **20 updates per second, no interpolation.** The remote peer receives a new position every 50 ms at best, plus network latency, and snaps the figure straight to it. There is no smoothing between updates. Movement looks stepped and delayed, and a player who changes direction between two updates appears to teleport sideways. "Inaccurate" is the normal appearance of unsmoothed 20 Hz replication.
2. **Only position is sent.** The remote peer never learns the player's velocity, so it cannot predict where the player is heading between updates. Every correction arrives late by one update interval plus latency.
3. **Updates are delta-based.** The synchronizer sends a position only when it has changed, so a stationary player sends nothing. That is correct behaviour, but it means there is no heartbeat to confirm the replication channel is alive — if updates stop for another reason, the remote figure simply freezes with no error.

**What has not been established.** The code reads correctly on inspection: authority is set before `add_child`, the synchronizer is a child of the player, and the property path `.:position` is the documented form. Whether the synchronizer is actually sending — or whether something in the setup silently prevents replication — has not been verified, because there is no Godot binary in this workspace and the sandbox blocks UDP. The first thing to check on your PC is whether the remote figure moves at all, even in steps, or never moves. "Moves, but stepped and late" points at the 20 Hz / no-interpolation explanation above. "Never moves" points at a synchronizer setup problem, and the debug step is to print the player's position on both peers and compare.

**The standard alternative: unreliable RPC position broadcast.** Replace (or supplement) the synchronizer with an explicit RPC that the owning peer sends at a fixed rate, and have the receiving peer ease toward the received position instead of snapping to it:

```gdscript
# in player.gd — sketch, not yet applied
@rpc("authority", "unreliable")
func sync_position_rpc(pos: Vector2, vel: Vector2) -> void:
    position = pos
    velocity = vel
```

Called from `_physics_process` on the authority, throttled to about 30 times a second (for example, accumulate `_delta` and send when 1/30 of a second has passed). `unreliable` is the right mode here: a dropped position packet is harmless because the next one, 33 ms later, replaces it — unlike a block placement, where a dropped packet would desync the world. Sending `velocity` as well lets the receiver keep the figure moving in the same direction between updates, and lerping the remote figure toward the received position over a few frames removes the snapping. If you switch to this, remove the `MultiplayerSynchronizer` from `_ready()` so the two systems do not fight over the same property.

---

## Your exercise: the regrow timer (milestone 2)

This is the agreed one-piece-per-milestone exercise. In milestone 2, gathering removes a tree or rock. Your piece is bringing it back: implement the roughly 60-second regrow timer yourself.

The pieces it touches, all in `world.gd`:

- **State.** Keep a list of gathered tiles with when they should regrow, for example an array of dictionaries like `{ "tile": tile, "regrow_at": Time.get_ticks_msec() + 60000 }`, or one `Timer` node per gathered tile. Either shape works; the list is fewer nodes, the per-tile timer is more direct.
- **Regrow.** When a tile's time arrives, set `grid[tile]` back to `TREE` or `ROCK`, call `_add_solid_body(tile)` so it collides again, and call `queue_redraw()` so it is drawn again. That is the exact reverse of what gathering does.
- **Networking.** Regrow must happen on every peer, not just the one that gathered the tree. The clean way is for the host to own the timers and broadcast the regrow, the same way the host owns spawn slots. A client-side timer that only regrows locally would desync the worlds.
- **Where to start.** Read `world.gd` `_apply_place` / `_apply_remove` first — regrow is the same shape (change `grid`, add or free a solid body, `queue_redraw`), with a timer in front of it. Then read the milestone 2 draft for how `gather_rpc` is supposed to work, so your timer plugs into it.

Milestone 2 itself is drafted in `MILESTONE2-DRAFT.md` and not applied: gathering (left-click a tree for +3 wood, a rock for +3 stone), a per-player inventory synced through the `Player` synchronizer, and a building menu on keys 1–4 (Wood Wall, Wood Floor, Stone Wall, Fence). Its key design change is that placement cost checks move to the host — today `place_block_rpc` is `any_peer` and trusts every peer, so a client could place blocks for free. Apply milestone 2 only after the bugfix is tested and working.
