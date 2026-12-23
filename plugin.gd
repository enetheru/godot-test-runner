@tool
extends EditorPlugin

const Self = preload( "plugin.gd" )

const MainPanel = preload("uid://d2kuss1cr4mg")
const MAIN_PANEL = preload( "uid://cp6632s1ekh6i" )

const PlayVariant = preload("runner/play_variant.gd")
const CaseSession = preload("runner/case_session.gd")

const ServiceScript = preload( "uid://dmaf85hvsuhon" )
const CaseMenu = preload( "uid://bmxtuig6f1i7d" )

## Plugin Settings
const SettingsScript = preload( "uid://7tb57rb6jgsd" )
const TR_Gate = preload( "uid://c8rungatehold1" )
const OptsInspector = preload( "uid://dq1b7yvbgshko" )
const CaseInspector = preload( "ui/case_inspector.gd" )
const RunInspector = preload( "ui/run_inspector.gd" )


## ExportPlugin
const _ExportPlugin = preload( "uid://b8k2h8yctcagr" )

## Command Server name
const CS_OWNER:String = "enetheru.test-runner"

const Icons = preload( "res/icons.tres" )


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Addon folder, taken once from this script's path. [code]plugin.gd[/code] sits in that folder.
static var addon_root:String = ""

# [method _init] builds these.

# Shared options resource.
var _opts:TR_Opts

# ProjectSettings mirror for the options resource.
var _settings_hlp:SettingsScript

# [method _enter_tree] adds these, inspector and export first.

# Custom inspector for the options resource.
var _opts_inspector:EditorInspectorPlugin

# Custom inspector for a case or strategy script.
var _case_inspector:EditorInspectorPlugin

# Inspector for a run report. Added in [method _enter_tree].
var _run_inspector:EditorInspectorPlugin

# Skips this addon during export.
var _export_plugin:EditorExportPlugin = null

# Discovery and batch runs. get_test_runner_service returns this.
var _service:ServiceScript = null

## Dock. Command Server looks this up by name.
var main_panel_instance:MainPanel

# FileSystem and script-editor case menus. Added at the end of [method _enter_tree].
var _filesystem_menu:CaseMenu

var _script_menu:CaseMenu

# Command Server registration, deferred from [method _enter_tree].

# The command-server plugin, once found.
var _cs_plugin:EditorPlugin = null

# Re-publishes our commands after a command-server reload.
var _cs_reloaded_cb:Callable = Callable()

# Connected while a run should pause Command Server.
var _run_pause_cb:Callable = Callable()

# Headless arm attempts. A normal editor leaves this at zero.
var _headless_arm_tries:int = 0


#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

func _on_command_server_reloaded() -> void:
	# Builtin rescan finished; re-publish our external commands.
	_register_with_command_server.call_deferred()


func _on_test_running( running:bool ) -> void:
	if not is_instance_valid( _cs_plugin ):
		return
	_set_command_server_paused( running )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _init() -> void:
	addon_root = addon_dir()
	_opts = TR_Opts.shared()
	_settings_hlp = SettingsScript.new( _opts, TR_Opts.PREFIX )
	if not _opts.changed.is_connected( _publish_hook_opts ):
		var hook_err:int = _opts.changed.connect( _publish_hook_opts )
		if hook_err != OK:
			push_error( "TestRunner._init: hook opts connect failed (%s)" % error_string( hook_err ) )
	if not _opts.changed.is_connected( _publish_enabled_hooks ):
		var flag_err:int = _opts.changed.connect( _publish_enabled_hooks )
		if flag_err != OK:
			push_error( "TestRunner._init: enabled hooks connect failed (%s)" % error_string( flag_err ) )
	_publish_hook_opts()
	_publish_enabled_hooks()


# Project Settings keeps whatever dictionary it was last given. Write one key per hook script.
func _publish_enabled_hooks() -> void:
	if _opts == null:
		return

	var setting_name:String = TR_Opts.PREFIX.path_join( "Run" ).path_join( "enabled_hooks" )
	var had:bool = ProjectSettings.has_setting( setting_name )
	var flags:Dictionary[String, bool] = _opts.enabled_hooks
	ProjectSettings.set_setting( setting_name, flags )
	if not had:
		ProjectSettings.set_initial_value( setting_name, flags )


