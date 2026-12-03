class_name BuildMode
extends RefCounted
## Debug (dev) or production build. DEV tools and dev-only levels exist only in debug.
## Tests may pretend to be a production build with force().

## -1: ask the engine; 0: production; 1: dev.
static var _forced: int = -1


static func is_dev() -> bool:
	return OS.is_debug_build() if _forced < 0 else _forced == 1


## For tests: true or false pretends a dev or production build; null goes back to the engine.
static func force(dev: Variant) -> void:
	_forced = -1 if dev == null else int(bool(dev))
