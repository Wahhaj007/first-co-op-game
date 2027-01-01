# Cozy Town — milestone 2: gathering + building, 2026-12-10

Applied on top of the bugfix `main.gd` (bug 1) and the movement-fix
`player.gd`. Changed: `world.gd`, `player.gd`, `ui.gd`, `main.gd`.

## Step 1 result: the movement fix works

Tested with two headless instances (`--host` and `--join=127.0.0.1`)
running a test driver that simulated key presses and logged positions:

- Client walked down 1.5 s: on the host, Player 2 glided from y=1008 to
  y=1264 in about 55 px steps per 0.25 s (220 px/s, walking speed),
  ending on exactly the client's final position.
- Host walked left 1.5 s: on the client, Player 1 glided from x=1008 to
  x=678 the same way.
- `--solo` unchanged. The temporary print was not needed.

## What milestone 2 adds

- Left-click a tree: +3 wood, tree gone. Left-click a rock: +3 stone.
- Keys 1-4 choose what left-click builds:

  | Key | Building | Cost | Solid? |
  |---|---|---|---|
  | 1 | Wood Wall (the old brown block, `Tile.BLOCK`) | 2 wood | yes |
  | 2 | Wood Floor (`Tile.FLOOR`) | 1 wood | no, walkable |
  | 3 | Stone Wall (`Tile.STONE_BLOCK`) | 2 stone | yes |
  | 4 | Fence (`Tile.FENCE`) | 1 wood | no, decoration |

- Right-click removes anything players built and refunds 1 of its
  resource. Trees, rocks and flowers can't be removed.
- Bottom HUD: `Wood: 12   Stone: 5   Selected: Wood Wall (2 wood)`.
- If you can't afford something, the host sends you a toast:
  "Not enough wood — Wood Wall needs 2."

## Design decisions

### 1. Why the host validates everything

In milestone 1, `place_block_rpc` was `any_peer` + `call_local`: whoever
clicked told *every* peer "put a block here", and each peer checked the
tile against *its own* map. That's fine when blocks are free. Once
things cost resources it breaks: a client can lie about its inventory
or just send the RPC without paying. Two peers can also disagree, for
example when two players click the same tree in the same instant and
both believe they got the wood.

So each world change is now three steps:

1. **Request** (`request_gather_rpc` / `request_place_rpc` /
   `request_remove_rpc`): the clicking peer sends it to the host only
   (`rpc_id(1, ...)`).
2. **Validate**: the host checks the tile against *its* map and the
   clicker's inventory, and pays or charges *that* peer (the sender id
   comes from Godot, `get_remote_sender_id()`, not from the client).
3. **Broadcast** (`apply_place_rpc` / `apply_clear_rpc`): marked
   `"authority"`. The World node's authority is the host, so Godot
   itself rejects these from a client. Peers apply them without
   re-checking, because the host has already decided.

