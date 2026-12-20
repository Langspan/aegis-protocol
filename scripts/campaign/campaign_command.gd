## The only way player or AI actions mutate CampaignSim. Plain deterministic data.
class_name CampaignCommand
extends RefCounted

enum Kind {
	REDEPLOY,
	PUSH_FRONT,
	UPGRADE_RAIL,
	RAISE_DIVISION,
	END_TURN,
	RESOLVE_BATTLE,
	INTERDICT_RAIL,
	SET_SANCTIONS,
	QUEUE_PRODUCTION,
	CANCEL_PRODUCTION,
	IMPROVE_RELATIONS,
	OFFER_ALLIANCE,
	SANCTION_NATION,
	REQUEST_REINFORCEMENTS,
	OFFER_CEASEFIRE,
	DEESCALATE,
}

var kind: Kind = Kind.END_TURN
var nation: String = ""
var target_nation: String = ""
var division_id: int = -1
var region_id: String = ""
var front_id: String = ""
var link_id: String = ""
var template_id: String = ""
var queue_index: int = -1
var target_team: int = -1
var sanctions_active: bool = false
var attacker_won: bool = false
var attacker_surv_pct: int = 100
var defender_surv_pct: int = 100
var superweapons_used: int = 0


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


## Applies the outcome of a real-time Aegis battle to front_id (with optional superweapon count).
static func resolve_battle(
	actor_nation: String,
	target_front_id: String,
	won: bool,
	atk_surv_pct: int,
	def_surv_pct: int,
	superweapons: int = 0
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.RESOLVE_BATTLE
	cmd.nation = actor_nation
	cmd.front_id = target_front_id
	cmd.attacker_won = won
	cmd.attacker_surv_pct = clampi(atk_surv_pct, 0, 100)
	cmd.defender_surv_pct = clampi(def_surv_pct, 0, 100)
	cmd.superweapons_used = maxi(superweapons, 0)
	return cmd


## Upgrades regional rail throughput (+2 capacity) to raise front supply %.
static func upgrade_rail(actor_nation: String, target_region_id: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.UPGRADE_RAIL
	cmd.nation = actor_nation
	cmd.region_id = target_region_id
	return cmd


## Spends the actor nation's turn strike to interdict an enemy rail link.
static func interdict_rail(actor_nation: String, target_link_id: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.INTERDICT_RAIL
	cmd.nation = actor_nation
	cmd.link_id = target_link_id
	return cmd


## Toggles coalition-wide sanctions against target_team (cuts enemy imports).
static func set_sanctions(
	actor_nation: String, sanctioned_team: int, active: bool
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.SET_SANCTIONS
	cmd.nation = actor_nation
	cmd.target_team = sanctioned_team
	cmd.sanctions_active = active
	return cmd


## Queues a division of template_id at a friendly factory region to build over N turns.
static func queue_production(
	actor_nation: String, target_region_id: String, div_template: String = "armored"
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.QUEUE_PRODUCTION
	cmd.nation = actor_nation
	cmd.region_id = target_region_id
	cmd.template_id = div_template
	return cmd


## Cancels a queued division at queue_index in a friendly factory region and refunds cost.
static func cancel_production(
	actor_nation: String, target_region_id: String, idx: int
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.CANCEL_PRODUCTION
	cmd.nation = actor_nation
	cmd.region_id = target_region_id
	cmd.queue_index = idx
	return cmd


## Legacy alias routing division raising through regional factory production queues.
static func raise_division(
	actor_nation: String, target_region_id: String, div_template: String = "armored"
) -> CampaignCommand:
	return queue_production(actor_nation, target_region_id, div_template)


## Spends cash and influence to improve bilateral relations with target_nation.
static func improve_relations(actor_nation: String, target: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.IMPROVE_RELATIONS
	cmd.nation = actor_nation
	cmd.target_nation = target
	return cmd


## Offers or demands an alliance with a neutral nation (evaluated deterministically).
static func offer_alliance(actor_nation: String, target: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.OFFER_ALLIANCE
	cmd.nation = actor_nation
	cmd.target_nation = target
	return cmd


## Imposes or lifts bilateral economic sanctions on target_nation (ties into CampaignEconomy).
static func sanction_nation(actor_nation: String, target: String, active: bool) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.SANCTION_NATION
	cmd.nation = actor_nation
	cmd.target_nation = target
	cmd.sanctions_active = active
	return cmd


## Requests an expeditionary division from an allied nation to deploy on a friendly front region.
static func request_reinforcements(
	actor_nation: String, ally_nation: String, target_region_id: String = ""
) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.REQUEST_REINFORCEMENTS
	cmd.nation = actor_nation
	cmd.target_nation = ally_nation
	cmd.region_id = target_region_id
	return cmd


## Offers a local ceasefire on one active front (pauses pushes for 2 turns and lowers escalation).
static func offer_ceasefire(actor_nation: String, target_front_id: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.OFFER_CEASEFIRE
	cmd.nation = actor_nation
	cmd.front_id = target_front_id
	return cmd


## Uses diplomatic hot-line influence to step the global escalation ladder down by 1 level.
static func deescalate(actor_nation: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.DEESCALATE
	cmd.nation = actor_nation
	return cmd


## Ends the current turn, runs deterministic AI nations, ticks production/supply and pays income.
static func end_turn(actor_nation: String) -> CampaignCommand:
	var cmd := CampaignCommand.new()
	cmd.kind = Kind.END_TURN
	cmd.nation = actor_nation
	return cmd
