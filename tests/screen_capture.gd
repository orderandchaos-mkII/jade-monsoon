extends Control

## Shared setup for GPU captures. Render explicitly so an occluded window
## cannot leave a screenshot waiting indefinitely for frame_post_draw.
var out_dir := ""
var _failed := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A rendering display is required for screen captures.")
		get_tree().quit(1)
		return
	out_dir = OS.get_environment("SNAP_OUT_DIR")
	if out_dir.is_empty():
		var scene_name := scene_file_path.get_file().get_basename().to_snake_case()
		out_dir = OS.get_cache_dir().path_join("jade_monsoon").path_join(scene_name)
	if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		printerr("Cannot create ", out_dir)
		get_tree().quit(1)
		return
	NetworkManager.action_rejected.connect(_fail)
	call_deferred("_run")


func _fail(reason: String) -> void:
	_failed = true
	push_error(reason)


func _play(eng: MatchEngine, seat: int, action: Dictionary) -> void:
	var result := eng.execute_action(seat, action)
	if not result["ok"]:
		_fail("Recording action failed: %s %s" % [action, result.get("error", "")])


func _snap(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty() or img.save_png(out_dir.path_join(filename)) != OK:
		printerr("Cannot save ", filename)
		get_tree().quit(1)
		return
	print("Saved screenshot: ", filename, " (", img.get_width(), "x", img.get_height(), ")")


func _finish() -> void:
	NetworkManager.disconnect_session()
	await NoirAudio.stop_playback()
	get_tree().quit(1 if _failed else 0)
