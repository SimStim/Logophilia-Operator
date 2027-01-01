extends RefCounted
## Central external HTTP(S) link handler.
## All UI link taps go through here so achievements (and tests) observe any
## link without hard-coding individual URLs. `observer` receives (url, source).

static var opener: Callable = Callable()


static func is_http_url(url: String) -> bool:
	return url.begins_with("https://") or url.begins_with("http://")


static func open(url: String, source: String = "generic", observer: Callable = Callable()) -> bool:
	if not is_http_url(url):
		return false
	if observer.is_valid():
		observer.call(url, source)
	if opener.is_valid():
		opener.call(url)
	else:
		OS.shell_open(url)
	return true
