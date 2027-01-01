extends RefCounted
## Achievement catalog for Logophilia Operator / Galore.
## Mirrors docs/ACHIEVEMENTS.md (source of truth for names/points/editions).
## Play Games achievement IDs are assigned by Play Console after creation and
## belong in the platform adapter, not in game logic.

const FREE_ONLY: Array[String] = [
	"ach_seven_lives_remaining",
	"ach_platinum_free",
]
const GALORE_ONLY: Array[String] = [
	"ach_completionist_galore",
	"ach_platinum_galore",
]
const PLATINUM_FREE: String = "ach_platinum_free"
const PLATINUM_GALORE: String = "ach_platinum_galore"
const TIER_FIRST_KEYS: Dictionary = {
	"common": "ach_tier_common_first",
	"uncommon": "ach_tier_uncommon_first",
	"rare": "ach_tier_rare_first",
	"epic": "ach_tier_epic_first",
	"legendary": "ach_tier_legendary_first",
}
const TIER_ALL_KEYS: Dictionary = {
	"common": "ach_tier_common_all",
	"uncommon": "ach_tier_uncommon_all",
	"rare": "ach_tier_rare_all",
	"epic": "ach_tier_epic_all",
	"legendary": "ach_tier_legendary_all",
}
const TIERS: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]

const CATALOG: Dictionary = {
	"ach_meet_frank": {
		"name": "Meet Frank",
		"description": "Visit the Home screen.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_common_first": {
		"name": "Common: First Steps",
		"description": "Solve your first Common level without using Frank.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_uncommon_first": {
		"name": "Uncommon: First Steps",
		"description": "Solve your first Uncommon level without using Frank.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_rare_first": {
		"name": "Rare: First Steps",
		"description": "Solve your first Rare level without using Frank.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_epic_first": {
		"name": "Epic: First Steps",
		"description": "Solve your first Epic level without using Frank.",
		"points": 40,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_legendary_first": {
		"name": "Legendary: First Steps",
		"description": "Solve your first Legendary level without using Frank.",
		"points": 50,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_common_all": {
		"name": "Common: All Clear",
		"description": "Solve every Common level in the current edition without using Frank.",
		"points": 50,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_uncommon_all": {
		"name": "Uncommon: All Clear",
		"description": "Solve every Uncommon level in the current edition without using Frank.",
		"points": 60,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_rare_all": {
		"name": "Rare: All Clear",
		"description": "Solve every Rare level in the current edition without using Frank.",
		"points": 70,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_epic_all": {
		"name": "Epic: All Clear",
		"description": "Solve every Epic level in the current edition without using Frank.",
		"points": 90,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_legendary_all": {
		"name": "Legendary: All Clear",
		"description": "Solve every Legendary level in the current edition without using Frank.",
		"points": 100,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_completionist_free": {
		"name": "Free Completionist",
		"description": "Solve every level in the free edition level set without using Frank.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_completionist_galore": {
		"name": "Galore Completionist",
		"description": "Solve every level in Logophilia Operator Galore without using Frank.",
		"points": 20,
		"state": "Revealed",
		"edition": "galore",
	},
	"ach_first_vault": {
		"name": "Into the Vault",
		"description": "Vault your first level.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_vaulted_solved": {
		"name": "Second Chance",
		"description": "Solve a level after vaulting it.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_smartass": {
		"name": "Smartass",
		"description": "Solve a level that has losing states without using Frank.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_all_six_genres": {
		"name": "Polymath",
		"description": "Solve a level that uses all six genres without using Frank.",
		"points": 40,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_squeaky_clean": {
		"name": "Squeaky Clean",
		"description": "Solve 10 different levels without using Frank.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_better_call_frank": {
		"name": "Better Call Frank",
		"description": "Use Frank's hint for the first time.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_first_song_skip": {
		"name": "Next Track",
		"description": "Skip a song with the next song button.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_cosmopolitan": {
		"name": "Cosmopolitan",
		"description": "Change the language.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_introvert": {
		"name": "Introvert",
		"description": "Mute the sound effects in Settings.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_researcher": {
		"name": "Researcher",
		"description": "Scroll to the end of both the Godot License and Credits pages.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_old_school": {
		"name": "Old School",
		"description": "Try the C=64 or ZX Spectrum theme.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_curiosity_killed_the_cat": {
		"name": "Curiosity Killed the Cat",
		"description": "Open any external link.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_good_student": {
		"name": "Good Student",
		"description": "View all three instruction pages.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_polyglot": {
		"name": "Polyglot",
		"description": "Try every available language.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_both_eras": {
		"name": "Older School",
		"description": "Try both the C=64 and ZX Spectrum themes.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_soundtrack_downloaded": {
		"name": "The Ultimate Soundtracker",
		"description": "Download the first soundtrack track from the API.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_seven_lives_remaining": {
		"name": "Seven Lives Remaining",
		"description": "Open a link from an announcement.",
		"points": 10,
		"state": "Revealed",
		"edition": "free",
	},
	"ach_platinum_free": {
		"name": "Operator Platinum",
		"description": "Unlock every achievement available in Logophilia Operator.",
		"points": 20,
		"state": "Revealed",
		"edition": "free",
	},
	"ach_platinum_galore": {
		"name": "Galore Platinum",
		"description": "Unlock every achievement available in Logophilia Operator Galore.",
		"points": 40,
		"state": "Revealed",
		"edition": "galore",
	},
}


static func has_key(key: String) -> bool:
	return CATALOG.has(key)


static func all_keys() -> Array[String]:
	var out: Array[String] = []
	for key in CATALOG.keys():
		out.append(str(key))
	return out


static func is_platinum(key: String) -> bool:
	return key == PLATINUM_FREE or key == PLATINUM_GALORE


static func is_free_only(key: String) -> bool:
	return FREE_ONLY.has(key)


static func is_galore_only(key: String) -> bool:
	return GALORE_ONLY.has(key)


static func is_available(key: String, paid: bool) -> bool:
	if not CATALOG.has(key):
		return false
	if FREE_ONLY.has(key):
		return not paid
	if GALORE_ONLY.has(key):
		return paid
	return true


static func points(key: String) -> int:
	if not CATALOG.has(key):
		return 0
	return int((CATALOG[key] as Dictionary).get("points", 0))


static func shared_keys() -> Array[String]:
	var out: Array[String] = []
	for key in CATALOG.keys():
		var k: String = str(key)
		if is_platinum(k):
			continue
		if FREE_ONLY.has(k) or GALORE_ONLY.has(k):
			continue
		out.append(k)
	return out


static func platinum_prerequisites(paid: bool) -> Array[String]:
	var out: Array[String] = shared_keys()
	if paid:
		out.append("ach_completionist_galore")
	else:
		out.append("ach_seven_lives_remaining")
	return out