# The options file does not store hook_opts. Project Settings lists the saved files.
func _publish_hook_opts() -> void:
	if _opts == null:
		return

	var setting_name:String = TR_Opts.PREFIX.path_join( "Hook Opts" ).path_join( "hook_opts" )
	var refs:Array[TR_HookOpts] = _opts.hook_opts
	if not ProjectSettings.has_setting( setting_name ):
		ProjectSettings.set_setting( setting_name, refs )
		ProjectSettings.set_initial_value( setting_name, refs )
	else:
		ProjectSettings.set_setting( setting_name, refs )

	var hint:int = PROPERTY_HINT_NONE
	var hint_string:String = ""
	var prop_type:int = TYPE_ARRAY
	for prop:Dictionary in _opts.get_property_list():
		if str( prop.name ) != "hook_opts":
			continue
		prop_type = prop.type
		hint = prop.hint
		hint_string = prop.hint_string
		break

	ProjectSettings.add_property_info( {
		&"name": setting_name,
		&"type": prop_type,
		&"hint": hint,
		&"hint_string": hint_string,
	} )


func _enter_tree() -> void:
	_opts_inspector = OptsInspector.new()
	add_inspector_plugin( _opts_inspector )

	_case_inspector = CaseInspector.new()
	add_inspector_plugin( _case_inspector )

	_run_inspector = RunInspector.new()
	add_inspector_plugin( _run_inspector )

	_export_plugin = _ExportPlugin.new()
	add_export_plugin( _export_plugin )

	_service = ServiceScript.new()
	_service.name = "TestRunnerService"
	add_child( _service )
	_service.reload()

	main_panel_instance = MAIN_PANEL.instantiate()
	# Bind before the dock enters the tree so _ready can pass the finished scan.
	main_panel_instance.service =  _service
	EditorInterface.get_editor_main_screen().add_child( main_panel_instance )

	_make_visible( false )

	_register_with_command_server.call_deferred()

	# -s cannot run an EditorScript: main.cpp requires a SceneTree or MainLoop.
	# This process is already the editor. The runner sets the env only on that
	# launch, so an export or a normal editor session does not take this path.
	if OS.get_environment( "GDFB_HEADLESS_TESTS" ) == "1":
		_arm_headless_tests.call_deferred()

	_add_case_menus()

	var proof:String = OS.get_environment( "CASE_PROOF" )
	if proof != "":
		_run_case_proof.call_deferred( proof )


func _exit_tree() -> void:
	if _opts_inspector != null:
		remove_inspector_plugin( _opts_inspector )
		_opts_inspector = null
	if _case_inspector != null:
		remove_inspector_plugin( _case_inspector )
		_case_inspector = null
	if _run_inspector != null:
		remove_inspector_plugin( _run_inspector )
		_run_inspector = null

	_remove_case_menus()

	if _export_plugin:
		remove_export_plugin( _export_plugin )
		_export_plugin = null

	_unregister_from_command_server()

	if main_panel_instance:
		main_panel_instance.queue_free()
		main_panel_instance = null

	if is_instance_valid( _service ):
		_service.queue_free()
		_service = null


func _has_main_screen() -> bool:
	return true


func _make_visible( visible:bool ) -> void:
	if main_panel_instance:
		main_panel_instance.visible = visible


func _get_plugin_name() -> String:
	return "TestRunner"


func _get_plugin_icon() -> Texture2D:
	return Icons.get_tex( &"CHECKLIST" )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func addon_dir() -> String:
	if not addon_root.is_empty():
		return addon_root

	# The preload is this script resource. The analyzer types it as the plugin instance.
	var packed:Variant = Self
	if packed is Script:
		var scr:Script = packed
		addon_root = scr.resource_path.get_base_dir()

	return addon_root


