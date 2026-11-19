@tool
extends EditorContextMenuPlugin

## Run Case With submenu. FileSystem dock, script tabs, and the test panel.
##
## EditorScript runs in this process. Play launches the player scene on the
## editor binary, or on a template binary with the reused pack. Headless -s
## starts the editor executable with `-s` and waits for its result. Play and
## headless share that executable across the paths they are given.
## [code]OWN_PROCESS[/code] starts a fresh one. The code-editor slot stays
## empty. Scripts and folders under the configured cases folder are the
## cases. A folder is one strategy walk of the scripts inside it.

const CaseSessionScript = preload( "uid://blrcpfnrs606p" )
const PlayPack = preload( "uid://bmt02dy5hnmht" )

const PLAYER_SCENE := "res://addons/enetheru.test-runner/runner/player/player.tscn"
const SCRIPT_HOST := "res://addons/enetheru.test-runner/runner/script_host.gd"


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# The plugin and the panel assign these before the menu is used.

## Context slot. FileSystem unless the plugin assigns another.
var slot: EditorContextMenuPlugin.ContextMenuSlot = EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM

## EditorScript starter. [method launch] calls this when the panel owns the rows.
## The argument is the picked case paths. Empty means [method _run_editor].
var editor_runner: Callable

## Called with true while at least one set is walking.
static var set_changed: Callable

# A walking set writes these.

## True when the current set should stop after the script already running.
static var halt_set: bool = false

## How many case sets are walking. The panel reads this for the Run button.
static var set_count: int = 0

# The popup fills these.

# Paths the popup was built for.
var _picked: PackedStringArray = PackedStringArray()

# The menu parents this after _popup_menu returns. A local would be the only holder until then.
var _context_popup: PopupMenu

# Session for the walk that is running.
var _live: TR_CaseSession


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

# Hide already queue_frees this popup. Awaiting here ends the walk early.
func _on_method( id: int ) -> void:
	launch.call_deferred( id, _picked.duplicate() )


func _on_play( id: int ) -> void:
	launch.call_deferred( id, _picked.duplicate() )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _popup_menu( paths: PackedStringArray ) -> void:
	var popup := make_run_menu( paths )
	if popup == null:
		return
	if is_instance_valid( _context_popup ) and _context_popup.get_parent() == null:
		_context_popup.queue_free()
	_context_popup = popup
	add_context_submenu_item( "Run Case With", popup )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func begin_set() -> void:
	set_count += 1
	_emit_set_changed()


static func end_set() -> void:
	set_count = maxi( set_count - 1, 0 )
	if set_count == 0:
		halt_set = false
	_emit_set_changed()


func make_run_menu( paths: PackedStringArray, title: String = "" ) -> PopupMenu:
	var cases := _case_paths_in( paths )
	if cases.is_empty():
		if not editor_runner.is_valid():
			return null
		return _editor_item_menu( title )

	_picked = cases
	var popup := PopupMenu.new()
	if not title.is_empty():
		popup.add_separator( title )
	var play := PopupMenu.new()
	play.add_item( "Editor", TR_CaseSession.Launch.PLAY_EDITOR )
	play.add_item( "template_debug", TR_CaseSession.Launch.PLAY_DEBUG )
	play.add_item( "template_release", TR_CaseSession.Launch.PLAY_RELEASE )
	var play_err := play.id_pressed.connect( _on_play )
	if play_err != OK:
		push_error( "menu.make_run_menu: play connect failed (%s)" % error_string( play_err ) )
	popup.add_item( "EditorScript", TR_CaseSession.Launch.EDITORSCRIPT )
	popup.add_submenu_node_item( "Play", play )
	popup.add_item( "Headless -s", TR_CaseSession.Launch.HEADLESS )
	var err := popup.id_pressed.connect( _on_method )
	if err != OK:
		push_error( "menu.make_run_menu: connect failed (%s)" % error_string( err ) )
	return popup


func run_path( path: String ) -> void:
	if TR_StrategySession.is_dir( path ) or TR_StrategySession.is_strategy_path( path ):
		var tree: SceneTree = EditorInterface.get_base_control().get_tree()
		var walk := TR_StrategySession.new()
		walk.host = TR_CaseSession.Host.EDITOR
		walk.tree = tree
		await walk.run_path_await( path )
		var row: TR_Result = walk.record()
		_store_editor_run( path, row )
		CaseSessionScript.report( row )
		row.show()
		return

	var loaded: Resource = load( path )
	if not loaded is Script:
		_live = CaseSessionScript.new()
		_live.host = CaseSessionScript.Host.EDITOR
		_live.refuse( "not a script", path )
		_report()
		return

	var scr: Script = loaded
	await run_script( scr )


