@tool
extends EditorContextMenuPlugin

## Run Case With submenu. FileSystem dock, script tabs, and the test panel.
##
## EditorScript runs in this process. Play launches the player scene on the
## editor binary, or on a template binary with the reused pack. Headless -s
## starts the editor executable with `-s` and waits for its result. Play and
## headless share that executable across the paths they are given.
## A path joins the launch already opened for the executable it can share.
## A scene file opens Play Scene In. That starts the template with [code]--scene[/code].
## [code]OWN_PROCESS[/code] starts a fresh one. The code-editor slot stays
## empty. Scripts and folders under the configured cases folder are the
## cases. A folder is one strategy walk of the scripts inside it.

const CaseSession = preload( "uid://blrcpfnrs606p" )
const StrategySession = preload("uid://yfn2jm4gvf36")
const RunHost = CaseSession.RunHost

const HostLaunch = preload( "uid://beiudomeovuew" )
const ServiceScript = preload( "uid://dmaf85hvsuhon" )

const _SCENE_DEBUG: int = 1
const _SCENE_RELEASE: int = 2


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

# The popup fills these.

# Paths the popup was built for.
var _picked: PackedStringArray = PackedStringArray()

# Scene files from the same right-click. Play Scene In starts these.
var _picked_scenes: PackedStringArray = PackedStringArray()

# The menu parents this after _popup_menu returns. A local would be the only holder until then.
var _context_popup: PopupMenu

# Same lifetime as [_context_popup], for the scene submenu.
var _scene_popup: PopupMenu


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


func _on_scene( id: int ) -> void:
	var debug: bool = id == _SCENE_DEBUG
	for path: String in _picked_scenes:
		var pid: int = HostLaunch.play_scene( debug, path )
		if pid < 0:
			push_error( "menu._on_scene: %s did not start" % path )


func _on_editor_row( row: TR_Result ) -> void:
	_store_editor_run( row.path, row )
	CaseSession.report( row )
	row.show()


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _popup_menu( paths: PackedStringArray ) -> void:
	var popup := make_run_menu( paths )
	var scenes := _scene_paths_in( paths )
	if popup == null and scenes.is_empty():
		return
	if is_instance_valid( _context_popup ) and _context_popup.get_parent() == null:
		_context_popup.queue_free()
	_context_popup = popup
	if popup != null:
		add_context_submenu_item( "Run Case With", popup )
	if is_instance_valid( _scene_popup ) and _scene_popup.get_parent() == null:
		_scene_popup.queue_free()
	if scenes.is_empty():
		_scene_popup = null
		return
	_scene_popup = _scene_menu( scenes )
	add_context_submenu_item( "Play Scene In", _scene_popup )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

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
	var play_editor:String = CaseSession.launch_defs[ CaseSession.Launch.PLAY_EDITOR ].name
	var play_debug:String = CaseSession.launch_defs[ CaseSession.Launch.PLAY_DEBUG ].name
	var play_release:String = CaseSession.launch_defs[ CaseSession.Launch.PLAY_RELEASE ].name
	play.add_item( play_editor, CaseSession.Launch.PLAY_EDITOR )
	play.add_item( play_debug, CaseSession.Launch.PLAY_DEBUG )
	play.add_item( play_release, CaseSession.Launch.PLAY_RELEASE )
	var play_err := play.id_pressed.connect( _on_play )
	if play_err != OK:
		push_error( "menu.make_run_menu: play connect failed (%s)" % error_string( play_err ) )
	var editor_name:String = CaseSession.launch_defs[ CaseSession.Launch.EDITORSCRIPT ].name
	var headless_name:String = CaseSession.launch_defs[ CaseSession.Launch.HEADLESS ].name
	popup.add_item( editor_name, CaseSession.Launch.EDITORSCRIPT )
	popup.add_submenu_node_item( "Play", play )
	popup.add_item( headless_name, CaseSession.Launch.HEADLESS )
	var err := popup.id_pressed.connect( _on_method )
	if err != OK:
		push_error( "menu.make_run_menu: connect failed (%s)" % error_string( err ) )
	return popup


