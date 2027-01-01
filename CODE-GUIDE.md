# Cozy Town — Code Guide

A file-by-file walkthrough of the Godot project, written for someone who knows programming but not Godot or GDScript.

**Which code this describes.** The code in this folder as of 2026-12-30: milestone 2 (gathering, building and regrowing) plus Phase 2's late-joiner sync, on top of the spawn bugfix (2026-12-06) and the movement-sync fix (2026-12-06 evening). Both fixes are applied and tested. The history of how the code got here is in `BUGFIX-NOTES.md`, `MOVEMENT-FIX-NOTES.md` and `MILESTONE2-NOTES.md`. This guide describes only what the code does now.

**How to run it.** Two instances on your PC: `godot -- --host` in one terminal, `godot -- --join=127.0.0.1` in the other. Or `godot -- --solo` for one player with no networking. Or open the project in the Godot editor and use the Host / Join / Solo menu.

---

## The system in one page

Six ideas hold the whole project together. Each file below is one piece of one of these.

**1. The scene tree is the program structure.** Godot games are trees of nodes. `main.tscn` defines the tree: `Main` at the root, with `World`, `Players`, and `UI` as children. Scripts attach behaviour to nodes. A node's children inherit its position, and parents draw before children. Most cross-file communication is one node reaching another through the tree (for example, `main.gd` reaches the world with `$World`), or a signal that `main.gd` connects.

**2. The host is the authority.** There is no dedicated server. One player's game instance is the host (peer id 1) and the others are clients. The host decides who spawns where, owns every player's inventory, and approves every change to the world. Clients ask; the host answers. Anything a client could lie about is checked on the host.

**3. The world is generated, then kept in step.** Every peer builds the same starting world locally from a fixed seed (`WORLD_SEED = 20261206` in `world.gd`). Because the random generator is seeded identically, all peers scatter the same trees, rocks, and flowers in the same places. After that, only *changes* travel over the network (a tree gathered, a wall built, a wall removed), as RPCs. Someone who joins late has missed those changes, so the host sends each newcomer its whole current map once (4,096 bytes).

**4. World changes go request → validate → broadcast.** A click never changes the world directly. It sends a *request* to the host only. The host *validates* it against its own world and the requester's inventory, charges or pays that player, and then *broadcasts* the result to every peer. The broadcast RPCs can only be called by the host. Solo mode uses the same path, with this game playing the host.

**5. One Player node, two kinds of owner.** A `Player` node exists on every peer. Its *position* is owned by that player's own peer: only it reads input and moves the figure, and it broadcasts the position 20 times a second. Its *inventory* (wood, stone) is owned by the host: only the host changes the numbers and sends them out. Godot's built-in "multiplayer authority" covers the first kind of ownership only, so both syncs check the sender explicitly in code.

**6. Spawn slots are small numbers the host hands out, not network ids.** Godot gives the host peer id 1 and gives each client a random positive integer. The host gives each player the lowest free slot (0, 1, 2…), and they keep it until they leave. A network id says *who* someone is, never *where* they go. See `main.gd`, `_slot_for`.

---

## Reading GDScript

GDScript looks like Python with types. These constructs appear throughout the project.

