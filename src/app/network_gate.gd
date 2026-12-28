extends RefCounted
## Network gate: a validated unmetered (or temporarily unmetered) Android
## network is required before any API request. On Android this reads
## ConnectivityManager/NetworkCapabilities via JavaClassWrapper; desktop builds
## allow non-headless testing (headless/CI is gated off).

const CONNECTIVITY_SERVICE: String = "connectivity"
const CAP_NOT_METERED: int = 11
const CAP_VALIDATED: int = 16
const CAP_TEMPORARILY_NOT_METERED: int = 25


static func is_unmetered_validated() -> bool:
	if OS.get_name() == "Android":
		return _android_unmetered_validated()
	if DisplayServer.get_name() == "headless":
		return false
	return OS.get_environment("OPERATOR_FORCE_METERED") != "1"


static func _android_unmetered_validated() -> bool:
	if not Engine.has_singleton("AndroidRuntime"):
		return false
	var runtime: Object = Engine.get_singleton("AndroidRuntime")
	if runtime == null:
		return false
	var context: Variant = runtime.getApplicationContext()
	if context == null:
		return false
	var connectivity: Variant = context.getSystemService(CONNECTIVITY_SERVICE)
	if connectivity == null:
		return false
	var network: Variant = connectivity.getActiveNetwork()
	if network == null:
		return false
	var capabilities: Variant = connectivity.getNetworkCapabilities(network)
	if capabilities == null:
		return false
	if not bool(capabilities.hasCapability(CAP_VALIDATED)):
		return false
	if bool(capabilities.hasCapability(CAP_NOT_METERED)):
		return true
	if bool(capabilities.hasCapability(CAP_TEMPORARILY_NOT_METERED)):
		return true
	return false