func run_script( scr: Script ) -> void:
	var tree: SceneTree = EditorInterface.get_base_control().get_tree()
	_live = CaseSessionScript.new()
	_live.host = CaseSessionScript.Host.EDITOR
	_live.attach_tree( tree )

	var case: TR_Case = _live.instantiate( scr )
	if case == null:
		_live.refuse( "not a case", scr.resource_path )
		_report()
		return

	await _live.run_await( case )
	var row: TR_Result = _live.record()
	_store_editor_run( scr.resource_path, row )
	CaseSessionScript.report( row )
	row.show()


## Every [enum TR_CaseSession.Launch] id starts here.
## True when the walk stopped before the last launch.
## [param after_batch] runs once a process has finished, with the launch id
## and the paths whose results are ready. The panel reads the report there.
func launch( id: int, paths: PackedStringArray, after_batch: Callable = Callable() ) -> bool:
	if id == TR_CaseSession.Launch.EDITORSCRIPT:
		CaseSessionScript.clear_report()
		OS.set_environment( CaseSessionScript.REPORT_ENV, CaseSessionScript.report_file() )
		var stopped: bool = await _start_editor( paths )
		OS.unset_environment( CaseSessionScript.REPORT_ENV )
		return stopped

	var queue: Array[PackedStringArray] = CaseSessionScript.launch_batches( paths )
	var index: int = 0
	while index < queue.size():
		if halt_set:
			return true

		var batch: PackedStringArray = queue[ index ]
		index += 1
		var started: bool = _start_process( id, batch )
		if id == TR_CaseSession.Launch.PLAY_EDITOR and started:
			var played: bool = await _wait_for_play()
			if played:
				_toast( "Play Editor finished" )
			else:
				started = false

		if halt_set:
			if after_batch.is_valid():
				await after_batch.call( id, batch )
			else:
				_print_report()
			return true

		var missing: PackedStringArray = PackedStringArray()
		if started and batch.size() > 1:
			missing = CaseSessionScript.unreported( batch )

		var peel: bool = not missing.is_empty()
		if after_batch.is_valid():
			if peel:
				var reported: PackedStringArray = _without( batch, missing )
				if not reported.is_empty():
					await after_batch.call( id, reported )
			else:
				await after_batch.call( id, batch )
		else:
			_print_report()

		if peel:
			_queue_remainder( queue, index, missing )

	return false


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _editor_item_menu( title: String ) -> PopupMenu:
	_picked = PackedStringArray()
	var popup := PopupMenu.new()
	if not title.is_empty():
		popup.add_separator( title )
	popup.add_item( "EditorScript", TR_CaseSession.Launch.EDITORSCRIPT )
	var err := popup.id_pressed.connect( _on_method )
	if err != OK:
		push_error( "menu._editor_item_menu: connect failed (%s)" % error_string( err ) )
	return popup


func _start_editor( paths: PackedStringArray ) -> bool:
	if editor_runner.is_valid():
		var walked: Variant = await editor_runner.call( paths )
		if walked is bool:
			return walked
		return false
	return await _run_editor( paths )


func _run_editor( paths: PackedStringArray ) -> bool:
	begin_set()
	for path: String in paths:
		if halt_set:
			break
		await run_path( path )
	var stopped := halt_set
	end_set()
	return stopped


static func _emit_set_changed() -> void:
	if set_changed.is_valid():
		set_changed.call( set_count > 0 )


func _start_process( id: int, paths: PackedStringArray ) -> bool:
	CaseSessionScript.clear_report()
	OS.set_environment( CaseSessionScript.REPORT_ENV, CaseSessionScript.report_file() )
	var started: bool = false
	match id:
		TR_CaseSession.Launch.PLAY_EDITOR:
			started = _run_play( paths )
		TR_CaseSession.Launch.PLAY_DEBUG:
			started = _run_template( paths, true )
		TR_CaseSession.Launch.PLAY_RELEASE:
			started = _run_template( paths, false )
		TR_CaseSession.Launch.HEADLESS:
			started = _run_script_host( paths )
	OS.unset_environment( CaseSessionScript.REPORT_ENV )
	return started


func _run_play( paths: PackedStringArray ) -> bool:
	_mark_project()
	OS.set_environment( TR_CaseSession.PATH_ENV, ";".join( paths ) )
	EditorInterface.play_custom_scene( PLAYER_SCENE )
	OS.unset_environment( TR_CaseSession.PATH_ENV )
	return true


func _run_template( paths: PackedStringArray, debug: bool ) -> bool:
	var opts: TR_Opts = TR_Opts.shared() as TR_Opts
	var which: String = "template_debug" if debug else "template_release"
	var exe: String = opts.template_debug if debug else opts.template_release
	if exe == "" or not FileAccess.file_exists( exe ):
		printerr( "Set %s" % which )
		return false

	var pack: String = str( PlayPack.ensure( debug, PLAYER_SCENE ) )
	if pack == "":
		printerr( "Play pack export failed" )
		return false

	_mark_project()
	var args: PackedStringArray = PackedStringArray()
	args = _arg( args, "--main-pack" )
	args = _arg( args, pack )
	args = _arg( args, "--" )
	for path: String in paths:
		args = _arg( args, path )

	var output: Array = []
	var code: int = OS.execute( exe, args, output, true )
	_toast_report( output, "%s exit %d" % [ which, code ] )
	return true