- `extends Node2D` — this script inherits from the `Node2D` class. Every script extends a node type (or `RefCounted` for plain data).
- `class_name World` — registers a global type name. Any other script can then write `World.MAP_WIDTH`, `World.Tile.FLOOR`, or declare a variable of type `World`. `player.gd` has `class_name Player`; `ui.gd` has `class_name GameUI`.
- `const PORT: int = 7777` — a compile-time constant with a type annotation. Constants can also be arrays and dictionaries, like `BUILDINGS` in `world.gd`.
- `var speed: float = 220.0` — a variable. `var x := 5` infers the type from the value (`:=` is "infer the type"). `var x: int = 5` states it explicitly.
- `func _ready() -> void:` — a function. `-> void` is the return type. Functions starting with `_` are either callbacks the engine calls for you (`_ready`, `_draw`, …) or, by convention, private helpers (`_slot_for`, `_is_placeable`).
- `_ready()` runs once, when the node enters the scene tree. `@onready var world: World = $World` is a variable assigned just before `_ready()` runs — it is how you grab references to other nodes. `$World` means "the child node named World".
- `_physics_process(delta)` runs once per physics tick (60 times a second by default). Movement and collision go here, not in `_process()`, which runs once per rendered frame and varies with frame rate. `delta` is the seconds since the last tick.
- `_draw()` runs when the engine needs to redraw the node. You call `queue_redraw()` to request it. Drawing is done with `draw_rect()`, `draw_circle()`, `draw_line()` and similar calls, in the node's local coordinates.
- `_unhandled_input(event)` runs for input events no UI control consumed. Clicks on menu buttons are consumed by the buttons, so they never reach the world.
- `signal host_requested` declares a signal; `host_requested.emit()` fires it; `ui.host_requested.connect(host_game)` in `main.gd` subscribes a function to it. Signals are Godot's observer pattern: the UI does not know about networking, it just announces "the host button was pressed". Signals can carry data: `signal inventory_changed(wood: int, stone: int)`.
- `@rpc(...)` marks a function as callable over the network. Calling `foo.rpc(args)` runs `foo` on every other peer; `foo.rpc_id(1, args)` runs it on peer 1 (the host) only. The annotation's options:
  - Who may call it: `"authority"` means only the peer that is this *node's* multiplayer authority (for `World` that is the host; for a `Player` it is that player's own peer). `"any_peer"` means anyone, so the function must check the sender itself with `multiplayer.get_remote_sender_id()`.
  - `"call_local"` means the caller also runs the function on its own machine. The default, `"call_remote"`, means only the other peers run it.
  - `"reliable"` means delivery is guaranteed and in order; `"unreliable"` means packets may be dropped. Unreliable suits data that is replaced constantly (positions); reliable suits events that matter individually (a wall placed, an inventory change).
- `Vector2` is a pair of floats (a position or velocity in pixels). `Vector2i` is a pair of ints (a tile coordinate).
- `Dictionary` is a hash map: `building["cost"]` reads a key. `Array[int]` is a typed array. `enum Tile { GRASS, TREE, ... }` defines named integer constants (GRASS = 0, TREE = 1, and so on).
- `match x:` is a switch statement. `for y in MAP_HEIGHT:` loops `y` from 0 to 63 — iterating an int iterates 0 up to that int.
- `"Player %d" % (slot + 1)` is printf-style string formatting: `%d` is an integer, `%s` any value. Several values go in an array: `"%s (%d %s)" % [name, cost, resource]`.
- `a if condition else b` is the inline conditional, as in Python.
- `queue_free()` deletes a node safely at the end of the current frame.

---

## project.godot

The project settings file. You normally edit it through the editor UI, not by hand.

- `[application]` — `config/name="Cozy Town"` is the window title. `run/main_scene="res://main.tscn"` is the scene the game opens with. `res://` means "the project folder". `config/features=PackedStringArray("4.8", "GL Compatibility")` records the Godot version that last saved the project and the renderer.
- `[display]` — the window is 1280×720. `window/stretch/mode="canvas_items"` scales the 2D content if the window is resized; `aspect="expand"` lets the view grow instead of adding black bars.
- `[rendering]` — `renderer/rendering_method="gl_compatibility"` selects the OpenGL renderer, the one that runs on the widest range of PCs. Nothing else in the project depends on it.

---

## main.tscn

The scene file. It is a text description of the node tree, not code.

- `[gd_scene format=3 uid="uid://…"]` — the scene header. The `uid` is a stable id Godot gives every resource, so references survive renaming or moving files. The `.uid` files next to each script (`main.gd.uid` and so on) hold the scripts' ids. Commit them along with the scripts.
- The three `[ext_resource]` lines load the three scripts: `main.gd` (id `1_main`), `world.gd` (`2_world`), `ui.gd` (`3_ui`), each with its uid and its path.
- `[node name="Main" type="Node2D" …]` — the root node, with `main.gd` attached (`script = ExtResource("1_main")`). The `unique_id=…` numbers on each node are bookkeeping the 4.8 editor adds when it saves; you never need to touch them.
- Three children of Main, in this order:
  - `World`, type `Node2D`, with `world.gd` attached. Draws the map and handles clicks.
  - `Players`, type `Node2D`, with no script. An empty container that `main.gd` adds `Player` nodes to at runtime.
  - `UI`, type `CanvasLayer`, with `ui.gd` attached. A `CanvasLayer` draws above the 2D world and is not moved by the camera — that is why the menu and HUD stay on screen while the world scrolls.

