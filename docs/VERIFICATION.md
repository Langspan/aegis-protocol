# Verification plan

| What | How | Speed |
|---|---|---|
| Format, lint, layers, no comments, sim determinism rules | `tools/check.sh` (also pre-commit, CI, Claude Stop hook) | seconds |
| Rules of the match (deploy, build, harvest, combat, capture, victory) | `tests/test_sim.gd`, drives a `Sim` with Commands, no rendering | ~2 s |
| Lockstep safety | `test_same_seed_and_commands_give_the_same_game` compares `state_hash()` | in tests |
| Map fairness | `test_map_is_mirrored_and_reachable` | in tests |
| The AI can win | `test_ai_beats_a_passive_player` | in tests |
| The real scene works | `tests/test_smoke.gd` loads `main.tscn`, starts a match, AI-vs-AI spectate | in tests |
| Balance and match length | `tools/balance_report.gd`: headless AI-vs-AI per seed | ~1.5 s per match |
| Looks | `tools/screenshot.gd`: renders menu, both bases and an overview to PNGs | ~10 s |
| Feel | Play it, then write the fun log in `GAME_BIBLE.md` | human |

When you add a unit, building or mechanic, add a Sim test for its rule
(e.g. "flak can hit drones", "engineer captures"). When you change balance,
run `balance_report.gd` before and after and note the change in the Game Bible.
