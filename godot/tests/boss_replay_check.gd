extends Node
## Headless check that nothing of a beaten FATTE KERST is left when the next round starts. His head floats loose in the
## hole in the ice; left behind, it hangs over the canal, and in co-op the host then counts one node more than
## the guests, who ignore the boss from then on (Coop._take_boss). Exits with 1 when something is left.
## Run: Godot --headless --path godot res://tests/boss_replay_check.tscn


func _ready() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var game = main.game
	var boss: FatteKerst = game.bosses.fattekerst
	game.boss = boss
	var fresh := await _start(game, boss)
	boss._head_afloat()
	game.reset(60.0, "normal")
	await get_tree().process_frame
	var bad := []
	for c in boss.get_children():
		if c is Node3D and c.name.begins_with("Santa_Head"):
			bad.append("his head is still there after a reset")
	game.boss = boss
	var again := await _start(game, boss)
	if again != fresh:
		bad.append("%d nodes the first time, %d the second" % [fresh, again])
	boss._head_afloat()   # and without a reset in between
	again = await _start(game, boss)
	if again != fresh:
		bad.append("%d nodes the first time, %d without a reset" % [fresh, again])
	print("boss_replay_check: ", "OK (%d nodes)" % fresh if bad.is_empty() else "FAILED: " + ", ".join(bad))
	get_tree().quit(0 if bad.is_empty() else 1)


## How many nodes co-op numbers when his intro starts.
func _start(game, boss: FatteKerst) -> int:
	boss.start_intro()
	game.coop._nodes.clear()
	game.coop._number(boss)
	var n: int = game.coop._nodes.size()
	await get_tree().process_frame
	return n