Order matters: children draw in tree order, so `World` draws first (at the back), `Players` on top of it (players walk over floors and fences), and `UI` on top of everything. It also sets the order of `_ready()` calls: children run `_ready()` before their parent, so `World`, `Players` and `UI` are fully built by the time `Main._ready()` connects them together.

`main.gd` reaches these children as `$World`, `$Players`, and `$UI`.

---

## main.gd

The coordinator. It owns the network session, spawns and despawns players, and wires signals between the UI, the world and the local player. It contains no drawing, movement or game rules.

**Constants and references.**

- `const PORT: int = 7777` — the UDP port ENet listens on. `const MAX_PLAYERS: int = 8` — the server's player cap.
- `@onready var world: World = $World` — the World node, typed as `World` because `world.gd` declares `class_name World`. Same pattern for `players_root` (the `Players` container) and `ui` (typed `GameUI`).
- `var _player_slots: Dictionary = {}` — peer id → spawn slot, for every player in the game (see `_slot_for`).

**`_ready()`** — runs once at startup.

- Connects five multiplayer signals: `peer_connected`, `peer_disconnected` (fire when another peer joins or leaves), `connected_to_server`, `connection_failed`, `server_disconnected` (fire on a client).
- Connects the three menu signals: `ui.host_requested` → `host_game`, and so on.
- Wires the milestone 2 HUD. This is wiring only, with no networking:
  - `world.selection_changed` → `ui.set_selected_building` (keys 1–4 update the HUD).
  - `world.notice` → `ui.show_message` (messages from the host, like "Not enough wood", appear in the toast line).
  - `ui.set_selected_building(world.get_selected_label())` sets the HUD's initial "Selected: Wood Wall (2 wood)", because no key has been pressed yet.
- Calls `_handle_launch_flags()`.

**`_handle_launch_flags()`** — reads the arguments passed after `--` on the command line (`OS.get_cmdline_user_args()`), so `godot -- --host` starts hosting immediately. Each action is wrapped in `call_deferred(...)`, which postpones the call until the current frame finishes, after the whole tree is set up.

**`host_game()`** — creates an `ENetMultiplayerPeer`, calls `peer.create_server(PORT, MAX_PLAYERS)`, and assigns it with `multiplayer.multiplayer_peer = peer`. That assignment turns this instance into a networked host. It then spawns the host's own player (the host is always peer 1), enables world input, and shows the game UI with a message that mentions gathering. If the port is already in use, `create_server` returns an error and the function shows a message instead.

**`join_game(ip)`** — same shape, but `peer.create_client(clean_ip, PORT)` connects to the host instead of listening. It does not spawn a player: the spawn is requested later, in `_on_connected_to_server`.

**`start_solo()`** — no networking at all. It spawns one player and enables input. It first calls `_go_offline()`, which switches to Godot's `OfflineMultiplayerPeer` and cancels any join still in progress. Solo works because, with that offline peer, Godot's `multiplayer` acts as a one-player game: `get_unique_id()` returns 1 and `is_server()` returns true. So this game is both the player's owner (movement and camera work) and the host (it approves its own gather and build requests). RPCs aimed at other peers simply go nowhere.

**`_on_connected_to_server()`** — runs on the client once the connection succeeds. It sends the spawn request `request_spawn_rpc.rpc_id(1)` (peer 1 only — the host), enables world input, and shows the game UI.

**`request_spawn_rpc()`** — `@rpc("any_peer", "reliable")`. Any peer may call it, but the first line, `if not multiplayer.is_server(): return`, means only the host acts on it. The host:

1. reads the sender with `multiplayer.get_remote_sender_id()`;
2. computes the newcomer's slot with `_slot_for(peer_id)` and spawns the player locally;
3. sends `spawn_player_rpc.rpc_id(peer_id, peer_id, slot)` straight to the newcomer, then `spawn_player_rpc.rpc(peer_id, slot)` to everyone. `_spawn_player` is idempotent (calling it twice for the same peer returns the existing node), so the newcomer receiving both is harmless;
4. loops over `_player_slots` and, for every player already in the game, sends the newcomer a spawn RPC and that player's inventory;
5. sends the newcomer the current map with `world.host_send_world(peer_id)`.