func _run_script_host( paths: PackedStringArray ) -> bool:
	_mark_project()
	var args: PackedStringArray = PackedStringArray()
	args = _arg( args, "--headless" )
	args = _arg( args, "--path" )
	args = _arg( args, ProjectSettings.globalize_path( "res://" ) )
	args = _arg( args, "-s" )
	args = _arg( args, SCRIPT_HOST )
	args = _arg( args, "--" )
	for path: String in paths:
		args = _arg( args, path )

	var output: Array = []
	var code: int = OS.execute( OS.get_executable_path(), args, output, true )
	_toast_report( output, "script host exit %d" % code )
	return true


## True when the game was seen running. False when it never started.
func _wait_for_play() -> bool:
	var base: Control = EditorInterface.get_base_control()
	var scene_tree: SceneTree = base.get_tree()
	if scene_tree == null:
		return false

	var deadline: int = Time.get_ticks_msec() + 8000
	while not EditorInterface.is_playing_scene() and Time.get_ticks_msec() < deadline:
		if halt_set:
			return false

		await scene_tree.process_frame

	var played: bool = EditorInterface.is_playing_scene()
	while EditorInterface.is_playing_scene():
		if halt_set:
			EditorInterface.stop_playing_scene()

		await scene_tree.process_frame

	return played


func _queue_remainder( queue: Array[PackedStringArray], index: int, missing: PackedStringArray ) -> void:
	var alone: PackedStringArray = PackedStringArray()
	if alone.append( missing[ 0 ] ):
		push_error( "menu._queue_remainder: append failed" )
		return

	@warning_ignore( "return_value_discarded" )
	queue.insert( index, alone )
	if missing.size() < 2:
		return

	var rest: PackedStringArray = PackedStringArray()
	for at: int in range( 1, missing.size() ):
		if rest.append( missing[ at ] ):
			push_error( "menu._queue_remainder: append failed" )
			return

	var follow: Array[PackedStringArray] = CaseSessionScript.launch_batches( rest )
	var place: int = index + 1
	for batch: PackedStringArray in follow:
		@warning_ignore( "return_value_discarded" )
		queue.insert( place, batch )
		place += 1


func _without( paths: PackedStringArray, drop: PackedStringArray ) -> PackedStringArray:
	var kept: PackedStringArray = PackedStringArray()
	for path: String in paths:
		if drop.has( path ):
			continue

		if kept.append( path ):
			push_error( "menu._without: append failed" )
			break

	return kept


func _mark_project() -> void:
	OS.set_environment( TR_CaseSession.PROJECT_ENV, ProjectSettings.globalize_path( "res://" ) )


func _arg( args: PackedStringArray, item: String ) -> PackedStringArray:
	# append returns the Error. OK is 0, so false means the argument was stored.
	if args.append( item ):
		push_error( "menu._arg: append failed" )
	return args


func _case_paths_in( paths: PackedStringArray ) -> PackedStringArray:
	var cases := PackedStringArray()
	for path: String in paths:
		var trimmed := path.trim_suffix( "/" )
		if not _in_case_root( trimmed ):
			continue
		if trimmed.ends_with( ".gd" ):
			if TR_CaseSession.is_case_path( trimmed ) or TR_StrategySession.is_strategy_path( trimmed ):
				cases = _take_case( cases, trimmed )
			continue
		if TR_StrategySession.is_dir( trimmed ):
			cases = _take_case( cases, trimmed )
	return cases


func _in_case_root( path: String ) -> bool:
	for root: String in TR_Opts.cases_roots():
		if path == root or path.begins_with( root + "/" ):
			return true
	return false


func _take_case( cases: PackedStringArray, path: String ) -> PackedStringArray:
	if cases.has( path ):
		return cases
	return _arg( cases, path )


func _store_editor_run( script_path: String, row: TR_Result ) -> void:
	var tree: SceneTree = EditorInterface.get_base_control().get_tree()
	if tree == null:
		return
	var svc: Node = tree.root.find_child( "TestRunnerService", true, false )
	if svc == null or not svc.has_method( &"store_editor_run" ):
		return

	svc.call( &"store_editor_run", script_path, row )


func _report() -> void:
	var row := _live.record()
	CaseSessionScript.report( row )
	row.show()


func _toast_report( captured: Array, empty_toast: String ) -> void:
	var rows: Array[TR_Result] = CaseSessionScript.load_report()
	if rows.is_empty():
		for entry: Variant in captured:
			var text := str( entry ).strip_edges()
			if text != "":
				printerr( text )
	_toast( empty_toast )


func _print_report() -> void:
	for row: TR_Result in CaseSessionScript.load_report():
		row.show()


func _toast( text: String ) -> void:
	if DisplayServer.get_name() == "headless":
		return
	EditorInterface.get_editor_toaster().push_toast( text )
