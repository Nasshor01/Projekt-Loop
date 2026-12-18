# Soubor: res://scripts/resources/EventChoice.gd (NOVÁ VERZE)
class_name EventChoice
extends Resource

@export var choice_text: String = "Pokračovat"
@export_multiline var choice_tooltip: String = ""

@export_group("Cena a Odměny")
@export var cost: EventCost = null
@export var reward: EventReward = null

@export_group("Risk & Reward")
@export_range(0.0, 1.0) var success_chance: float = 1.0
@export var show_success_chance: bool = true
@export var failure_cost: EventCost = null
@export var failure_reward: EventReward = null

@export_group("Speciální Akce")
@export var triggers_combat: bool = false
@export var combat_encounter: EncounterData = null
@export var opens_shop: bool = false
@export var triggers_next_event: String = ""
@export var sets_flag: String = ""

func can_afford() -> bool:
	"""Zkontroluje dostupnost volby"""
	if cost:
		return cost.can_afford()
	return true

func get_full_text() -> String:
	"""Button text: choice name, then cost → reward on one line, so players don't need the tooltip."""
	var text = "[b]" + tr(choice_text) + "[/b]"
	if success_chance < 1.0 and show_success_chance:
		text += " " + TranslationHelper.tr_format("event.choice.success_chance", {"value": int(success_chance * 100)})
	var parts: PackedStringArray = []
	if cost:
		var cost_desc = cost.get_cost_description()
		if cost_desc != "":
			parts.append(cost_desc)
	if reward:
		var reward_desc: String = reward.get_reward_description()
		if reward_desc != "":
			parts.append("[color=#9fe39a]" + reward_desc + "[/color]")
	if not parts.is_empty():
		text += "\n[font_size=21]" + "  →  ".join(parts) + "[/font_size]"
	return text

func get_tooltip() -> String:
	"""Vrátí tooltip text"""
	if choice_tooltip != "":
		return tr(choice_tooltip)
	
	# Automaticky vygeneruj tooltip z rewards
	if reward:
		return tr("event.choice.possible_rewards") + " " + KeywordManager.strip_img_bbcode(reward.get_reward_description())
	
	return ""
