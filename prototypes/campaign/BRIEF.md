# Prototype: how should moving and supplying armies across the world feel?

**Question:** Which strategic map and logistics model wraps Aegis Protocol's real-time battles
best — feeling tense, readable, and modern without drowning the player in spreadsheet micro?

**Shared setup across all 3 variants:**
- Real world coastlines and nation outlines from **Natural Earth 1:110m** (Public Domain, simplified
  into `prototypes/campaign/world_outline.json`, credited in `assets/CREDITS.txt`).
- Dark ops-room map with mouse-wheel zoom, right/middle-drag pan, and quick theater jump buttons
  (`World`, `E. Europe`, `Mid East`, `E. Asia`).
- **6 nations** in two coalitions: **United States, Poland, Ukraine** (Blue) vs **Russia, Iran,
  China** (Red), active across **3 theaters** (Eastern Europe, Middle East, East Asia) plus global
  US hubs (`Norfolk`, `San Diego`, `Guam`).
- Turn-based economy tick (income from owned cities, oil fields, ports, airbases), click-to-move
  armies, placeholder strength-based battle resolution (later hands off to a real Aegis RTS match),
  and AI nations that move, fight, and invest every turn.

## The 3 Variants

| | Variant | Scene | How movement & logistics work | What it tests |
|---|---|---|---|---|
| A | **Rail Network** | `rail_network.tscn` | Armies move along real road/rail/sea edges (3 MP/turn: rail = 1 MP = 3× speed, sea = 2 MP, road = 3 MP). Supply traces via BFS from capitals/hubs along friendly edges; severing a junction leaves pockets **CUT OFF** (`-15` str/turn, 65% combat strength). | Does graph maneuver + cutting rail chokepoints (e.g. Rzeszów, Lviv, Basra, Kaliningrad) create sharp, readable strategic decisions? |
| B | **Supply Range** | `supply_range.tscn` | Same real-world nodes and edges, but supply is projected in glowing circular bubbles (`11.0°` radius) around Capitals and **Supply Depots** (`$180` to build). Active **Convoy Routes** link depots to armies; enemy armies near a convoy **RAID** it (`-12` str/turn). | Does building forward logistics hubs and defending exposed convoy corridors feel more tactical and expeditionary than graph connectivity? |
| C | **Fronts** | `fronts.tscn` | 15 operational theater regions with dynamic glowing **Front Lines** between opposing territories. Armies rail-redeploy between friendly regions; regional **Rail Capacity** (`$200` to upgrade) feeds a per-front **Supply %** gauge. Pushing a front to 100% captures the region. | Does abstracting per-city moves into theater fronts and rail throughput reduce map micro while keeping strategic momentum clear? |

## How to run

```sh
# Play each variant directly:
godot --path . prototypes/campaign/rail_network.tscn
godot --path . prototypes/campaign/supply_range.tscn
godot --path . prototypes/campaign/fronts.tscn

# Render overview + theater screenshots of all 3 variants:
godot --path . -s res://prototypes/campaign/shots.gd -- /tmp/campaign_shots
```

**Controls:** Left-click selects an army, node, region, or front; left-click a glowing ring/region
to move or redeploy; mouse wheel zooms; right/middle-drag pans; top bar jumps between theaters,
runs variant actions (`Reinforce`, `Raise`, `Build Depot`, `Push Front`, `Upgrade Rail`), and ends
the turn.

## Keep / Kill signals

- **Keep signals:** You immediately spot *which* city or chokepoint matters most for the next Aegis
  battle; cutting enemy logistics feels clever and fair; zooming across theaters stays clean and
  legible at a glance.
- **Kill signals:** Moving armies feels like sliding tokens on an empty board; supply rules feel
  opaque or visually noisy; too many small clicks delay getting into the real-time RTS battles.

## Recommendation: **Variant A (Rail Network) + selective ideas from B**

**Pick Variant A (`rail_network.tscn`) as the foundation for `scripts/campaign/`:**

1. **Best match for Aegis Protocol's battle hand-off.** In A, every attack targets a *specific real
   place* (Kharkiv, Basra Oil, Taipei, Kaliningrad, Bandar Abbas) — directly mapping 1:1 to a
   real-place Aegis RTS battle map (`docs/CAMPAIGN.md`). Variant C's abstract regions blur *where*
   the battle happens.
2. **Cleanest readability at world and theater zoom.** Glowing cyan rail corridors vs warm amber
   roads vs red severed lines read immediately without overlapping radar circles (which get busy in
   Variant B when several nations share a tight theater like Eastern Europe or the Persian Gulf).
3. **High-leverage, low-micro logistics.** One single rule ("trace friendly rail/road back to a
   capital or major hub") creates instant modern-warfare drama — isolating Kaliningrad, defending
   Rzeszów → Lviv → Kyiv, or cutting Iran's rail to Basra — with zero tedious depot-placing clicks.
4. **What to borrow from B and C later:**
   - From **B**: allow building a forward **Supply Depot** (or capturing a Port/Airbase) as a
     secondary supply source for overseas amphibious invasions (e.g. Pacific island hopping), and
     let air/naval raids interdict a specific rail/sea edge for 1 turn.
   - From **C**: show a **rail throughput / capacity** cap per corridor later if armies start
     doom-stacking on a single node.