This is a *pull*: the client asks once it knows its connection is ready, rather than the host pushing on `peer_connected` and hoping the newcomer is ready to receive.

**`_on_peer_connected(peer_id)`** — log-only. It prints the connection and does nothing else.

**`_on_peer_disconnected(peer_id)`** — host-only (returns early on clients). Removes the player locally and broadcasts `despawn_player_rpc.rpc(peer_id)` so every peer removes it.

**`_on_connection_failed()` / `_on_server_disconnected()`** — call `_go_offline()` and show a message. (Setting the peer to `null` instead would break solo: `is_server()` would return false, so nothing would approve your own clicks.) On server disconnect the client also disables world input and returns to the menu. It also deletes every `Player` node empties `_player_slots`, and calls `world.reset()`, so nothing is left over whether the player hosts, joins or plays solo next. The players are deleted directly with `queue_free()`, not through an RPC: each client cleans up its own copy, and there is no network left to send on.

**`spawn_player_rpc(peer_id, slot)`** — `@rpc("authority", "reliable")`. `Main`'s authority is the host, so only the host may call it; every peer runs it and spawns that player via `_spawn_player`. The slot travels with the RPC so every peer puts the player on the same tile.

**`despawn_player_rpc(peer_id)`** — the same pattern for removal.

**`_spawn_player(peer_id, slot = -1)`** — creates one `Player` node:

1. `players_root.get_node_or_null(str(peer_id))` checks whether this peer already has a node (named by its peer id). If so, it returns the existing one — the idempotency that makes double delivery safe.
2. `Player.new()` creates the node. `player.name = str(peer_id)` names it after the peer id so it can be found again; `world.gd` finds players the same way (`"Players/%d" % peer_id`).
3. `player.set_multiplayer_authority(peer_id)` makes this peer the player's owner. Only the owner reads input and moves this player.
4. `player.body_color = Player.COLORS[peer_id % Player.COLORS.size()]` picks one of six colours. Modulo is safe for any peer id, and every peer computes the same colour for the same id.
5. If no slot was passed, `_slot_for(peer_id)` supplies one. `player.player_name = "Player %d" % (slot + 1)` — slot 0 is "Player 1".
6. `Vector2i(31 + slot % 3, 31 + slot / 3)` is the spawn tile, near the centre of the 64×64 map, offset by slot so players do not stack. `world.tile_to_world_center(...)` converts it to pixels.
7. `players_root.add_child(player)` puts the node in the tree, which runs the player's `_ready()` (collision, name tag, camera for the owner).
8. **If this is our own player** (`player.is_multiplayer_authority()`), its `inventory_changed` signal is connected to `ui.set_inventory`, and its starting totals are shown, so the HUD shows our wood and stone and nobody else's. This check comes after `add_child` because `is_multiplayer_authority()` needs the node to be in the tree.
9. The slot is recorded in `_player_slots`, and the spawn is logged.

**`_slot_for(peer_id)`** — the peer's slot from `_player_slots`, or the lowest free slot if it has none yet. A player keeps their slot even when others leave, so two players can never share a name or a spawn tile. Only the host's answer is authoritative; clients use the slot the host sends them.

**`_despawn_player(peer_id)`** — erases the id from `_player_slots`, which frees the slot, and calls `queue_free()` on the node.

---

## world.gd

The map and the rules for changing it. It owns the tile grid, the collision bodies, the building table, all the drawing, mouse and 1–4 key input, and the host-side checks for gathering, building and removing. It knows about players only to look one up (for inventory and the occupancy check), and nothing about the menu.

**Signals.**

- `selection_changed(label: String)` — fired when keys 1–4 change the selected building. `main.gd` connects it to the HUD.
- `notice(text: String)` — fired when the host sends this peer a message (`notice_rpc`). `main.gd` connects it to the toast line.

**Constants and state.**

