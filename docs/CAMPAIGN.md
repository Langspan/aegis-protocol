# Campaign: the world war layer (decided 2026-12-19)

Decided with the user after the Systemic War comp (`docs/COMP_SYSTEMIC_WAR.md`):

- **Structure: the campaign wraps skirmish.** A turn-based strategic world map. Moving an
  army into an enemy-held place starts a real-time Aegis battle (base building, oil, the
  full roster) on a map of that place. The battle result changes the world map. Skirmish
  mode stays exactly as it is.
- **Whole world**, several theaters (Middle East, Eastern Europe, East Asia, ...).
- **Many nations**, each with its own real roster. 150+ unique units in total.

## The strategic layer

| System | What it means here | Feeds the battle |
|---|---|---|
| World map | Real cities, oil fields, ports, airbases and borders as nodes, joined by real **roads and rail** | Each node has a battle map (real-place maps; seeded until hand-made) |
| Logistics | Armies move along roads and rail; rail is fast and carries more; supply flows from depots along the network and can be cut | Starting credits, reinforcements, units allowed in |
| Economy | Each nation: GDP, oil income, industry (what it can build domestically), imports that can be cut by sanctions/blockade, war debt | Unit availability and cost |
| Production | Factories turn money into units over turns; some units need imports or allies | Which units you bring |
| Diplomacy | Relations, alliances, sanctions, an escalation ladder from pressure to open war; nuclear powers end the game if pushed too far | Who fights whom, allied reinforcements |
| Armies | Real formations (brigades/divisions) made of the roster units, with experience | The force you start the battle with |

## Order of work (each step playable, each with tests)

1. Prototypes in `prototypes/campaign/` (3 variants of map + logistics feel), pick the fun one.
   **Decided 2026-12-20: C, Fronts** (`prototypes/campaign/fronts.tscn`). The world is split into
   operational theater regions with front lines between opposing regions. Armies redeploy by rail
   between friendly regions; each region's rail capacity feeds a per-front supply %; pushing a front
   to 100% captures the region. Chosen over A (Rail Network) and B (Supply Range) because it keeps
   strategic momentum readable with the least map micro. Rail cuts and convoy raids from A/B can
   return later as front modifiers.
2. **Done (2026-12-20): Campaign Milestone 1 (Fronts).**
   - Deterministic integer campaign sim in `scripts/campaign/` (`CampaignSim`, `CampaignCommand`,
     `CampaignWorldData`, `CampaignFronts`, `CampaignAi`, `CampaignBattle`, `CampaignSerializer`):
     6 nations (US, Poland, Ukraine vs Russia, Iran, China), 15 theater regions across Eastern
     Europe, Middle East and East Asia, seeded RNG, `state_hash`, and `SaveData`/`SaveStore`
     persistence.
   - Dark ops-room map view in `scripts/ui/campaign/` (`CampaignMapCanvas`, `CampaignMapDraw`,
     `CampaignBattleDialog`, `CampaignScreen`) using `assets/campaign/world_outline.json` (Natural
     Earth 1:110m Public Domain), `UiTheme` styling, `ZoomInput` wheel/pinch/two-finger zoom, drag
     pan, click-to-redeploy, rail upgrades, division raising, and `StartMenu` New/Continue entry.
   - Battle hand-off (`CampaignBattle` ↔ `Main.start_campaign_battle` / `finish_campaign_battle`):
     pushing a contested front offers **Fight this battle** (launches a real Aegis skirmish on the
     region's hand-made map or seeded biome with division-derived credits and unit allowlists) or
     deterministic **Auto-resolve**; battle win/loss and surviving force value return to move the
     front (capturing at 100%).
   - Deterministic AI turns (`CampaignAi`: rail upgrades, rear reserve redeployment, raising
     divisions, pushing the weakest enemy front). Guarded by `tests/test_campaign.gd` and
     `tools/campaign_bot.gd`.
3. **Done (2026-12-20): Campaign Milestone 2 (Logistics, National Economy, Production & Readability).**
   - **Road & rail logistics (`CampaignLogistics`):** adjacent regional rail links trace BFS supply
     paths back to friendly capitals and ports; enemy fronts reaching 100% on a junction region cut
     the link, and cut-off regions lose supply % each turn (with attrition at low supply) while
     rendering as broken/red rail lines on the map. Each nation also gets a per-turn **Interdict
     Rail** strike (`CampaignCommand.interdict_rail`) to sever an enemy rail corridor.
   - **National economy (`CampaignEconomy` + Nation Economy panel):** pure integer GDP, oil income
     from Gulf (`Arabian Gulf`, `Western Iran`), Caspian (`Southern Russia`) and Siberia (`Russian
     Far East`), industry level from factories, and imports; coalition-wide **Sanctions** (usable
     by both player and deterministic AI) cut enemy coalition imports by 65% and feed turn income.
   - **Factory production (`CampaignProduction` + Production Queue panel):** replaces instant
     division raising with regional factory queues building 5 division types (`mechanized`,
     `armored`, `air_assault`, `air_defense`, `artillery`) over N turns in parallel slots with
     cancel refunds; losing a factory region immediately halts its queue.
   - **World-zoom readability (`CampaignMapDraw`):** region labels scale smoothly with zoom
     (minimum 12 px / 11 px on-screen sizes), hiding individual division chips and front boxes at
     world zoom in favor of one clean per-region strength + supply badge.
   - **Save migration (`SaveData` v3 + `CampaignSerializer` v2):** Milestone-1 saves auto-migrate
     cleanly; Milestone-2 saves preserve exact `state_hash()`. Guarded by `tests/test_campaign_m2.gd`
     and the 8-step real-input `tools/campaign_bot.gd`.
4. Nations and roster scale-up toward 150+ units (data-driven roster, national variants), then
   diplomacy escalation ladder.
5. Real-place battle maps for key nodes.
