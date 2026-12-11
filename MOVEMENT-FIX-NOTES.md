# Cozy Town — movement-sync fix, 2026-12-06 (evening)

> **Status (2026-12-10): applied and verified — kept as history.**
> Tested with a host and a client on one PC: movement replicates
> smoothly in both directions and solo is unchanged. The debug print
> below was not needed. The "Not verified here" section at the end is
> out of date. Milestone 2 reuses this explicit-RPC pattern for
> inventory. For how the code works today, read `CODE-GUIDE.md`.

Drop-in replacement for **only `player.gd`**. Copy it over the `player.gd`
in your project folder (keep a backup first). Nothing else changes —
apply it on top of the bugfix-2026-12-06 `main.gd` / `world.gd` you
already copied over, not on the original milestone-1 files.

## The bug you reported

Both player figures are now visible after the spawn fix, but when you
move in one client the other client does not show the movement live,
and positions are inaccurate.

## What changed, and why

The old `player.gd` replicated position with a `MultiplayerSynchronizer`
created in code in `_ready()`. That setup looks right on paper —
`.:position`, 20 times a second — but movement did not replicate, and a
synchronizer is a black box: when it silently does nothing, there is
nothing to print or inspect to find out why. Prime suspect is
authority: the synchronizer's data is only sent by the peer that owns
it, and authority is per-node in Godot — setting it on the `Player`
node does not by itself prove the runtime-created synchronizer child
has the same owner on every peer.

This version removes the synchronizer entirely and replaces it with
an explicit broadcast, the fix proposed in chat:

- **Owner (the peer that owns this player):** after `move_and_slide()`,
  every 0.05 s it calls `receive_position_rpc.rpc(position)`.
  `unreliable`, because a dropped packet is superseded 50 ms later.
- **Everyone else:** the RPC stores the position in
  `_target_position`, and `_physics_process` glides the displayed
  player toward it (`lerp`, 15/s). If the gap is over 200 px it snaps
  instead — that covers spawn and the first update, so nobody glides
  in from (0, 0).
- **Safety checks in the RPC:** it ignores packets whose sender is
  not this player's multiplayer authority, and the owner ignores its
  own broadcasts. So only the owning peer can move a player, on every
  peer, by construction.
- **Solo mode is unchanged:** with no multiplayer peer the RPC is
  silently dropped and the local player moves exactly as before.

This is also the system-design lesson from the earlier bugs, applied:
when a hidden mechanism fails silently, replace it with an explicit
one you can observe. If this works, the synchronizer was the culprit.
If movement *still* does not update, the problem is in the spawn/RPC
path itself — and this version lets you prove that in one step (below),
instead of guessing at the synchronizer.

## Test (2 instances on your PC)

1. Copy this `player.gd` over your project's `player.gd`. Keep the
   bugfix `main.gd` / `world.gd` from this morning.
2. Terminal 1: `godot -- --host` — Terminal 2: `godot -- --join=127.0.0.1`
3. Move in one window. The other window should show the figure
   gliding smoothly in the same direction, with no jumps and no lag
   beyond a fraction of a second. Try it in both directions (host
   moves, then client moves) — both directions use the same code
   path now, so both should work.
4. Solo still works: `godot -- --solo`, WASD moves normally.

## If it still does not move

Add one temporary print inside `receive_position_rpc`, just after
the authority check:

```gdscript
print("got pos ", new_position, " from ", multiplayer.get_remote_sender_id())
```

- **No prints at all on the receiving peer:** the RPC is not
  arriving — the problem is in the connection/spawn path, not in
  movement, and the synchronizer was never the issue either.
- **Prints arrive but the figure does not move:** the receiving
  side is broken — check that `_target_position` is being read in
  `_physics_process` (the non-authority branch) and that the node
  you are watching is the remote player, not your local one.
- **Prints arrive on the host but not on the client (or vice
  versa):** one direction's authority is wrong — check
  `get_multiplayer_authority()` for that player on both peers.

Remove the print before moving on.

## Not verified here

No Godot binary in this workspace and the sandbox blocks UDP, same
as milestones 1 and the earlier bugfix — so run the test above on
your PC and tell me what you see. This file was checked by reading
it against the current `player.gd` (same collision, camera, drawing
and input code, only the sync mechanism replaced) and against the
Godot 4 `@rpc("any_peer", "call_remote", "unreliable")` form.