- `const TILE_SIZE: int = 32` — each tile is 32×32 pixels. `MAP_WIDTH` and `MAP_HEIGHT` are 64, so the world is 2048×2048 pixels.
- `const WORLD_SEED: int = 20261206` — the fixed random seed every peer generates the world from.
- `TREE_COUNT = 60`, `ROCK_COUNT = 30`, `FLOWER_COUNT = 40`, `SPAWN_CLEAR_RADIUS = 4`.
- `enum Tile { GRASS, TREE, ROCK, BLOCK, FLOWER, FLOOR, STONE_BLOCK, FENCE }` — the tile types. `BLOCK` is the Wood Wall (the milestone-1 brown block). New types were appended at the end so the older values kept their numbers.
- `GATHER_AMOUNT = 3` (per tree or rock), `REFUND_AMOUNT = 1` (per removed building).
- `const BUILDINGS` — the building menu, one dictionary per key:

  | Key | `name` | `tile` | `resource` | `cost` | `solid` |
  |---|---|---|---|---|---|
  | 1 | Wood Wall | `BLOCK` | wood | 2 | true |
  | 2 | Wood Floor | `FLOOR` | wood | 1 | false |
  | 3 | Stone Wall | `STONE_BLOCK` | stone | 2 | true |
  | 4 | Fence | `FENCE` | wood | 1 | false |

  This single table drives the cost check, the HUD text, whether a tile gets a collision body, and what a removal refunds. Adding a building means adding a row and a drawing case.
- `var grid: Dictionary` — maps a tile (`Vector2i`) to a `Tile` value. This dictionary is the world's entire state.
- `var solid_bodies: Dictionary` — maps a tile to its `StaticBody2D`, so a body can be found and freed when its tile is cleared.
- `var input_enabled: bool` — false until the game starts, so clicks on the menu do nothing.
- `var selected_building: int` — index into `BUILDINGS` for what left-click builds. Local only: it is just this player's choice. It is sent along with each build request and the host checks it.

**Generation.** `_ready()` calls `_generate()`, which fills the grid with grass, scatters trees, rocks and flowers with a seeded `RandomNumberGenerator`, then adds a solid body for every tree and rock. `_scatter(...)` skips tiles that are not grass, keeps a Manhattan-distance radius around the centre spawn clear (`absi(dx) + absi(dy) <= 4`), and gives up after `count * 20` attempts so it cannot loop forever. `reset()` removes every solid body and generates the starting map again.

**`_add_solid_body(tile)`** — creates a `StaticBody2D` at the tile's centre with a 32×32 `RectangleShape2D`, adds it as a child of the world, and records it in `solid_bodies`. It does nothing if the tile already has a body, because the first one would be forgotten and stay behind as an invisible wall. A `StaticBody2D` does not move; it exists so the player's `move_and_slide()` collides with it. Trees, rocks, Wood Walls and Stone Walls get one. Grass, flowers, floors and fences do not — that is all "walkable" means here.

**Small helpers.**

- `tile_to_world_center(tile)` / `world_to_tile(world_pos)` convert between tiles and pixels. `is_inside(tile)` is a bounds check. `get_tile(tile)` reads the grid with grass as the default.
- `get_selected_label()` — HUD text for the selection, e.g. `"Wood Wall (2 wood)"`. `_select_building(index)` sets the selection and fires `selection_changed`.
- `_building_for_tile(tile_type)` — the `BUILDINGS` row that builds this tile type, or an empty dictionary for anything players did not build.
- `_is_solid(tile_type)` — true for trees, rocks, and buildings whose row says `solid`.
- `_player_for_peer(peer_id)` — the `Player` node named after that peer id, or `null`.

**Checks (the host is the one whose answer counts).**

- `_is_placeable(tile, solid = true)` — inside the map, currently grass or flower, and — only for a solid building — no player standing on it. The occupancy rule exists so nobody gets walled in, so floors and fences may go under someone's feet.
- `_is_occupied(tile)` — loops over the `Players` children (`get_parent().get_node_or_null("Players")` reaches the sibling container) and checks whether any stands on this tile. On the host, a remote player's position can be around 50 ms old; that is fine here.
- `_is_gatherable(tile)` — the tile is a tree or a rock.
- `_is_removable(tile)` — the tile is something players built (it has a `BUILDINGS` row). Trees, rocks and flowers cannot be removed.

**Step 1 — requests.** Three RPCs, all `@rpc("any_peer", "call_local", "reliable")`. Clients only ever send them to the host (`rpc_id(1, …)`), and each starts with `if not multiplayer.is_server(): return`. `call_local` lets the host's own clicks (and solo mode) use the same path: the host sending a request to itself is just a local function call. `multiplayer.get_remote_sender_id()` is the peer that clicked. Godot fills it in from the connection, so a client cannot fake it.

