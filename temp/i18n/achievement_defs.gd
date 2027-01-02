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
		"name": "First Common Steps",
		"description": "Solve your first Common level without asking for help.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_uncommon_first": {
		"name": "First Uncommon Steps",
		"description": "Solve your first Uncommon level without asking for help.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_rare_first": {
		"name": "First Rare Steps",
		"description": "Solve your first Rare level without asking for help.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_epic_first": {
		"name": "First Epic Steps",
		"description": "Solve your first Epic level without asking for help.",
		"points": 40,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_legendary_first": {
		"name": "First Legendary Steps",
		"description": "Solve your first Legendary level without asking for help.",
		"points": 50,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_common_all": {
		"name": "Common: All Clear",
		"description": "Solve every Common level in the current edition without help.",
		"points": 50,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_uncommon_all": {
		"name": "Uncommon: All Clear",
		"description": "Solve every Uncommon level in the current edition without help.",
		"points": 60,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_rare_all": {
		"name": "Rare: All Clear",
		"description": "Solve every Rare level in the current edition without help.",
		"points": 70,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_epic_all": {
		"name": "Epic: All Clear",
		"description": "Solve every Epic level in the current edition without help.",
		"points": 90,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_tier_legendary_all": {
		"name": "Legendary: All Clear",
		"description": "Solve every Legendary level in the current edition without help.",
		"points": 100,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_completionist_free": {
		"name": "Completionist",
		"description": "Solve every level in the free edition level set without help.",
		"points": 100,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_completionist_galore": {
		"name": "Galore Completionist",
		"description": "Solve every level in Logophilia Operator Galore without help.",
		"points": 100,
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
		"name": "Born Again",
		"description": "Solve a vaulted level.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_smartass": {
		"name": "Smartass",
		"description": "Solve a level that has losing states without asking Frank.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_all_six_genres": {
		"name": "Polymath",
		"description": "Solve a level that uses all six genres without asking Frank.",
		"points": 40,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_squeaky_clean": {
		"name": "Squeaky Clean",
		"description": "Solve 10 different levels without asking Frank.",
		"points": 30,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_better_call_frank": {
		"name": "Better Call Frank",
		"description": "Ask Frank for help for the first time.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_first_song_skip": {
		"name": "Musical Preference",
		"description": "Skip to the next song with the Next Song button.",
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
		"description": "Read both the Credits and License pages.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_old_school": {
		"name": "Old School",
		"description": "Try one of the retro themes.",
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
		"description": "Read the instructions.",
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
		"description": "Try all retro themes.",
		"points": 20,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_soundtrack_downloaded": {
		"name": "The Ultimate Soundtracker",
		"description": "Download your first musical track.",
		"points": 10,
		"state": "Revealed",
		"edition": "both",
	},
	"ach_seven_lives_remaining": {
		"name": "Seven Lives Remaining",
		"description": "Open any link from an announcement.",
		"points": 10,
		"state": "Revealed",
		"edition": "free",
	},
	"ach_platinum_free": {
		"name": "Operator Platinum",
		"description": "Unlock every achievement in Operator.",
		"points": 120,
		"state": "Revealed",
		"edition": "free",
	},
	"ach_platinum_galore": {
		"name": "Galore Platinum",
		"description": "Unlock every achievement in Operator Galore.",
		"points": 140,
		"state": "Revealed",
		"edition": "galore",
	},
}

const TRANSLATIONS: Dictionary = {
	"de": {
		"ach_meet_frank": {
			"name": "Frank treffen",
			"description": "Besuche den Startbildschirm.",
		},
		"ach_tier_common_first": {
			"name": "Erste gewöhnliche Schritte",
			"description": "Löse dein erstes gewöhnliches Level, ohne um Hilfe zu bitten.",
		},
		"ach_tier_uncommon_first": {
			"name": "Erste ungewöhnliche Schritte",
			"description": "Löse dein erstes ungewöhnliches Level, ohne um Hilfe zu bitten.",
		},
		"ach_tier_rare_first": {
			"name": "Erste seltene Schritte",
			"description": "Löse dein erstes seltenes Level, ohne um Hilfe zu bitten.",
		},
		"ach_tier_epic_first": {
			"name": "Erste epische Schritte",
			"description": "Löse dein erstes episches Level, ohne um Hilfe zu bitten.",
		},
		"ach_tier_legendary_first": {
			"name": "Erste legendäre Schritte",
			"description": "Löse dein erstes legendäres Level, ohne um Hilfe zu bitten.",
		},
		"ach_tier_common_all": {
			"name": "Gewöhnlich: Alles geschafft",
			"description": "Löse jedes gewöhnliche Level der aktuellen Ausgabe ohne Hilfe.",
		},
		"ach_tier_uncommon_all": {
			"name": "Ungewöhnlich: Alles geschafft",
			"description": "Löse jedes ungewöhnliche Level der aktuellen Ausgabe ohne Hilfe.",
		},
		"ach_tier_rare_all": {
			"name": "Selten: Alles geschafft",
			"description": "Löse jedes seltene Level der aktuellen Ausgabe ohne Hilfe.",
		},
		"ach_tier_epic_all": {
			"name": "Episch: Alles geschafft",
			"description": "Löse jedes epische Level der aktuellen Ausgabe ohne Hilfe.",
		},
		"ach_tier_legendary_all": {
			"name": "Legendär: Alles geschafft",
			"description": "Löse jedes legendäre Level der aktuellen Ausgabe ohne Hilfe.",
		},
		"ach_completionist_free": {
			"name": "Komplettist",
			"description": "Löse jedes Level der kostenlosen Ausgabe ohne Hilfe.",
		},
		"ach_completionist_galore": {
			"name": "Galore-Komplettist",
			"description": "Löse jedes Level in Logophilia Operator Galore ohne Hilfe.",
		},
		"ach_first_vault": {
			"name": "In den Tresor",
			"description": "Lege dein erstes Level in den Tresor.",
		},
		"ach_vaulted_solved": {
			"name": "Wiedergeboren",
			"description": "Löse ein Level aus dem Tresor.",
		},
		"ach_smartass": {
			"name": "Besserwisser",
			"description": "Löse ein Level mit Verlustzuständen, ohne Frank zu fragen.",
		},
		"ach_all_six_genres": {
			"name": "Universalgelehrter",
			"description": "Löse ein Level, das alle sechs Genres nutzt, ohne Frank zu fragen.",
		},
		"ach_squeaky_clean": {
			"name": "Blitzsauber",
			"description": "Löse 10 verschiedene Level, ohne Frank zu fragen.",
		},
		"ach_better_call_frank": {
			"name": "Ruf lieber Frank an",
			"description": "Bitte Frank zum ersten Mal um Hilfe.",
		},
		"ach_first_song_skip": {
			"name": "Musikalische Vorliebe",
			"description": "Springe mit der Schaltfläche „Nächstes Lied“ zum nächsten Lied.",
		},
		"ach_cosmopolitan": {
			"name": "Kosmopolit",
			"description": "Ändere die Sprache.",
		},
		"ach_introvert": {
			"name": "Introvertiert",
			"description": "Schalte die Soundeffekte in den Einstellungen stumm.",
		},
		"ach_researcher": {
			"name": "Forscher",
			"description": "Lies die Seiten „Mitwirkende“ und „Lizenz“.",
		},
		"ach_old_school": {
			"name": "Alte Schule",
			"description": "Probiere eines der Retro-Themen aus.",
		},
		"ach_curiosity_killed_the_cat": {
			"name": "Neugier tötet die Katze",
			"description": "Öffne einen beliebigen externen Link.",
		},
		"ach_good_student": {
			"name": "Musterschüler",
			"description": "Lies die Anleitung.",
		},
		"ach_polyglot": {
			"name": "Polyglott",
			"description": "Probiere jede verfügbare Sprache aus.",
		},
		"ach_both_eras": {
			"name": "Ältere Schule",
			"description": "Probiere alle Retro-Themen aus.",
		},
		"ach_soundtrack_downloaded": {
			"name": "Der ultimative Soundtracker",
			"description": "Lade deinen ersten Musiktitel herunter.",
		},
		"ach_seven_lives_remaining": {
			"name": "Noch sieben Leben",
			"description": "Öffne einen beliebigen Link aus einer Ankündigung.",
		},
		"ach_platinum_free": {
			"name": "Operator Platin",
			"description": "Schalte alle Erfolge in Operator frei.",
		},
		"ach_platinum_galore": {
			"name": "Galore Platin",
			"description": "Schalte alle Erfolge in Operator Galore frei.",
		},
	},
	"es": {
		"ach_meet_frank": {
			"name": "Conoce a Frank",
			"description": "Visita la pantalla de inicio.",
		},
		"ach_tier_common_first": {
			"name": "Primeros pasos comunes",
			"description": "Resuelve tu primer nivel común sin pedir ayuda.",
		},
		"ach_tier_uncommon_first": {
			"name": "Primeros pasos poco comunes",
			"description": "Resuelve tu primer nivel poco común sin pedir ayuda.",
		},
		"ach_tier_rare_first": {
			"name": "Primeros pasos raros",
			"description": "Resuelve tu primer nivel raro sin pedir ayuda.",
		},
		"ach_tier_epic_first": {
			"name": "Primeros pasos épicos",
			"description": "Resuelve tu primer nivel épico sin pedir ayuda.",
		},
		"ach_tier_legendary_first": {
			"name": "Primeros pasos legendarios",
			"description": "Resuelve tu primer nivel legendario sin pedir ayuda.",
		},
		"ach_tier_common_all": {
			"name": "Común: Todo superado",
			"description": "Resuelve todos los niveles comunes de la edición actual sin ayuda.",
		},
		"ach_tier_uncommon_all": {
			"name": "Poco común: Todo superado",
			"description": "Resuelve todos los niveles poco comunes de la edición actual sin ayuda.",
		},
		"ach_tier_rare_all": {
			"name": "Raro: Todo superado",
			"description": "Resuelve todos los niveles raros de la edición actual sin ayuda.",
		},
		"ach_tier_epic_all": {
			"name": "Épico: Todo superado",
			"description": "Resuelve todos los niveles épicos de la edición actual sin ayuda.",
		},
		"ach_tier_legendary_all": {
			"name": "Legendario: Todo superado",
			"description": "Resuelve todos los niveles legendarios de la edición actual sin ayuda.",
		},
		"ach_completionist_free": {
			"name": "Completista",
			"description": "Resuelve todos los niveles de la edición gratuita sin ayuda.",
		},
		"ach_completionist_galore": {
			"name": "Completista de Galore",
			"description": "Resuelve todos los niveles de Logophilia Operator Galore sin ayuda.",
		},
		"ach_first_vault": {
			"name": "A la bóveda",
			"description": "Envía tu primer nivel a la bóveda.",
		},
		"ach_vaulted_solved": {
			"name": "Renacido",
			"description": "Resuelve un nivel de la bóveda.",
		},
		"ach_smartass": {
			"name": "Sabelotodo",
			"description": "Resuelve un nivel con estados de derrota sin preguntar a Frank.",
		},
		"ach_all_six_genres": {
			"name": "Polímata",
			"description": "Resuelve un nivel que use los seis géneros sin preguntar a Frank.",
		},
		"ach_squeaky_clean": {
			"name": "Impecable",
			"description": "Resuelve 10 niveles diferentes sin preguntar a Frank.",
		},
		"ach_better_call_frank": {
			"name": "Mejor llama a Frank",
			"description": "Pide ayuda a Frank por primera vez.",
		},
		"ach_first_song_skip": {
			"name": "Preferencia musical",
			"description": "Salta a la siguiente canción con el botón Siguiente canción.",
		},
		"ach_cosmopolitan": {
			"name": "Cosmopolita",
			"description": "Cambia el idioma.",
		},
		"ach_introvert": {
			"name": "Introvertido",
			"description": "Silencia los efectos de sonido en Ajustes.",
		},
		"ach_researcher": {
			"name": "Investigador",
			"description": "Lee las páginas de Créditos y Licencia.",
		},
		"ach_old_school": {
			"name": "Vieja escuela",
			"description": "Prueba uno de los temas retro.",
		},
		"ach_curiosity_killed_the_cat": {
			"name": "La curiosidad mató al gato",
			"description": "Abre cualquier enlace externo.",
		},
		"ach_good_student": {
			"name": "Buen estudiante",
			"description": "Lee las instrucciones.",
		},
		"ach_polyglot": {
			"name": "Políglota",
			"description": "Prueba todos los idiomas disponibles.",
		},
		"ach_both_eras": {
			"name": "Escuela más vieja",
			"description": "Prueba todos los temas retro.",
		},
		"ach_soundtrack_downloaded": {
			"name": "El soundtracker definitivo",
			"description": "Descarga tu primera pista musical.",
		},
		"ach_seven_lives_remaining": {
			"name": "Siete vidas restantes",
			"description": "Abre cualquier enlace de un anuncio.",
		},
		"ach_platinum_free": {
			"name": "Platino de Operator",
			"description": "Desbloquea todos los logros de Operator.",
		},
		"ach_platinum_galore": {
			"name": "Platino de Galore",
			"description": "Desbloquea todos los logros de Operator Galore.",
		},
	},
	"pt": {
		"ach_meet_frank": {
			"name": "Conheça Frank",
			"description": "Visite a tela inicial.",
		},
		"ach_tier_common_first": {
			"name": "Primeiros passos comuns",
			"description": "Resolva seu primeiro nível comum sem pedir ajuda.",
		},
		"ach_tier_uncommon_first": {
			"name": "Primeiros passos incomuns",
			"description": "Resolva seu primeiro nível incomum sem pedir ajuda.",
		},
		"ach_tier_rare_first": {
			"name": "Primeiros passos raros",
			"description": "Resolva seu primeiro nível raro sem pedir ajuda.",
		},
		"ach_tier_epic_first": {
			"name": "Primeiros passos épicos",
			"description": "Resolva seu primeiro nível épico sem pedir ajuda.",
		},
		"ach_tier_legendary_first": {
			"name": "Primeiros passos lendários",
			"description": "Resolva seu primeiro nível lendário sem pedir ajuda.",
		},
		"ach_tier_common_all": {
			"name": "Comum: Tudo concluído",
			"description": "Resolva todos os níveis comuns da edição atual sem ajuda.",
		},
		"ach_tier_uncommon_all": {
			"name": "Incomum: Tudo concluído",
			"description": "Resolva todos os níveis incomuns da edição atual sem ajuda.",
		},
		"ach_tier_rare_all": {
			"name": "Raro: Tudo concluído",
			"description": "Resolva todos os níveis raros da edição atual sem ajuda.",
		},
		"ach_tier_epic_all": {
			"name": "Épico: Tudo concluído",
			"description": "Resolva todos os níveis épicos da edição atual sem ajuda.",
		},
		"ach_tier_legendary_all": {
			"name": "Lendário: Tudo concluído",
			"description": "Resolva todos os níveis lendários da edição atual sem ajuda.",
		},
		"ach_completionist_free": {
			"name": "Completista",
			"description": "Resolva todos os níveis da edição gratuita sem ajuda.",
		},
		"ach_completionist_galore": {
			"name": "Completista do Galore",
			"description": "Resolva todos os níveis de Logophilia Operator Galore sem ajuda.",
		},
		"ach_first_vault": {
			"name": "Para o Cofre",
			"description": "Envie seu primeiro nível para o Cofre.",
		},
		"ach_vaulted_solved": {
			"name": "Renascido",
			"description": "Resolva um nível do Cofre.",
		},
		"ach_smartass": {
			"name": "Sabichão",
			"description": "Resolva um nível com estados de derrota sem pedir ajuda ao Frank.",
		},
		"ach_all_six_genres": {
			"name": "Polímata",
			"description": "Resolva um nível que use todos os seis gêneros sem pedir ajuda ao Frank.",
		},
		"ach_squeaky_clean": {
			"name": "Impecável",
			"description": "Resolva 10 níveis diferentes sem pedir ajuda ao Frank.",
		},
		"ach_better_call_frank": {
			"name": "Melhor chamar Frank",
			"description": "Peça ajuda ao Frank pela primeira vez.",
		},
		"ach_first_song_skip": {
			"name": "Preferência musical",
			"description": "Pule para a próxima música pelo botão Próxima música.",
		},
		"ach_cosmopolitan": {
			"name": "Cosmopolita",
			"description": "Mude o idioma.",
		},
		"ach_introvert": {
			"name": "Introvertido",
			"description": "Desative os efeitos sonoros nas Configurações.",
		},
		"ach_researcher": {
			"name": "Pesquisador",
			"description": "Leia as páginas de Créditos e Licença.",
		},
		"ach_old_school": {
			"name": "Velha escola",
			"description": "Experimente um dos temas retrô.",
		},
		"ach_curiosity_killed_the_cat": {
			"name": "A curiosidade matou o gato",
			"description": "Abra qualquer link externo.",
		},
		"ach_good_student": {
			"name": "Bom aluno",
			"description": "Leia as instruções.",
		},
		"ach_polyglot": {
			"name": "Poliglota",
			"description": "Experimente todos os idiomas disponíveis.",
		},
		"ach_both_eras": {
			"name": "Escola mais velha",
			"description": "Experimente todos os temas retrô.",
		},
		"ach_soundtrack_downloaded": {
			"name": "O soundtracker definitivo",
			"description": "Baixe sua primeira faixa musical.",
		},
		"ach_seven_lives_remaining": {
			"name": "Sete vidas restantes",
			"description": "Abra qualquer link de um anúncio.",
		},
		"ach_platinum_free": {
			"name": "Platina do Operator",
			"description": "Desbloqueie todas as conquistas do Operator.",
		},
		"ach_platinum_galore": {
			"name": "Platina do Galore",
			"description": "Desbloqueie todas as conquistas do Operator Galore.",
		},
	},
}

const SUPPORTED_LANGUAGES: Array[String] = ["en", "de", "es", "pt"]


static func _language_key(language: String) -> String:
	return language if SUPPORTED_LANGUAGES.has(language) else "en"


static func localized_name(key: String, language: String = "en") -> String:
	var data: Dictionary = CATALOG.get(key, {})
	var fallback: String = str(data.get("name", key))
	var lang: String = _language_key(language)
	if lang == "en":
		return fallback
	var by_language: Dictionary = TRANSLATIONS.get(lang, {})
	var entry: Dictionary = by_language.get(key, {})
	var translated: String = str(entry.get("name", ""))
	return translated if translated != "" else fallback


static func localized_description(key: String, language: String = "en") -> String:
	var data: Dictionary = CATALOG.get(key, {})
	var fallback: String = str(data.get("description", ""))
	var lang: String = _language_key(language)
	if lang == "en":
		return fallback
	var by_language: Dictionary = TRANSLATIONS.get(lang, {})
	var entry: Dictionary = by_language.get(key, {})
	var translated: String = str(entry.get("description", ""))
	return translated if translated != "" else fallback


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
