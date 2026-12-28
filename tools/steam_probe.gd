extends "res://scripts/ui/steam_support.gd"
## In-memory HTTP replacement for steam_test.gd. Excluded from all exports.
var posted: Array = []

func _post_ticket(body: Dictionary) -> void:
	posted.append(body.duplicate())
