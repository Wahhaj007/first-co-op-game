# Cozy Town

A cozy 2D co-op town-builder prototype in **Godot 4.x**. Friends share one
little world, walk around together, and place blocks to start building a
town. No external art assets — every sprite is drawn in code with simple
shapes, so the project is just scripts and one scene.

This is **milestone 2**: movement, a tile world, ENet multiplayer,
gathering wood and stone, and a small building menu with resource costs.
Seasons, persistence and mobile cross-play come later.

## Requirements

- Godot 4.3 or newer; last opened and tested with 4.8 (uses the GL
  Compatibility renderer, so it runs on most hardware).
- No addons, no extra downloads.

## How to open and run

1. Open Godot, click **Import**, and select `project.godot` in this folder.
2. Press **F5** (or the ▶ Run button) to run the main scene.
3. On the menu, pick one:
   - **Host Game** — start a server on port 7777. Your local IP is shown
	 on the menu; friends on the same Wi-Fi join with it.
   - **Join Game** — type the host's IP and click Join.
   - **Play Solo** — walk around and build alone, no networking.

Quick-test launch flags (pass them after `--`):

```sh
godot -- --solo            # skip the menu, straight into solo mode
godot -- --host            # host immediately
godot -- --join=192.168.1.10   # join a host immediately
```

## Controls

| Input | Action |
|---|---|
| WASD / arrow keys | Move |
| 1 / 2 / 3 / 4 | Choose what to build: Wood Wall (2 wood), Wood Floor (1 wood), Stone Wall (2 stone), Fence (1 wood) |
| Left-click a tree / rock | Gather +3 wood / +3 stone |
| Left-click grass or flowers | Build the selected item (costs resources) |
| Right-click | Remove something players built (refunds 1 of its resource) |

## How multiplayer works

- Built on Godot's `ENetMultiplayerPeer` — no relay server, no accounts.
- The **host is the authority**: it spawns and despawns player avatars and
  tells everyone else about them. Each player's movement is owned by that
  player's peer, which broadcasts its position 20x a second with an
  explicit unreliable RPC; other peers glide toward it.
- Every world change is **request → host validates → host broadcasts**.
  A click sends `request_gather_rpc` / `request_place_rpc` /
  `request_remove_rpc` to the host only. The host checks the tile and the
  requester's inventory, pays or charges that player, then broadcasts
  `apply_place_rpc` / `apply_clear_rpc`, which only the host may call.
- Inventories live on each `Player` node. The host owns the numbers and
  pushes full totals to every peer with a reliable RPC that only accepts
  the host as sender.
- The world itself is **not** synced tile-by-tile. It is generated from a
  fixed seed (`WORLD_SEED` in `world.gd`), so every peer builds the
  identical map locally. Only player-placed blocks travel over the network.

### Same Wi-Fi

Host and join with the IP shown on the host's menu. Works out of the box.

### Over the internet

The host needs to forward **UDP port 7777** on their router to their PC,
then friends join with the host's public IP. NAT traversal / relay (e.g.
Steam, Epic Online Services, or a small relay server) is a later
milestone — see "What's next".

## Project structure

```
project.godot   Engine config: 1280x720, 2D, GL Compatibility renderer
main.tscn       Root scene: Main + World + Players container + UI
main.gd         Networking (host/join/solo), player spawn/despawn, launch flags
world.gd        Tile map (fixed seed), drawing, host-validated gather/place/remove
player.gd       CharacterBody2D: WASD movement, camera, name tag, position + inventory sync
ui.gd           Host/join menu, hint line and inventory HUD, built in code
```

Docs:

- `CODE-GUIDE.md` — file-by-file walkthrough of the current code, plus
  the regrow exercise. Start here.
- `MILESTONE2-NOTES.md` — what milestone 2 changed and why.
- `BUGFIX-NOTES.md`, `MOVEMENT-FIX-NOTES.md` — history: the spawn bug
  and the movement-sync bug, and how they were found.

## What's next

- **Seasons / day-night cycle** — a light goal loop (festivals, harvest)
  to give the town a reason to grow.
- **Persistence** — save the town so friends can come back to it.
- **Mobile cross-play** — touch joystick + tap-to-place controls, and
  responsive UI. The project is structured for it: input is read in one
  place (`player.gd` movement, `world.gd` placement), so a touch layer
  can feed the same paths. No touch controls are built yet.
- **Internet play without port forwarding** — relay/NAT traversal.

## Known limitations (milestone 2)

- Trees and rocks don't regrow yet — the timer is a stub in `world.gd`
  (`_schedule_regrow`), left as the milestone 2 exercise.
- Late joiners don't see changes made before they joined (gathered trees,
  buildings): the world is generated from the seed and only later
  changes are sent. Same as milestone 1.
- No persistence — the world resets when the host closes the game.
- The host must stay online — if the host quits, everyone disconnects.
  The client then logs repeated "No multiplayer peer is assigned"
  errors, because players are not cleared on disconnect.