There is a single copy of the truth (the host's), so there is nothing to
disagree about. Two clicks on the same tree become two requests in a
queue: the first wins, and the second finds grass and is ignored.

Solo mode and the host's own clicks use the same path. Without a
network this game is peer 1, and `call_local` turns the RPC into a
normal function call. There is no separate "solo" code to keep in sync.

Tested: a client calling `apply_place_rpc` directly gets
`RPC 'apply_place_rpc' is not allowed ... Mode is "authority", authority is 1`
on the host, and the host's map stays unchanged. The cheater only changes its
own screen.

### 2. Why inventory uses explicit RPCs, not a MultiplayerSynchronizer

An earlier draft synced inventory through a synchronizer on the Player
node. That synchronizer was removed in the movement fix. More
importantly, it would have been the wrong *owner*. A synchronizer sends
from the node's multiplayer authority, and a Player's authority is its
*owning peer* (that's what makes movement work). So the owner would
have controlled its own wood count, which is exactly the cheat we want to
prevent.

One Player node has **two kinds of authority**:

| Data | Who owns the truth | Sync |
|---|---|---|
| position | the player's own peer | `receive_position_rpc`, unreliable, 20x/s |
| wood / stone | the host | `receive_inventory_rpc`, reliable, on change |

Godot's built-in `"authority"` mode only knows about the first. So
`receive_inventory_rpc` is `any_peer` and checks the sender itself
(`!= TARGET_PEER_SERVER` → ignore), the same explicit-check pattern as
the movement fix. You can print in it and see every update.

Two more choices in that RPC:

- **Reliable, unlike position.** A position packet is replaced 50 ms
  later, so losing one doesn't matter. An inventory update only
  happens when something changes, so if the last one is lost the HUD stays
  wrong forever.
- **Full totals, not "+3".** If an update arrives twice or late, setting
  `wood = 5` twice is harmless, but adding 3 twice is a bug.

The host's own copy updates immediately (`call_local`), so the next
request it validates already sees the new totals.

### 3. Smaller choices

- **One `BUILDINGS` table** in `world.gd` drives the cost check, HUD
  text, whether a tile is solid, and the refund. Adding a building
  (a torch, say) means adding one line plus a `_draw` case.
- **Floors and fences can go under a player.** The "not on a player"
  rule (bugfix bug 2) exists to stop people getting trapped, so it
  only applies to solid buildings. `_is_placeable` still only allows
  grass and flowers.
- **The client routes, the host decides.** A left-click on what *your*
  map shows as a tree sends a gather request; anything else sends a
  place request. If your map is stale, the host just ignores the request.
- **The selected building is local.** It's only your choice. It travels
  with each place request, and the host range-checks it.
- **Enum order kept.** New tiles are appended, so `Tile.BLOCK` is still 3.
- **`main.gd`: no networking changes.** It only wires signals
  (selection → HUD, host notices → toast, *local* player's inventory →
  HUD) and updates the start messages.

## Your exercise: the regrow timer

> **Done (2026-12-30).** See "Regrow" in `CODE-GUIDE.md` for how it works.
> The text below describes the original stub.

The stub is `_schedule_regrow(tile, tile_type)` in `world.gd`, in the
section marked `REGROW EXERCISE`. It is already called on the host only,
as the last line of `request_gather_rpc`, after the tile is grass on
every peer. The comment block above it lists what regrow has to do and
the decisions to make (where timers live, how to broadcast, what if
someone built on or stands on the tile).

## Test results (headless, test drivers outside the project)

Solo, 16/16 checks pass: wall with 0 wood rejected (no block, no
deduction, toast shown); chop tree → wood 3; mine rock → stone 3; HUD
shows `Wood: 3   Stone: 3`; wall on own tile rejected; keys 2/4/1/3
select correctly; floor and fence have no collision body; wall with
1 wood rejected; stone wall costs 2 stone; right-click refunds 1;
right-click on a tree does nothing. Walking left crossed the floor and
the fence and stopped exactly at the wall's edge.

Host + client: the host chops a tree and the client sees it gone (no
collision body). The client chops a tree → client HUD `Wood: 3`. The
client places a wall → the host sees the wall (with body), and the
host's copy of the client's wood is 1. A second wall with 1 wood is
rejected, with a toast on the client. Both cheats were refused by the
host. Movement still replicates both ways.

Not tested here: real mouse clicks (the driver calls the same request
RPCs the click handler sends) and how the new tiles look. Please click
around in two windows and look at the floor, fence and stone wall.
Regrow is waiting on your timer.

## Known issue found while testing (not fixed)

When the host quits, the client logs
`ERROR: No multiplayer peer is assigned. Unable to get unique ID` from
`player.gd:75` every frame. `_on_server_disconnected` sets the peer to
null but leaves the Player nodes alive, so `is_multiplayer_authority()`
runs with no peer. This bug existed before milestone 2. The fix is a
few lines in `main.gd` (free all players and clear `_player_ids` on
disconnect). Left alone because this milestone said no networking
changes in `main.gd`.