- `request_gather_rpc(tile)` — finds the sender's player and checks the tile is a tree or rock. Then it gives the sender `+3` wood or stone (`player.host_add_resource`), broadcasts `apply_clear_rpc(tile)`, and calls `_schedule_regrow(tile, tile_type)`.
- `request_place_rpc(tile, building_index)` — range-checks the index, because it came from a client. Checks `_is_placeable(tile, solid)` and whether the sender can afford the building. If not, it sends just that peer `notice_rpc` ("Not enough wood — Wood Wall needs 2.") and stops. Otherwise it charges the cost and broadcasts `apply_place_rpc(tile, tile_type)`.
- `request_remove_rpc(tile)` — checks the tile is removable, refunds 1 of the building's resource to the sender, and broadcasts `apply_clear_rpc(tile)`.

The order inside each request matters a little. The host's own copy changes immediately (`call_local`), so if two requests for the same tree arrive back to back, the first one turns it to grass and the second finds nothing to gather.

**Step 2 — results.** Four RPCs, all `@rpc("authority", "call_local", "reliable")`. `World`'s multiplayer authority is the host, so Godot refuses these from a client: the host's log shows `RPC 'apply_place_rpc' is not allowed … authority is 1`. Peers apply them without re-checking, because the host already decided.

- `apply_place_rpc(tile, tile_type)` — sets the grid, adds a solid body if the type is solid, and redraws.
- `apply_clear_rpc(tile)` — sets the tile back to grass, frees its solid body if it has one, and redraws. Used for both gathering and removing.
- `apply_regrow_rpc(tile, tile_type)` — the reverse of `apply_clear_rpc`: puts the tree or rock back, adds its solid body, and redraws.
- `notice_rpc(text)` — fires the `notice` signal. The host sends it with `rpc_id(peer, …)`, so only that peer sees the message.

**Regrow.** `_schedule_regrow(tile, tile_type)` runs on the host only, as the last line of `request_gather_rpc`.

