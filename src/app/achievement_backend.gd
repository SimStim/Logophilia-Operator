extends RefCounted
## Platform achievement backend interface. The Play Games SDK adapter will
## subclass/wrap this; tests use fakes to record unlock calls. Unlock must be
## idempotent on the platform side.


func unlock(_achievement_key: String) -> void:
	pass
