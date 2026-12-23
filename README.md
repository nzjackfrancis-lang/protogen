# Protogen: Rogue Orbit

A Godot 4.3 co-op first-person shooter prototype about human crews fighting a
rogue AI across an orbital station and the planet below.

## The game

- **Co-op PvE:** humans share one authoritative world against rogue AI drones.
  The station is a safe hub; rogue AI enemies are on the planet.
- **Large, connected world:** a 100 × 80 m orbital station sits above a
  600 m-diameter planet. A working space-elevator shaft drops 138 m from the
  station floor to a surface landing pad.
- **Missions:** use a mission terminal on the station or planet to accept the
  ordered campaign:
  1. **Station Inspection** — reach the elevator control point on the safe station. Reward: 150.
  2. **Surface Survey** — ride the elevator and reach the planet landing zone. Reward: 200.
  3. **Planet Patrol** — destroy 8 planet drones. Reward: 250.
- **Money and upgrades:** kills pay 20 each. At a terminal, press `1` for
  Vitality (+25 max health, heals) or `2` for Weapon (+10 damage). Costs scale
  as `100 × (level + 1)`.
- **Server-authoritative:** movement, hitscan, drone AI, elevator calls,
  mission progress, money, and upgrades are all resolved by the server.
  Clients send 30 Hz movement/fire input plus reliable jump/interact and
  progression RPCs. The server sends batched 20 Hz world snapshots.

## Run it

Use Godot 4.3 or newer. On Windows, `run_server.bat` and `run_client.bat`
check the project and parent `.tools/` directories before falling back to a
Godot executable already on `PATH`.

Terminal 1 — dedicated server (headless):

```powershell
godot --headless --path . -- --server --port 9000
```

Terminal 2 — a client (open as many as you like):

```powershell
godot --path . -- --join 127.0.0.1 --port 9000
```

For a remote server, use its LAN/public address as `--join`. Useful options:
`--name "Commander"` on a client, `--port 9001` on both ends.

## Controls

| Input | Action |
|---|---|
| WASD | Move |
| Mouse | Look (click to capture) |
| Left mouse | Fire |
| Shift | Sprint |
| Space | Jump |
| E | Call the elevator at either end; use a mission terminal |
| 1 / 2 | Buy Vitality / Weapon at a terminal |
| Esc | Release mouse |

Players respawn at the station after 3 seconds. Drones respawn at their home
after 12 seconds so the campaign can be replayed.

## Project layout

```
project.godot
scenes/main.tscn
scripts/
  main.gd            Network, server simulation, snapshots, mission events
  world_builder.gd   Station, planet, elevator shaft, terminals, sky
  player_actor.gd    Local / server / remote FPS body
  enemy_actor.gd     Rogue AI drone AI and hitscan damage
  elevator.gd        Server-driven, rideable elevator platform
  hud.gd             Client HUD, crosshair, mission/progression display
  game/
    progression.gd   Money, upgrades, mission state (pure, testable)
    mission_manager.gd  Ordered mission definitions and completion rules
tests/test_runner.gd
```

## Tests

```powershell
godot --headless --script tests/test_runner.gd
```

This exercises base stats, upgrade costs, kill-zone rules, location
completion, duplicate-reward guards, and snapshot round-trips.

## Next

The prototype intentionally proves the loop end to end. Natural extensions:
projectile weapons, pickups, a lobby/matchmaking screen, a planet-side
station, voice chat, and persistent accounts/progression.