- `await get_tree().create_timer(60.0).timeout` pauses this one function call for 60 seconds while the game carries on. (`get_tree()` is Godot's scene tree, nothing to do with the trees on the map.) Each gathered tile has its own paused call, which remembers its own `tile` and `tile_type`.
- `while not _is_placeable(tile):` checks whether someone has built on the tile or is standing on it. If so, it waits 5 seconds and checks again, so a blocked tile regrows within 5 seconds of being freed.
- `apply_regrow_rpc.rpc(tile, tile_type)` then regrows it on every peer. Clients have no timers of their own, so they cannot drift.

The waits live only in memory: a paused function cannot be saved to a file. Saving the town will need a list of tiles and times instead.

**Late joiners.** `host_send_world(peer_id)` packs the host's grid into a `PackedByteArray` (one byte per tile, row by row) and sends it to one peer. `receive_world_rpc(tiles)` — `@rpc("authority", "reliable")` — replaces that peer's whole map: it frees every old collision body, fills the grid, and adds a body for each solid tile. Reliable RPCs arrive in order, so a change made just after the map was sent is applied on top of it, never lost.

**`_unhandled_input(event)`** — all world input, in one place.

- Keys: a key press (not a key-repeat echo) whose `physical_keycode` is `KEY_1`…`KEY_4` selects building 0–3. `physical_keycode` is the key's physical position, so this works on any keyboard layout.
- Mouse: the click is converted to a tile with `world_to_tile(get_global_mouse_position())` (the mouse position in world coordinates, camera included). A left-click on what *this peer's* map shows as a tree or rock sends `request_gather_rpc`; anything else sends `request_place_rpc` with the selected building. A right-click sends `request_remove_rpc`. The local map only picks which request to send. If it is out of date, the host's check catches it.

**`_draw()`** — draws the whole map, tile by tile. Grass is a two-shade checkerboard (`_grass_color`). Flowers are grass plus three coloured dots. Trees are a trunk and a three-circle canopy. Rocks are a grey polygon. The Wood Wall is a brown square with a lighter top edge and a dark outline. In `draw_rect(rect, colour, false, 2.0)`, `false` means "outline only" and `2.0` is the line width. The Wood Floor is light planks with no outline, so it reads as flat. The Stone Wall is a grey square with brick seams. The Fence is grass with two posts and two rails. `_draw()` runs again whenever an apply RPC calls `queue_redraw()`.

---

## player.gd

One player's avatar. `main.gd` creates it with `Player.new()`; it is never placed in the scene file. It draws itself, reads movement input and carries the camera (for its owner), sends and receives positions, and holds the inventory the host sends it.

**Declarations.**

- `class_name Player` and `extends CharacterBody2D`. A `CharacterBody2D` is Godot's physics body for player-controlled movement: it has a `velocity` property and a `move_and_slide()` method that moves it while colliding with `StaticBody2D` shapes.
- `SPEED = 220.0` pixels per second.
- Movement-sync constants: `SYNC_INTERVAL = 0.05` (send position 20 times a second), `LERP_SPEED = 15.0` (how fast a remote figure glides toward its latest position), `SNAP_DISTANCE = 200.0` (further than this, jump instead of gliding).
- `COLORS` — six colours; `main.gd` picks one per player by peer id.
- `signal inventory_changed(wood, stone)` — fired on every peer when the host sends this player's new totals. `main.gd` connects it to the HUD for the local player only.
- `body_color` and `player_name` — set by `main.gd` before the node enters the tree.
- `wood` and `stone` — the inventory. On the host these are the real numbers; everywhere else they are a read-only copy.
- `_target_position` (the latest position received, used only for remote players) and `_sync_timer` (time since the last broadcast).

**`_ready()`** — builds the node from code:

1. **Collision.** A 24×28 `RectangleShape2D`, shifted 2 pixels down so the head can overlap the tile above. `motion_mode` is set to floating, Godot's mode for top-down games; the default is for platform games, and it made a player ride along on whoever was below them. Players sit on collision layer 2 and only collide with layer 1 (trees, rocks and walls), so they pass through each other.
2. **Name tag.** A `Label` with `player_name` above the head. As a child of a `Node2D` it is drawn in world space, so it follows the player.
3. **Camera — owner only.** `if is_multiplayer_authority():` creates a `Camera2D`, enables smoothing, clamps it to the 2048×2048 map with `limit_*`, and makes it current. Remote players get no camera, which is why each window shows the world from its own character.
4. `_target_position = position` — so a remote player starts at its spawn instead of gliding in from (0, 0).

**`_physics_process(delta)`** — two branches.

- **Owner:** builds a direction from WASD / arrows (`Input.is_physical_key_pressed`), normalizes it so diagonals are not faster, sets `velocity`, and calls `move_and_slide()`. Then every `SYNC_INTERVAL` seconds it sends its position with `receive_position_rpc.rpc_id(...)` to each peer in `_joined_peers()`. Someone still joining is skipped, because they haven't created this player yet.
- **Everyone else:** never calls `move_and_slide()` — only the owner simulates this body. If the figure is more than 200 px from `_target_position` it snaps there; otherwise it moves `position.lerp(_target_position, delta * 15)`, a fraction of the remaining gap each tick. That eases the figure toward each new update instead of jumping 50 ms at a time.

**Stepping aside.** Players can walk through each other, so someone could stop right on top of a friend. `_step_aside(delta, walking)` moves them apart. Like all movement, it runs only on the owner's game, so each player only ever moves themselves.

- Whoever walked in slides out after `STEP_ASIDE_DELAY` (1 second) of standing still. Pressing a movement key cancels it.
- If that player is stuck, or nobody walked in (both spawned on one tile), the other waits act as a backup: 2 seconds for the player with the higher peer id, 3 for the other. Different waits stop both from moving at once.
- `_way_out(other)` picks the shortest of the four directions that isn't blocked by a wall. If every direction is blocked, nobody moves.
- `_player_overlapping(at)` compares positions with `BODY_SIZE`. It can't use collisions, because players no longer collide with each other.

**`receive_position_rpc(new_position)`** — `@rpc("any_peer", "call_remote", "unreliable")`.

- `any_peer`, because the sender is whichever peer owns this player.
- The first check, `get_remote_sender_id() != get_multiplayer_authority()`, drops positions from anyone but the owner.
- The second, `is_multiplayer_authority()`, means the owner ignores positions about itself.
- `unreliable`, because a lost packet is replaced 50 ms later.
- It only stores `_target_position`; `_physics_process` does the moving.

Why an explicit RPC instead of Godot's `MultiplayerSynchronizer`: the original code used a synchronizer and movement silently failed to replicate. A synchronizer gives you nothing to print or inspect. With an explicit RPC you can print every send and every receive and see exactly where it stops. `MOVEMENT-FIX-NOTES.md` has the full story.

**Inventory.**

- `has_resource(resource, amount)` — whether `wood` (or `stone`) is at least `amount`.
- `host_send_inventory(peer_id)` — host only. Sends this player's current totals to one peer, for someone who has just joined.
- `host_add_resource(resource, amount)` — host only (returns early elsewhere). Computes the new totals (a negative amount spends) and sends them with `receive_inventory_rpc` to the host itself and to each peer in `_joined_peers()`.
- `receive_inventory_rpc(new_wood, new_stone)` — `@rpc("any_peer", "call_local", "reliable")`. It ignores any sender that is not the host (`!= MultiplayerPeer.TARGET_PEER_SERVER`, which is 1), stores the totals, and fires `inventory_changed`. Three choices in it:
  - **Why not `"authority"` mode:** a Player's authority is its owner, so `"authority"` would let a player set its own wood. The trusted sender for inventory is the host, which this node's authority doesn't describe, so the RPC checks the sender itself.
  - **Why reliable:** an inventory update only happens when something changes, so a lost one would leave the HUD wrong until the next change.
  - **Why full totals instead of "+3":** if an update arrives twice, setting `wood = 5` twice is harmless, but adding 3 twice would be a bug.

  `call_local` updates the host's own copy immediately, so the next request it validates already sees the new totals.

**`_draw()`** — the figure, in the player's local coordinates: a soft shadow, a round body in `body_color`, a head, and two eyes.

---

## ui.gd

The menu and the on-screen text, built entirely in code. It knows nothing about networking or game rules: it announces button presses through signals, and `main.gd` pushes in what to display.

**Declarations.**

- `class_name GameUI` and `extends CanvasLayer` — draws above the world and ignores the camera.
- Three signals: `host_requested`, `join_requested(ip: String)`, `solo_requested`.
- References to the built controls: `_menu`, `_toast_label` (one-line message at the top), `_hint_label` (controls reminder), `_hud_label` (inventory line at the bottom), `_ip_input` (IP text field).
- What the HUD shows: `_wood`, `_stone`, `_selected_text`.

**`_ready()`** calls the four builders: `_build_menu()`, `_build_toast()`, `_build_hint()`, `_build_hud()`.

**`_build_menu()`** — nested containers, like HTML: a `CenterContainer` filling the screen, a `PanelContainer` for the box, a `MarginContainer` for padding, and a `VBoxContainer` stacking the title, subtitle, local-IP line, Host button, join row (`LineEdit` + Join button in an `HBoxContainer`), and Solo button. Each button's `pressed` signal is connected to a small anonymous function that emits this script's signal; `join_requested.emit(_ip_input.text)` passes the IP along.

**`_build_toast()` / `_build_hint()`** — two labels pinned to the top with `PRESET_TOP_WIDE`. The toast shows status and host messages. The hint shows `WASD / arrows: move      1-4: choose building      Left-click: gather / place      Right-click: remove` and starts hidden.

**`_build_hud()`** — a label pinned to the bottom with `PRESET_BOTTOM_WIDE`, hidden until the game starts.

**HUD updates.** `set_inventory(wood, stone)` and `set_selected_building(text)` store the new values and call `_refresh_hud()`, which writes `Wood: 12   Stone: 5   Selected: Wood Wall (2 wood)`. `main.gd` connects these to the local player and the world; the UI never asks anyone for data.

**`show_message(message)`** sets the toast. During play it fades out after `TOAST_SECONDS` (6), using a `Tween` (Godot's tool for changing a value over time); a new message stops the old fade first. On the menu it stays, so an error can't be missed. **`show_game_started(message)`** hides the menu and shows the hint, HUD and message. **`show_menu()`** is the reverse, used on disconnect.

**`_get_local_ip()`** — the first IPv4 address from `IP.get_local_addresses()` that is not loopback, shown in the menu so friends on the same Wi-Fi know what to type. Falls back to `127.0.0.1`.

---

## Known issues

- **A crashed host takes a while to notice.** If the host closes its window, clients return to the menu at once. If the host crashes or is stopped from the Godot editor, clients only find out when the connection times out, which can take from about 5 to 30 seconds.
