extends RefCounted
## Shared app identity for the free and paid editions.
## Export presets add the custom feature tag "paid" on paid builds; all other
## builds (including local editor/tests) are the free edition.
## Full names are used for store/launcher/About metadata; short names replace
## the "Logophilia" wordmark in the top title line (logo + short name) and on
## the Home screen.

const FULL_NAME_FREE: String = "Logophilia Operator"
const FULL_NAME_PAID: String = "Logophilia Operator Galore"
const SHORT_NAME_FREE: String = "Operator"
const SHORT_NAME_PAID: String = "Operator Galore"
const VERSION_SETTING: String = "application/config/version"
const VERSION_FALLBACK: String = "0.0.0"


static func is_paid() -> bool:
	return OS.has_feature("paid")


static func full_name_for(paid: bool) -> String:
	return FULL_NAME_PAID if paid else FULL_NAME_FREE


static func short_name_for(paid: bool) -> String:
	return SHORT_NAME_PAID if paid else SHORT_NAME_FREE


static func full_name() -> String:
	return full_name_for(is_paid())


static func short_name() -> String:
	return short_name_for(is_paid())


static func version() -> String:
	var configured: String = str(ProjectSettings.get_setting(VERSION_SETTING, "")).strip_edges()
	return configured if configured != "" else VERSION_FALLBACK
