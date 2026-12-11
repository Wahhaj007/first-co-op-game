# Cozy Town — bug fixes, 2026-12-06

> **Status (2026-12-10): applied and verified — kept as history.** Both
> fixes are in the project. Since then, placement checks have moved to
> the host (milestone 2), so `_is_occupied` now only matters on the
> host, and the regrow exercise has a stub to fill in. For how the code
> works today, read `CODE-GUIDE.md`.

Drop-in replacements for `main.gd` and `world.gd`. Copy both over the
files in your project folder (keep a backup of the originals first).
Nothing else changes. Milestone 2 is still a separate draft — fix
these first, then apply that.

## Bug 1 — joiner has no player figure, camera pans over empty landscape

**Root cause (not just timing):** spawn position was computed from the
peer id:

```gdscript
Vector2i(31 + peer_id % 3, 31 + peer_id / 3)
```

Godot gives clients a *random* positive peer id — only the server is
always 1 (docs: https://docs.godotengine.org/en/4.1/tutorials/networking/high_level_multiplayer.html
— "clients are assigned a random positive integer"). So `peer_id / 3`
was a huge number and the joiner spawned millions of pixels off the
map. The camera's limits clamp the view to the map, so you saw the
landscape panning with WASD while your figure was nowhere in view.
That also explains why the camera moved at all: your player node
existed and was moving — just far off-screen.

**Fix, in `main.gd`:**
- Spawn slot is now connection order (0, 1, 2, …), never the network
  id. The host decides the slot and sends it in `spawn_player_rpc`,
  so every peer spawns that player on the same tile.
- Spawn also flipped from push to pull: the client asks the host for
  its spawn (`request_spawn_rpc`) after `connected_to_server`, instead
  of the host pushing it in `_on_peer_connected`, where the broadcast
  could fire before the newcomer was ready to receive it. The host
  replies directly to the newcomer (`rpc_id`) and broadcasts to
  everyone else; `_spawn_player` is idempotent, so the double delivery
  is harmless.
- Name tag is now `Player 1 / Player 2` (slot + 1) instead of the raw
  random peer id. Colour still comes from the peer id (modulo only),
  which is safe for any id and identical on every peer.

## Bug 2 — client 2 can trap Player 1 by surrounding them with blocks

**Cause:** `_is_placeable` in `world.gd` only checked the tile was
grass/flower. Placed blocks are solid, so nothing stopped a block
landing on a player's tile.

**Fix, in `world.gd`:** `_is_placeable` now also rejects a tile any
player is standing on (`_is_occupied`, which reads the `Players`
children's positions). Each peer checks with its own replicated
positions, so it can be ~50 ms stale on a remote peer — fine here.
Right-click remove still works as the escape hatch.

## Test (2 instances on your PC)

1. Terminal 1: `godot -- --host` — Terminal 2: `godot -- --join=127.0.0.1`
2. Both windows show a player figure near the centre, different
   colours, `Player 1` / `Player 2` tags. Move in one, watch the other.
3. Stand Player 1 on a tile, try to place a block on it from Player 2
   — rejected, no block appears. Place blocks around Player 1 — the
   tile under them stays free, so they can walk out.
4. Quit the joiner, rejoin — it spawns near the centre again, not
   off-map.

Not verified here: no Godot binary in this workspace and the sandbox
blocks UDP, same as milestone 1 — so run the test above on your PC
and tell me what you see. If a figure is still missing, open the
remote scene tree on the joiner and check the `Players` node's
children and their positions; that settles spawn vs. render.

## The system-design lesson in these two bugs

Your instinct was right: this is constraints → options → trade-offs,
written down. These bugs are two instances of the same pattern:

1. **Identity is not an index.** A peer id identifies *who* someone
   is; it was never a valid *where*. Any value that comes from the
   network (ids, timestamps, user input) is untrusted as an array
   index / coordinate until you bound it yourself. Rule of thumb:
   if a value can be large, random, or hostile, map it through your
   own table (here: connection-order slot) before using it.
2. **Push vs. pull is a readiness question.** Pushing state the
   moment a peer connects assumes the receiver is ready. Pulling
   ("I'm connected, send me my spawn") makes readiness explicit —
   the request itself proves the channel works. Same pattern shows
   up everywhere: clients request, servers respond.
3. **Validation lives where the authority lives.** The occupancy
   check in `world.gd` is client-side validation — good UX, not a
   guarantee, because every peer runs it on its own copy. The
   authority check belongs on the host. That's exactly why milestone
   2 moves the placement *cost* check to the host: today any peer
   could place blocks for free, and only the host can stop that.

**One piece to do yourself (per milestone, as agreed):** in
milestone 2, implement the tree/rock regrow timer yourself — a
`Timer` per gathered tile, or one timer sweeping a list of
`{tile, regrow_at}` entries. It's the smallest self-contained piece
of the milestone, and it forces you to touch the exact state
(world grid + solid bodies + RPC) the rest of the system depends on.