func get_test_runner_service() -> ServiceScript:
	return _service


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _add_case_menus() -> void:
	_filesystem_menu = CaseMenu.new()
	_filesystem_menu.slot = EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM
	add_context_menu_plugin( EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, _filesystem_menu )

	_script_menu = CaseMenu.new()
	_script_menu.slot = EditorContextMenuPlugin.CONTEXT_SLOT_SCRIPT_EDITOR
	add_context_menu_plugin( EditorContextMenuPlugin.CONTEXT_SLOT_SCRIPT_EDITOR, _script_menu )


func _remove_case_menus() -> void:
	if _filesystem_menu != null:
		remove_context_menu_plugin( _filesystem_menu )
		_filesystem_menu = null

	if _script_menu != null:
		remove_context_menu_plugin( _script_menu )
		_script_menu = null


## Headless stand-in for the FileSystem "Run Case With" item.
## Set CASE_PROOF to a case path. A normal editor session leaves it unset.
func _run_case_proof( path:String ) -> void:
	await _filesystem_menu.run_path( path )
	EditorInterface.get_base_control().get_tree().quit()


func _arm_headless_tests() -> void:
	if _scan_pending( _begin_headless_tests ):
		return

	_headless_arm_tries += 1
	# Plugin init runs before the first scan starts. Give that scan a moment,
	# then run anyway so a missing scan cannot hang the capture.
	if _headless_arm_tries > 50:
		_begin_headless_tests()
		return
	var err:int = get_tree().create_timer( 0.1 ).timeout.connect( _arm_headless_tests )
	if err != OK:
		push_error( "TestRunner._arm_headless_tests: timeout connect failed: %d" % err )


func _begin_headless_tests() -> void:
	if _scan_pending( _begin_headless_tests ):
		return

	if _service == null:
		push_error( "GDFB_HEADLESS_TESTS: TestRunnerService is missing" )
		get_tree().quit( 1 )
		return

	print( "GDFB_HEADLESS_TESTS: running %s" % ", ".join( TR_Opts.cases_roots() ) )
	var paths:PackedStringArray = _service.resolve_targets( "all" )
	if paths.is_empty():
		push_error( "GDFB_HEADLESS_TESTS: no tests" )
		get_tree().quit( 1 )
		return

	if _filesystem_menu == null:
		push_error( "GDFB_HEADLESS_TESTS: case menu is missing" )
		get_tree().quit( 1 )
		return

	# Deferred so this coroutine outlives the caller, same as a menu launch.
	_headless_editor_script.call_deferred( paths )


func _scan_pending( resume:Callable ) -> bool:
	var fs:EditorFileSystem = EditorInterface.get_resource_filesystem()
	if not fs.is_scanning():
		return false
	if fs.filesystem_changed.is_connected( resume ):
		return true
	var scan_err:int = fs.filesystem_changed.connect( resume, CONNECT_ONE_SHOT )
	if scan_err != OK:
		push_error( "TestRunner._scan_pending: filesystem_changed connect failed: %d" % scan_err )
	return true


func _headless_editor_script( paths:PackedStringArray ) -> void:
	await _filesystem_menu.launch( CaseSession.launch_id_for_host( PlayVariant.HostMode.EDITOR ), paths )
	var ran:int = 0
	var failed:int = 0
	for row:TR_Result in CaseSession.load_report():
		ran += 1
		if row.status != CaseSession.Status.PASS:
			failed += 1

	print( "GDFB_HEADLESS_TESTS: ran %d failed %d" % [ran, failed] )

	# Individual failures stay in the log. Exit 0 means the editor finished
	# the launch. The runner's zone check is the capture assertion.
	get_tree().quit( 1 if ran == 0 else 0)


func _bind_run_pause() -> void:
	var gate:TR_Gate = TR_Gate.shared()
	_run_pause_cb = _on_test_running
	if not gate.running_changed.is_connected( _run_pause_cb ):
		var err:int = gate.running_changed.connect( _run_pause_cb )
		if err != OK:
			push_error( "TestRunner: connect running_changed failed: %d" % err )
	_apply_run_pause()


