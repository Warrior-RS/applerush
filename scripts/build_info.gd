class_name BuildInfo
extends RefCounted
## What exactly is running. Written by hand before every build that leaves the computer:
## the version is also version/name in export_presets.cfg.

const VERSION: String = "0.2.13-dev"
const BUILD_DATE: String = "2026-12-02"
## The last commit; "+" means the build has changes that are not committed.
const COMMIT: String = "c4812f0+"


static func describe() -> String:
	var kind: String = "debug" if OS.is_debug_build() else "release"
	return "AppleRush %s (%s)\n%s, commit %s" % [VERSION, kind, BUILD_DATE, COMMIT]