func run_path( path: String ) -> void:
	var tree: SceneTree = EditorInterface.get_base_control().get_tree()
	var row: TR_Result = await StrategySession.run_recorded(
			path, RunHost.EDITOR, tree )
	_store_editor_run( path, row )
	CaseSession.report( row )
	row.show()


## Hands the picked id to [method ServiceScript.launch].
## True when the walk stopped before the last launch.
## [param after_batch] runs once a process has finished, with the launch id
## and the paths whose results are ready. Empty leaves the service to print the report.
func launch( id: int, paths: PackedStringArray, after_batch: Callable = Callable() ) -> bool:
	var found: Node = ServiceScript.editor_service()
	if not found is ServiceScript:
		push_error( "menu.launch: TestRunnerService is missing" )
		return false

	var svc: ServiceScript = found
	var rows: Callable = editor_runner if editor_runner.is_valid() else _run_editor
	return await svc.launch( id, paths, after_batch, rows, svc.is_halting )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _scene_paths_in( paths: PackedStringArray ) -> PackedStringArray:
	var found := PackedStringArray()
	for path: String in paths:
		if path.ends_with( ".tscn" ) or path.ends_with( ".scn" ):
			var _added: bool = found.append( path )
	return found


func _scene_menu( scenes: PackedStringArray ) -> PopupMenu:
	_picked_scenes = scenes
	var popup := PopupMenu.new()
	popup.add_item( "template_debug", _SCENE_DEBUG )
	popup.add_item( "template_release", _SCENE_RELEASE )
	var err := popup.id_pressed.connect( _on_scene )
	if err != OK:
		push_error( "menu._scene_menu: connect failed (%s)" % error_string( err ) )
	return popup


func _editor_item_menu( title: String ) -> PopupMenu:
	_picked = PackedStringArray()
	var popup := PopupMenu.new()
	if not title.is_empty():
		popup.add_separator( title )
	var editor_name:String = CaseSession.launch_defs[ CaseSession.Launch.EDITORSCRIPT ].name
	popup.add_item( editor_name, CaseSession.Launch.EDITORSCRIPT )
	var err := popup.id_pressed.connect( _on_method )
	if err != OK:
		push_error( "menu._editor_item_menu: connect failed (%s)" % error_string( err ) )
	return popup


func _run_editor( paths: PackedStringArray ) -> bool:
	var turn := StrategySession.Turn.new()
	turn.host = RunHost.EDITOR
	turn.tree = EditorInterface.get_base_control().get_tree()
	turn.should_stop = _should_halt
	for path: String in paths:
		turn.add_path( path )

	var reported_err: int = turn.reported.connect( _on_editor_row )
	if reported_err != OK:
		push_error( "editor row connect failed (%s)" % error_string( reported_err ) )

	turn.arm()
	await turn.idle
	return _should_halt()


func _should_halt() -> bool:
	var found: Node = ServiceScript.editor_service()
	if not found is ServiceScript:
		return false
	var svc: ServiceScript = found
	return svc.is_halting()


func _case_paths_in( paths: PackedStringArray ) -> PackedStringArray:
	var cases: Array[String] = []
	for path: String in paths:
		var trimmed: String = path.trim_suffix( "/" )
		if not _in_case_root( trimmed ):
			continue
		if trimmed.ends_with( ".gd" ):
			if CaseSession.is_case_path( trimmed ) or StrategySession.is_strategy_path( trimmed ):
				_keep_case( cases, trimmed )
			continue
		if StrategySession.is_dir( trimmed ):
			_keep_case( cases, trimmed )
	return PackedStringArray( cases )


func _in_case_root( path: String ) -> bool:
	for root: String in TR_Opts.cases_roots():
		if path == root or path.begins_with( root + "/" ):
			return true
	return false


func _keep_case( cases: Array[String], path: String ) -> void:
	if cases.has( path ):
		return
	cases.append( path )


func _store_editor_run( script_path: String, row: TR_Result ) -> void:
	var found: Node = ServiceScript.editor_service()
	if not found is ServiceScript:
		return

	var svc: ServiceScript = found
	svc.store_editor_run( script_path, row )
