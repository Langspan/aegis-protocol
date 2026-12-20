## The only way player or AI actions mutate CampaignSim. Plain deterministic data.
class_name CampaignCommand
extends RefCounted

enum Kind { REDEPLOY, PUSH_FRONT, UPGRADE_RAIL, RAISE_DIVISION, END_TURN, RESOLVE_BATTLE }

var kind: Kind = Kind.END_TURN
var nation: String = ""
var division_id: int = -1
var region_id: String = ""
var front_id: String = ""
var template_id: String = ""
var attacker_won: bool = false
var attacker_surv_pct: int = 100
var defender_surv_pct: int = 100


## Moves a division via strategic rail to another friendly region.
static func redeploy(
	actor_nation: String, div_id: int, target_region_id: String
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.REDEPLOY
	cmd.nation = actor_nation
	cmd.division_id = div_id
	cmd.region_id = target_region_id
	return cmd


## Auto-resolves an offensive across front_id using deterministic strength math.
static func push_front(actor_nation: String, target_front_id: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.PUSH_FRONT
	cmd.nation = actor_nation
	cmd.front_id = target_front_id
	return cmd


## Applies the outcome of a real-time Aegis battle to front_id.
static func resolve_battle(
	actor_nation: String, target_front_id: String, won: bool, atk_surv_pct: int, def_surv_pct: int
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.RESOLVE_BATTLE
	cmd.nation = actor_nation
	cmd.front_id = target_front_id
	cmd.attacker_won = won
	cmd.attacker_surv_pct = clampi(atk_surv_pct, 0, 100)
	cmd.defender_surv_pct = clampi(def_surv_pct, 0, 100)
	return cmd


## Upgrades regional rail throughput (+2 capacity) to raise front supply %.
static func upgrade_rail(actor_nation: String, target_region_id: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.UPGRADE_RAIL
	cmd.nation = actor_nation
	cmd.region_id = target_region_id
	return cmd


## Raises a new division of template_id inside an owned friendly region.
static func raise_division(
	actor_nation: String, target_region_id: String, div_template: String = "armored"
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.RAISE_DIVISION
	cmd.nation = actor_nation
	cmd.region_id = target_region_id
	cmd.template_id = div_template
	return cmd


## Ends the current turn, runs deterministic AI nations, pays income and refreshes rail.
static func end_turn(actor_nation: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.END_TURN
	cmd.nation = actor_nation
	return cmd
