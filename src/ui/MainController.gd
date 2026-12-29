extends Control

## Root scene controller routing between Command Hub, Lobby, Wardeck Architect, Pack Shop, and Match HUD,
## wrapped beneath a subtle tactical noir CRT overlay.

var _screen_host: Control
var _current_screen: Control = null
var _is_borderless_fs: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = ThemePalette.build_global_theme()

	_screen_host = Control.new()
	_screen_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_screen_host)

	# Film grain should never intercept pointer input.
	var crt := ColorRect.new()
	crt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crt.color = Color(0, 0, 0, 0)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/crt_noir.gdshader")
	crt.material = mat
	add_child(crt)

	NetworkManager.match_started.connect(_on_match_started)
	_show_main_menu()

	if OS.has_feature("web"):
		# The browser's startGame promise can resolve before Godot opens the pack.
		# Only a rendered menu confirms that the game actually loaded.
		await RenderingServer.frame_post_draw
		var browser := JavaScriptBridge.get_interface("window")
		browser.dispatchEvent(JavaScriptBridge.create_object("Event", "jade-menu-ready"))
		return

	# Enter seamless borderless fullscreen when launched standalone on desktop (avoids macOS OpenGL Spaces black-screen bug!)
	if DisplayServer.get_name() != "headless" and get_parent() == get_tree().root:
		get_tree().auto_accept_quit = false
		get_window().close_requested.connect(_on_close_requested, CONNECT_ONE_SHOT)
		call_deferred("_set_borderless_fullscreen", true)


func _on_close_requested() -> void:
	NoirAudio.muted = true
	await NoirAudio.stop_playback()
	get_tree().quit()


func _set_borderless_fullscreen(enable: bool) -> void:
	if OS.has_feature("web"):
		_is_borderless_fs = enable
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enable else DisplayServer.WINDOW_MODE_WINDOWED)
		return
	_is_borderless_fs = enable
	var scr := DisplayServer.window_get_current_screen()
	if enable:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		var spos := DisplayServer.screen_get_position(scr)
		var ssize := DisplayServer.screen_get_size(scr)
		DisplayServer.window_set_position(spos)
		DisplayServer.window_set_size(ssize)
	else:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		var usable := DisplayServer.screen_get_usable_rect(scr)
		var win_sz := Vector2i(1280, 720)
		DisplayServer.window_set_size(win_sz)
		DisplayServer.window_set_position(usable.position + (usable.size - win_sz) / 2)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo:
			var toggle_fs: bool = (kev.keycode == KEY_F11) or (kev.keycode == KEY_ENTER and kev.alt_pressed) or (kev.keycode == KEY_F and kev.meta_pressed and kev.ctrl_pressed)
			if toggle_fs:
				_set_borderless_fullscreen(not _is_borderless_fs)
				get_viewport().set_input_as_handled()


func _swap_screen(node: Control) -> void:
	if _current_screen != null:
		_current_screen.queue_free()
	_current_screen = node
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_host.add_child(node)


func _show_main_menu() -> void:
	CardDB.clear_art_cache()
	var menu := MainMenuView.new()
	menu.open_lobby.connect(_show_lobby)
	menu.open_deck_builder.connect(_show_deck_builder)
	menu.open_pack_shop.connect(_show_pack_shop)
	menu.start_tutorial.connect(func(): NetworkManager.start_tutorial(TutorialController.DEFAULT_SCRIPT_PATH))
	menu.start_advanced_tutorial.connect(func(): NetworkManager.start_tutorial(TutorialController.ADVANCED_SCRIPT_PATH))
	_swap_screen(menu)


func _show_lobby() -> void:
	var lobby := LobbyView.new()
	lobby.back_requested.connect(_show_main_menu)
	_swap_screen(lobby)


func _show_deck_builder(find_missing := false) -> void:
	var db := DeckBuilderView.new(find_missing)
	db.back_requested.connect(_show_main_menu)
	_swap_screen(db)


func _show_pack_shop() -> void:
	var ps := PackShopView.new()
	ps.back_requested.connect(_show_main_menu)
	ps.find_missing_requested.connect(_show_deck_builder.bind(true))
	_swap_screen(ps)


func _on_match_started(_initial_view: Dictionary) -> void:
	var mv := MatchView.new()
	mv.exit_to_menu.connect(_show_main_menu)
	mv.exit_to_packs.connect(_show_pack_shop)
	_swap_screen(mv)
