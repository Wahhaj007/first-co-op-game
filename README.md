# Cozy Town

A cozy 2D co-op town-builder prototype in **Godot 4.x**. Friends share one
little world, walk around together, and place blocks to start building a
town. No external art assets — every sprite is drawn in code with simple
shapes, so the project is just scripts and one scene.

This is **milestone 1**: movement, a tile world, block placement, and
ENet multiplayer. Gathering resources, a building menu, seasons, and
mobile cross-play come later.

## Requirements

- Godot 4.3 or newer (uses the GL Compatibility renderer, so it runs on
  most hardware).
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
| Left-click | Place a wood block on the clicked tile |
| Right-click | Remove a block you placed |

## How multiplayer works

- Built on Godot's `ENetMultiplayerPeer` — no relay server, no accounts.
- The **host is the authority**: it spawns and despawns player avatars and
  tells everyone else about them. Each player's movement is owned by that
  player's peer and replicated with a `MultiplayerSynchronizer`.
- Block placement is an RPC (`any_peer`, `call_local`, reliable) on the
  shared `World` node, so a click places the block on every connected
  machine at once.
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
world.gd        Tile map generation (fixed seed), drawing, block place/remove + sync
player.gd       CharacterBody2D: WASD movement, camera, name tag, position sync
ui.gd           Host/join menu built in code; shows your local IP
```

## What's next

- **Gathering resources** — chop trees / mine rocks for wood and stone,
  with a simple inventory. Placing blocks should cost resources.
- **Building menu** — pick what to place (wall, floor, fence, torch)
  instead of a single wood block.
- **Seasons / day-night cycle** — a light goal loop (festivals, harvest)
  to give the town a reason to grow.
- **Persistence** — save the town so friends can come back to it.
- **Mobile cross-play** — touch joystick + tap-to-place controls, and
  responsive UI. The project is structured for it: input is read in one
  place (`player.gd` movement, `world.gd` placement), so a touch layer
  can feed the same paths. No touch controls are built yet.
- **Internet play without port forwarding** — relay/NAT traversal.

## Known limitations (milestone 1)

- Trees and rocks are permanent — only player-placed blocks can be removed.
- No inventory or resource costs yet; placing blocks is free.
- No persistence — the world resets when the host closes the game.
- Player movement sync has no interpolation smoothing beyond the
  synchronizer's 50 ms replication interval; on a laggy connection remote
  players may look slightly choppy.
- The host must stay online — if the host quits, everyone disconnects.