func _unbind_run_pause() -> void:
	if _run_pause_cb.is_valid():
		var gate:TR_Gate = TR_Gate.shared()
		if gate.running_changed.is_connected( _run_pause_cb ):
			gate.running_changed.disconnect( _run_pause_cb )
		_run_pause_cb = Callable()
	_set_command_server_paused( false )


#region CMD SRV
#MARK: CMD SRV
func                        __CMD_SRV________________              ()->void:pass
# │  ___ __  __ ___    ___ _____   __
# │ / __|  \/  |   \  / __| _ \ \ / /
# │| (__| |\/| | |) | \__ \   /\ V /
# │ \___|_|  |_|___/  |___/_|_\ \_/
# ╰───────────────────────────────────

func _register_with_command_server() -> void:
	_unregister_from_command_server()

	var cs:EditorPlugin = _find_command_server()
	if not is_instance_valid( cs ):
		print( "TestRunner: Command Server not found; TESTS_* commands not registered" )
		return

	if not cs.has_method( &"register_commands_from_path" ):
		push_warning(
				"TestRunner: Command Server missing register_commands_from_path "
				+ "(update enetheru.command-server)"
		)
		return

	var rpath:String = get_script().resource_path
	var cmd_dir:String = rpath.get_base_dir().path_join( "command_server" )
	var added:int = cs.call( &"register_commands_from_path", cmd_dir, CS_OWNER )
	_cs_plugin = cs
	if cs.has_signal( &"commands_reloaded" ):
		_cs_reloaded_cb = _on_command_server_reloaded
		if not cs.is_connected( &"commands_reloaded", _cs_reloaded_cb ):
			var err:Error = cs.connect( &"commands_reloaded", _cs_reloaded_cb )
			if err != OK:
				push_error( "TestRunner: connect commands_reloaded failed: %d" % err )
	print( "TestRunner: registered %d command(s) with Command Server" % added )
	_bind_run_pause()


func _unregister_from_command_server() -> void:
	_unbind_run_pause()
	if is_instance_valid( _cs_plugin ):
		if _cs_reloaded_cb.is_valid() \
		and _cs_plugin.is_connected( &"commands_reloaded", _cs_reloaded_cb ):
			_cs_plugin.disconnect( &"commands_reloaded", _cs_reloaded_cb )
		if _cs_plugin.has_method( &"unregister_owner" ):
			_cs_plugin.call( &"unregister_owner", CS_OWNER )
	_cs_plugin = null
	_cs_reloaded_cb = Callable()


func _apply_run_pause() -> void:
	if not is_instance_valid( _cs_plugin ):
		return
	var gate:TR_Gate = TR_Gate.shared()
	_set_command_server_paused( gate.is_running() )


func _set_command_server_paused( paused:bool ) -> void:
	if _cs_plugin \
	and _cs_plugin.has_method( &"set_processing_paused" ):
		_cs_plugin.call( &"set_processing_paused", paused )
		return


func _find_command_server() -> EditorPlugin:
	# load() of a missing path is an engine error. The addon is optional.
	var helper_path:String = "res://addons/enetheru.command-server/command_server.gd"
	# FIXME^^, we dont keep absolute paths in the addons
	if FileAccess.file_exists( helper_path ):
		var helper:Script = load( helper_path )
		if is_instance_valid( helper ) \
		and helper.has_method( &"get_command_server_plugin" ):
			var found:Variant = helper.call( &"get_command_server_plugin" )
			if found is EditorPlugin:
				return found

	var base:Control = EditorInterface.get_base_control()
	if is_instance_valid( base ):
		return _find_cs_in_tree( base.get_tree().root )

	return null


func _find_cs_in_tree( n:Node ) -> EditorPlugin:
	if n is EditorPlugin:
		var p:EditorPlugin = n
		var scr:Script = p.get_script()
		if is_instance_valid( scr ):
			var path:String = scr.resource_path
			if path.ends_with( "command_server.gd" ) \
			or path.contains( "enetheru.command-server/command_server.gd" ):
				return p

	for c:Node in n.get_children():
		var found:EditorPlugin = _find_cs_in_tree( c )
		if is_instance_valid( found ):
			return found

	return null

#endregion CMD SRV
