@tool
extends Node

##[codeblock lang=text]
##│ ___              _
##│/ __| ___ _ ___ _(_)__ ___
##│\__ \/ -_) '_\ V / / _/ -_)
##│|___/\___|_|  \_/|_\__\___|
##╰─────────────────────────────
##[/codeblock]Headless façade for TestRunner discovery and batch runs.
##
## Description.
##[br][br]
## More detail…

## Owned by the TestRunner EditorPlugin. Safe for Command Server callers.
## A [TR_Case] script runs through [CaseSession] in this editor. The batch
## runner owns each script.
## UI (main_panel) remains the Tree view; this object owns agent-facing state.
## [method launch] is the shared play, headless, and EditorScript walk.
## Default batch is sequential. The batch reads [code]opts.parallel[/code] when it starts.

const PlayVariant = preload("play_variant.gd")
const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("uid://yfn2jm4gvf36")
const TestScan = preload( "uid://dk7mscanwalk1" )
const Log = preload( "uid://br7jtx5cntuan" )
const HostLaunch = preload( "uid://beiudomeovuew" )
const Batch = preload( "batch.gd" )
const HookCatalog = preload( "hook_catalog.gd" )

const LAST_JSON_PATH:String = "user://test_runner_last.json"

## Name of the shown list inside [method TR_Opts.output_folder].
const SHOWN_JSON_NAME:String = "test_runner_shown.json"
const DEFAULT_CASE_PATH:String = TR_Opts.DEFAULT_CASES_DIR

const Status = CaseSession.Status
const RunHost = CaseSession.RunHost


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Defaults. A caller can replace the paths and the ceiling before a run.
## Folders of TR_Case scripts.
var case_paths:PackedStringArray = PackedStringArray([DEFAULT_CASE_PATH])

## Junction and symlink cycle guard. Not a group-name depth limit.
var max_scan_depth:int = TestScan.DEFAULT_MAX_SCAN_DEPTH

## Inclusive [constant Log.Level] copied onto each instance as [code]local_lvl[/code].
var lvl:int = Log.Level.DEFAULT

# Discovery filter. Accepts every folder. Children may hold the scripts.
var _folder_filter:Callable = default_folder_filter

## [method reload] fills this.
## Cached groups from the last discovery. Each entry is group, folder, and scripts.
var groups:Array = []

## Nested case scan from the last [method reload].
## Each entry is root, label, files, and tree. [member groups] is the flat form.
var case_scan:Array = []

## [method begin_run] sets the flag. The batch writes the payload when it finishes.
## True from [method begin_run] until the batch finishes.
var is_running:bool = false

## Last batch payload. Command Server reads this.
var last_results:Dictionary = {}

# [method halt] sets this. Open runs read it between scripts.
var _halt_selection:bool = false

# Open runs. The first and the last emit the selection signals.
var _selection_depth:int = 0

# Records from the open editor run. One flush tells the card and the inspector.
var _progress_path:String = ""
var _progress_pieces:Array = []
var _progress_queued:bool = false

## Log written beside [member last_results]. Empty until a run finishes.
var last_log_path:String = ""


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

## FIXME: Missing docstring
signal flags_changed

## FIXME: Missing docstring
signal tests_reloaded

## FIXME: Missing docstring
signal results_cleared

## FIXME: Missing docstring
signal batch_progress( current:int, total:int, entry:Dictionary )

## FIXME: Missing docstring
signal batch_finished( results:Dictionary )

## A script is about to run. Panels create the card and the in-progress mark.
## [param hooks] may receive [code]slot[/code], the card's hook control.
signal test_started( path:String, title:String, description:String, hooks:Dictionary )

## The editor run finished. Panels fill the card and the row mark.
signal test_finished( path:String, row:TR_Result, info_text:String )

## The open run stored more records. The card and the inspector apply [param pieces].
signal test_recorded( path:String, pieces:Array )

## A play or headless batch is about to start. Panels open a Running card for each path.
signal host_started( kind_id:int, paths:PackedStringArray )

## One case in the open batch wrote its row. The card from [signal host_started] is filled.
signal host_row( kind_id:int, row:TR_Result )

## Text the open host printed. [param path] is the single case in that batch.
signal host_line( path:String, text:String )

## A play or headless batch wrote its report. The paths are the cases in that batch.
signal host_batch( kind_id:int, paths:PackedStringArray )

## A run opened. Panels show Cancel.
signal selection_started

## Cancel was pressed. The current script is still finishing. Panels show Cancelling.
signal selection_halted

## The last run closed. True when it stopped early. Panels show Play.
signal selection_finished( stopped:bool )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _enter_tree() -> void:
	_listen_opts()
	_take_lvl()


func _exit_tree() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts != null and opts.changed.is_connected( _take_lvl ):
		opts.changed.disconnect( _take_lvl )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

func default_folder_filter( _folder_path:String ) -> bool:
	# Do not require scripts in this folder — children may hold them.
	return true


## Inclusive ceiling for the next run. Notice is quiet.
## The value is stored on [method TR_Opts.shared] so the inspector matches the service.
func set_lvl( level:int ) -> void:
	if lvl != level:
		lvl = level
		flags_changed.emit()

	var opts:TR_Opts = TR_Opts.shared()
	if opts != null and opts.logging_level != level:
		opts.logging_level = level


## Rescan case folders and hook folders, then refresh [member case_scan] and [member groups].
func reload() -> void:
	case_paths = TR_Opts.cases_roots()
	case_scan = _scan_cases()
	groups = _groups_from_scan( case_scan )
	HookCatalog.scan()
	tests_reloaded.emit()


## Clear last batch results (in-memory). Does not delete log files.
## The results list stays empty the next time the editor opens.
func clear_results() -> void:
	last_results = {}
	last_log_path = ""
	clear_shown()
	results_cleared.emit()


func list_tests() -> Array:
	_ensure_roots()
	return groups.duplicate( true )


## Empty when [param spec] names a run. Otherwise the reason.
## [code]all[/code] stays legal when the scan has no scripts.
func can_resolve_targets( spec:String ) -> String:
	_ensure_roots()
	return str( _target_match( spec ).error )


## Script paths for a spec [method can_resolve_targets] already accepted.
## [param spec]: `all`, `group:Name`, `res://…/test_x.gd`, or basename.
func resolve_targets( spec:String ) -> PackedStringArray:
	_ensure_roots()
	var found:Dictionary = _target_match( spec )
	var why:String = str( found.error )
	assert( why.is_empty() )
	var paths:PackedStringArray = found.paths
	return paths


func get_last_results() -> Dictionary:
	if not last_results.is_empty():
		return last_results.duplicate( true )
	return _load_last_json()


## Empty when a batch may start. Otherwise the reason.
func can_begin_run() -> String:
	if is_running:
		return "TESTS_RUN busy (another batch in progress)"
	return ""


## Start a batch. Completes via [param on_done](results:Dictionary).
## The batch reads [code]opts.parallel[/code] when it starts.
## [method can_begin_run] is empty, [param paths] is not empty, and [param on_done] is valid.
## Never use bare await from CommandServerCommand — call this instead.
func begin_run(
			paths:PackedStringArray,
			opts:Dictionary,
			on_done:Callable ) -> void:
	assert( can_begin_run().is_empty() )
	assert( not paths.is_empty() )
	assert( on_done.is_valid() )

	is_running = true
	# Deferred so the runner owns the async stack (caller is sync begin_execute).
	_runner().call_deferred( &"start", paths, opts, on_done )


## Play, headless, and EditorScript share this walk. The menu only chooses the id.
## True when the walk stopped before the last launch.
## [param after_batch] runs once a host batch has finished. Empty prints the report.
## [param editor_rows] walks EditorScript. Empty skips that walk.
## [param should_halt] is checked between play and headless batches.
func launch(
			id:int,
			paths:PackedStringArray,
			after_batch:Callable = Callable(),
			editor_rows:Callable = Callable(),
			should_halt:Callable = Callable() ) -> bool:
	begin_selection()
	var stopped:bool = false
	if CaseSession.launch_def( id ).host == CaseSession.RunHost.EDITOR:
		CaseSession.clear_report()
		OS.set_environment( CaseSession.REPORT_ENV, CaseSession.report_file() )
		stopped = await _editor_rows( paths, editor_rows )
		OS.unset_environment( CaseSession.REPORT_ENV )
	else:
		stopped = await HostLaunch.walk( id, paths, _host_batch.bind( should_halt ), _finish_batch.bind( after_batch ), should_halt )
	if _halt_selection:
		stopped = true
	end_selection( stopped )
	return stopped


## True while a run is open.
func selection_active() -> bool:
	return _selection_depth > 0


## True after Cancel, while that run is still finishing.
func is_halting() -> bool:
	return _selection_depth > 0 and _halt_selection


## Open a run. The first one emits [signal selection_started].
func begin_selection() -> void:
	var opened:bool = _selection_depth == 0
	_selection_depth += 1
	if opened:
		_halt_selection = false
		selection_started.emit()


## Close a run opened with [method begin_selection]. The last one emits [signal selection_finished].
func end_selection( stopped:bool ) -> void:
	if _selection_depth <= 0:
		return
	_selection_depth -= 1
	if _selection_depth > 0:
		return
	var halted:bool = stopped or _halt_selection
	_halt_selection = false
	selection_finished.emit( halted )


## Stop the open run. The case already running leaves, and later scripts are dropped.
func halt() -> void:
	if _selection_depth <= 0 or _halt_selection:
		return
	_halt_selection = true
	selection_halted.emit()
	var live:CaseSession = CaseSession._live_case
	if is_instance_valid( live ):
		live.cancel()


## Run one editor script. [signal test_started] and [signal test_finished] carry the UI.
## The returned row is the one those signals already delivered.
func process_test( script_path:String ) -> TR_Result:
	var heading:Dictionary = _case_heading( script_path )
	var hooks:Dictionary = {}
	test_started.emit( script_path, str( heading.title ), str( heading.description ), hooks )
	await _paint_results()
	var slot:Control = null
	var stored:Variant = hooks.get( &"slot" )
	if stored is Control:
		slot = stored

	var ran:TR_Result = await _run_path( script_path, slot )
	test_finished.emit( script_path, ran, _info_text( ran ) )
	return ran


## Run each path. True when [method halt] stopped the walk early.
func process_selection( paths:PackedStringArray ) -> bool:
	begin_selection()
	var stopped:bool = false
	for script_path:String in paths:
		if _halt_selection:
			stopped = true
			break

		var _row:TR_Result = await process_test( script_path )

	if _halt_selection:
		stopped = true
	end_selection( stopped )
	return stopped


func report_progress( current:int, total:int, entry:Dictionary ) -> void:
	batch_progress.emit( current, total, entry )


func report_finished( results:Dictionary ) -> void:
	batch_finished.emit( results )


## Write the batch json and log. Called by the runner after each script.
## [param run_id] is an absolute path, or a path under the output folder.
func store_results( results:Dictionary, run_id:String ) -> void:
	var stem:String = run_id
	if not stem.is_absolute_path():
		stem = TR_Opts.output_folder().path_join( stem )
	var json_path:String = stem + ".json"
	var text_path:String = stem + ".log"
	var folder:String = json_path.get_base_dir()
	var mk:Error = DirAccess.make_dir_recursive_absolute( folder )
	if mk != OK and not DirAccess.dir_exists_absolute( folder ):
		push_warning( "TestRunnerService: cannot create %s" % folder )

	results.log_path = json_path

	var json_text:String = JSON.stringify( results, "\t" )
	_write_text( json_path, json_text )
	_write_text( LAST_JSON_PATH, json_text )
	_write_text( text_path, _format_log( results ) )


## The plugin's service, found from the editor tree.
static func editor_service() -> Node:
	var base:Control = EditorInterface.get_base_control()
	if base == null:
		return null
	var scene_tree:SceneTree = base.get_tree()
	if scene_tree == null or scene_tree.root == null:
		return null
	return scene_tree.root.find_child( "TestRunnerService", true, false )


## Write one editor run into [method TR_Opts.output_folder]. A batch writes its own file.
## [member TR_Opts.output_file_pattern] names the folders under the output folder.
## The stored path is absolute.
func store_editor_run( script_path:String, row:TR_Result ) -> void:
	var run_id:String = row.output_path
	if run_id.is_empty():
		var runner:String = CaseSession.launch_def( row.launch ).token
		run_id = CaseSession.reserve_result( script_path, runner )
	if run_id.is_empty():
		push_warning( "TestRunnerService: result pattern refused" )
		return

	var passed:bool = row.runcode == OK
	var entry:Dictionary = stored_entry( script_path, row, group_for_path( script_path ) )
	var results:Dictionary = {
		&"ok": passed,
		&"ran": 1,
		&"passed": 1 if passed else 0,
		&"failed": 0 if passed else 1,
		&"lvl": lvl,
		&"parallel": false,
		&"run_id": run_id,
		&"godot": str( Engine.get_version_info().string ),
		&"log_path": "",
		&"tests": [ entry ],
	}
	store_results( results, run_id )
	last_results = results
	last_log_path = str( results.log_path )
	if last_log_path != "":
		remember_shown( script_path, row.launch, last_log_path )


## The test entry [method store_editor_run] writes. [code]retcode[/code] stays for the log.
## Phases, hooks, and children stay on the entry so a later open can rebuild the card.
static func stored_entry( script_path:String, row:TR_Result, group:String ) -> Dictionary:
	var entry:Dictionary = row.to_dict()
	entry[ &"path" ] = script_path
	entry[ &"group" ] = group
	entry[ &"retcode" ] = row.runcode
	return entry


## Absolute path of the shown list. One list per output folder.
static func shown_path() -> String:
	return TR_Opts.output_folder().path_join( SHOWN_JSON_NAME )


## Keep [param json_path] as the latest run of [param script_path] for [param launch_id].
## The case stays where it first appeared. An empty [param file_path] uses [method shown_path].
static func remember_shown( script_path:String, launch_id:int, json_path:String, file_path:String = "" ) -> void:
	assert( script_path != "" )
	assert( json_path != "" )
	var list_path:String = _shown_file( file_path )
	var cases:Array = _read_shown_cases( list_path )
	var case_row:Dictionary = {}
	var found:bool = false
	for item:Variant in cases:
		if not item is Dictionary:
			continue

		var row:Dictionary = item
		if str( row.get( &"path", "" ) ) != script_path:
			continue

		case_row = row
		found = true
		break

	if not found:
		case_row = { &"path": script_path, &"launches": [] }
		cases.append( case_row )

	var launches_v:Variant = case_row.get( &"launches", [] )
	var launches:Array = []
	if launches_v is Array:
		launches = launches_v

	var replaced:bool = false
	for launch_item:Variant in launches:
		if not launch_item is Dictionary:
			continue

		var launch_row:Dictionary = launch_item
		if _shown_launch( launch_row ) != launch_id:
			continue

		launch_row[ &"json" ] = json_path
		replaced = true
		break

	if not replaced:
		launches.append( { &"launch": launch_id, &"json": json_path } )
		case_row[ &"launches" ] = launches

	_write_shown_cases( list_path, cases )


## Drop every launch of [param script_path]. The result files stay.
## An empty [param file_path] uses [method shown_path].
static func forget_shown( script_path:String, file_path:String = "" ) -> void:
	assert( script_path != "" )
	var list_path:String = _shown_file( file_path )
	var cases:Array = _read_shown_cases( list_path )
	var kept:Array = []
	for item:Variant in cases:
		if not item is Dictionary:
			continue

		var row:Dictionary = item
		if str( row.get( &"path", "" ) ) == script_path:
			continue

		kept.append( row )

	_write_shown_cases( list_path, kept )


## The shown list becomes empty. Result files stay.
## An empty [param file_path] uses [method shown_path].
static func clear_shown( file_path:String = "" ) -> void:
	_write_shown_cases( _shown_file( file_path ), [] )


## One dictionary per launch still on screen, in list order.
## Keys are [code]path[/code], [code]launch[/code], and [code]row[/code].
## An empty [param file_path] uses [method shown_path].
static func shown_runs( file_path:String = "" ) -> Array:
	var runs:Array = []
	for item:Variant in _read_shown_cases( _shown_file( file_path ) ):
		if not item is Dictionary:
			continue

		var case_row:Dictionary = item
		var script_path:String = str( case_row.get( &"path", "" ) )
		var launches_v:Variant = case_row.get( &"launches", [] )
		if script_path == "" or not launches_v is Array:
			continue

		var launches:Array = launches_v
		for launch_item:Variant in launches:
			if not launch_item is Dictionary:
				continue

			var launch_row:Dictionary = launch_item
			var row:TR_Result = result_from_file( str( launch_row.get( &"json", "" ) ) )
			if row.path == "":
				continue

			var launch_id:int = _shown_launch( launch_row )
			row.launch = launch_id
			runs.append( {
				&"path": script_path,
				&"launch": launch_id,
				&"row": row,
			} )

	return runs


## The first test entry in a result json.
## An empty [member TR_Result.path] means the file could not be read.
static func result_from_file( json_path:String ) -> TR_Result:
	var missing:TR_Result = TR_Result.new()
	if json_path == "" or not FileAccess.file_exists( json_path ):
		return missing

	var parsed:Variant = JSON.parse_string( FileAccess.get_file_as_string( json_path ) )
	if not parsed is Dictionary:
		return missing

	var results:Dictionary = parsed
	var tests_v:Variant = results.get( &"tests", [] )
	if not tests_v is Array:
		return missing

	var tests:Array = tests_v
	if tests.is_empty() or not tests[ 0 ] is Dictionary:
		return missing

	var entry:Dictionary = tests[ 0 ]
	return TR_Result.from_dict( entry )


# An empty path is the list in the output folder. A probe passes its own file.
static func _shown_file( file_path:String ) -> String:
	if file_path != "":
		return file_path
	return shown_path()


# Cases in the order they first appeared. Missing or broken files are an empty list.
static func _read_shown_cases( file_path:String ) -> Array:
	if not FileAccess.file_exists( file_path ):
		return []

	var parsed:Variant = JSON.parse_string( FileAccess.get_file_as_string( file_path ) )
	if not parsed is Dictionary:
		return []

	var payload:Dictionary = parsed
	var cases_v:Variant = payload.get( &"cases", [] )
	if cases_v is Array:
		return cases_v

	return []


# [param cases] is the list [method _read_shown_cases] returns.
static func _write_shown_cases( file_path:String, cases:Array ) -> void:
	var folder:String = file_path.get_base_dir()
	if folder.begins_with( "user://" ) or folder.begins_with( "res://" ):
		folder = ProjectSettings.globalize_path( folder )
	if folder != "" and not DirAccess.dir_exists_absolute( folder ):
		var mk:Error = DirAccess.make_dir_recursive_absolute( folder )
		if mk != OK and not DirAccess.dir_exists_absolute( folder ):
			push_warning( "TestRunnerService: cannot create %s" % folder )
			return

	var text:String = JSON.stringify( { &"cases": cases }, "\t" )
	var access:FileAccess = FileAccess.open( file_path, FileAccess.WRITE )
	if access == null:
		push_warning(
				"TestRunnerService: failed to write %s: %s"
				% [ file_path, error_string( FileAccess.get_open_error() ) ]
		)
		return

	var stored:bool = access.store_string( text )
	access.close()
	if not stored:
		push_warning( "TestRunnerService: failed to write %s" % file_path )


# JSON stores launch ids as floats. The list compares them as ints.
static func _shown_launch( row:Dictionary ) -> int:
	var value:Variant = row.get( &"launch", 0 )
	if value is int:
		return value

	if value is float:
		var number:float = value
		return int( number )

	return 0


## Group whose folder contains [param script_path]. The parent folder name otherwise.
func group_for_path( script_path:String ) -> String:
	var best:String = ""
	var best_len:int = -1
	for g:Variant in groups:
		var gd:Dictionary = g
		var folder:String = str( gd.folder )
		if script_path.begins_with( folder + "/" ) \
		or script_path.begins_with( folder + "\\" ):
			if folder.length() > best_len:
				best = str( gd.group )
				best_len = folder.length()
	if not best.is_empty():
		return best
	var parent:String = script_path.get_base_dir().get_file()
	return parent.to_pascal_case()


## Format list_tests for human TCP reply (non-JSON).
func format_list_text() -> String:
	var list:Array = list_tests()
	var cases:String = ", ".join( case_paths )
	if list.is_empty():
		return "OK: no groups under %s" % cases

	var lines:Array = []
	lines.append( "OK: cases under %s" % cases )
	for g:Variant in list:
		var gd:Dictionary = g
		var scripts:Array = gd.scripts
		lines.append( "  [%s] %s (%d)" % [
				str( gd.group ),
				str( gd.folder ),
				scripts.size(),
		] )
		for s:Variant in scripts:
			var sd:Dictionary = s
			lines.append( "    - %s" % str( sd.file ) )
	return "\n".join( lines )


## One line per suite + recap. Used by TCP/MCP and log files.
func format_summary_table( results:Dictionary, bbcode:bool = true ) -> String:
	var tests_v:Array = results.tests
	var passed:int = 0
	passed = results.passed
	var failed:int = 0
	failed = results.failed
	var lines:Array[String] = []
	lines.append( "[b]Summary[/b]" if bbcode else "Summary" )
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue

		var td:Dictionary = t
		var status:Status = td.status
		var group:String = str( td.group )
		var path:String = str( td.path )
		var file:String = path.get_file()
		if file.is_empty():
			file = path
		var label:String = _status_label( td )
		if bbcode:
			var color:String = "yellowgreen" if status == Status.PASS else "tomato"
			lines.append( "  [color=%s]%s[/color]  %s  [i]%s[/i]" % [
					color, label, group, file ] )
		else:
			lines.append( "  %s  %s  %s" % [label, group, file] )

	var recap:String = "%d passed, %d failed" % [passed, failed]
	lines.append( "" )
	if bbcode:
		var recap_color:String = "yellowgreen" if failed == 0 else "tomato"
		lines.append( "[b][color=%s]%s[/color][/b]" % [recap_color, recap] )
	else:
		lines.append( recap )

	return "\n".join( PackedStringArray( lines ) )


## Serialize results for TCP/MCP: OK line + BBCode body.
## Multi-suite runs print a compact table first. Per-suite logs follow only
## for failures, or for every suite when info is open / a single test.
## Full JSON stays in [member last_log_path] — do not dump it here; `[` in
## JSON arrays is not BBCode and [method @GlobalScope.print_rich] would eat it.
func format_results_reply( results:Dictionary, heading:String = "TESTS_RUN complete" ) -> String:
	if results.has( &"error" ) and str( results.get( &"error", "" ) ) != "":
		var err:String = str( results.error )
		var tests:Array = results.get( &"tests" )
		if tests.is_empty():
			return "ERROR: %s" % err

	# Always OK: prefix for parseable multi-line; body carries status in BBCode.
	# Agent exit codes: godot-cmd treats OK: as success of the *command*, not tests.
	var header:String = "OK: %s ran=%s passed=%s failed=%s log=%s" % [
			heading,
			str( results.get( &"ran", 0 ) ),
			str( results.get( &"passed", 0 ) ),
			str( results.get( &"failed", 0 ) ),
			str( results.get( &"log_path", last_log_path ) ),
	]
	var lines:Array[String] = []
	lines.append( header )
	var tests_v:Array = results.get( &"tests", [] )
	var use_lvl:int = _result_lvl( results )
	var dump_all:bool = Log.allows( use_lvl, Log.Level.INFO ) \
			or tests_v.size() <= 1
	if tests_v.size() > 1:
		lines.append( "" )
		lines.append( format_summary_table( results, true ) )
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue

		var td:Dictionary = t
		var status:Status = td.status
		if not dump_all and status == Status.PASS:
			continue

		var color:String = "yellowgreen" if status == Status.PASS else "tomato"
		lines.append( "" )
		lines.append( "[b]%s[/b]  [color=%s]%s[/color]  [i]%s[/i]" % [
				str( td.group ),
				color,
				_status_label( td ),
				str( td.path ),
		] )
		for line:String in TR_Result.weave( td.get( &"output", [] ), td.get( &"sections", [] ) ):
			if line == "":
				lines.append( "" )
			else:
				lines.append( "\t%s" % _color_output_line( line ) )

	return "\n".join( PackedStringArray( lines ) )

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _listen_opts() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return
	if opts.changed.is_connected( _take_lvl ):
		return

	var err:int = opts.changed.connect( _take_lvl )
	if err != OK:
		push_error( "service: opts connect failed (%s)" % error_string( err ) )


func _take_lvl() -> void:
	var opts:TR_Opts = TR_Opts.shared()
	if opts == null or lvl == opts.logging_level:
		return

	lvl = opts.logging_level
	flags_changed.emit()


func _runner() -> Node:
	var found:Node = get_node_or_null( ^"Runner" )
	if found != null:
		return found

	var created:Node = Batch.new()
	created.name = "Runner"
	created.set( &"service", self )
	add_child( created )
	return created


# Title and description from the case, when it has them.
func _case_heading( script_path:String ) -> Dictionary:
	var title:String = ""
	var description:String = ""
	var opened:Variant = _open_case( script_path )
	if opened is TR_Case:
		var body:TR_Case = opened
		title = body._title().strip_edges()
		description = body._description().strip_edges()
	elif opened is TR_Strategy:
		var plan:TR_Strategy = opened
		title = plan._title().strip_edges()
		description = plan._description().strip_edges()

	return { &"title": title, &"description": description }


# A case instance. Null when the path is not a case or a strategy.
func _open_case( script_path:String ) -> Variant:
	var loaded:Resource = load( script_path )
	if not loaded is GDScript:
		return null

	var scr:GDScript = loaded
	if not scr.can_instantiate():
		return null

	var made:Variant = scr.new()
	if made is TR_Case or made is TR_Strategy:
		return made

	return null


# The running card is drawn before the case body starts.
func _paint_results() -> void:
	if OS.has_feature( "headless" ):
		return

	var scene_tree:SceneTree = get_tree()
	if scene_tree == null:
		return

	await scene_tree.process_frame


# Run the script and store the row. A case with a card slot keeps the failure text.
func _run_path( script_path:String, slot:Control ) -> TR_Result:
	var script:GDScript = load( script_path ) as GDScript
	if script == null or not script.can_instantiate():
		return _refused( script_path, "Cannot instantiate '%s'" % script_path )

	var ran:TR_Result
	var host:RunHost = RunHost.EDITOR if Engine.is_editor_hint() else RunHost.PLAY
	var marked:bool = false
	if host == RunHost.EDITOR:
		var editor_row:PlayVariant = CaseSession.variant_for_host( PlayVariant.HostMode.EDITOR )
		if editor_row != null and editor_row.resource_name != "":
			OS.set_environment( "TR_LAUNCH", editor_row.resource_name )
			marked = true
	var tell:Callable = _queue_progress.bind( script_path )
	if CaseSession.is_case_path( script_path ):
		ran = await CaseSession.run_editor( script, get_tree(), host, script_path, slot, tell )
	elif StrategySession.is_strategy_path( script_path ):
		ran = await StrategySession.run_editor( script, get_tree(), host, script_path, tell )
	else:
		if marked:
			OS.unset_environment( "TR_LAUNCH" )
		return _refused( script_path, "Not a case: %s" % script_path )

	if marked:
		OS.unset_environment( "TR_LAUNCH" )

	store_editor_run( script_path, ran )
	CaseSession.report( ran )
	if slot != null and ran.runcode != OK and ran.output.is_empty():
		ran.output.append( TR_Result.mark( _failure_text( ran ) ) )

	return ran


# One frame of records. The card and the inspector read the burst once.
func _queue_progress( piece:Dictionary, path:String ) -> void:
	_progress_path = path
	_progress_pieces.append( piece )
	if _progress_queued:
		return

	_progress_queued = true
	_flush_progress.call_deferred()


func _flush_progress() -> void:
	var path:String = _progress_path
	var pieces:Array = _progress_pieces.duplicate()
	_progress_pieces.clear()
	_progress_queued = false
	if path == "" or pieces.is_empty():
		return

	test_recorded.emit( path, pieces )


func _refused( script_path:String, why:String ) -> TR_Result:
	var ran:TR_Result = TR_Result.new()
	ran.path = script_path
	ran.status = CaseSession.Status.FAIL
	ran.runcode = FAILED
	ran.output.append( TR_Result.mark( why ) )
	return ran


# Log lines when the level includes Info, and always when the run failed.
func _info_text( ran:TR_Result ) -> String:
	if not Log.allows( lvl, Log.Level.INFO ) and ran.runcode == OK:
		return ""

	if ran.output.is_empty():
		return "Empty"

	return "\n".join( TR_Result.plain( ran.output ) )


func _status_label( td:Dictionary ) -> String:
	var status:Status = td.status
	var phase_name:String = ""
	var phase_v:Variant = td.get( &"phase", CaseSession.Phase.RUN )
	if phase_v is int:
		var key:Variant = CaseSession.Phase.find_key( phase_v )
		if key != null:
			phase_name = str( key )
	var code:int = FAILED
	var ret:Variant = td.get( &"retcode", FAILED )
	if ret is int:
		code = ret
	return TR_Result.label( status, code, "", phase_name )


func _failure_text( row:TR_Result ) -> String:
	if not row.output.is_empty():
		return "\n".join( TR_Result.plain( row.output ) )

	if row.reason != "":
		return row.reason

	return TR_Result.label( row.status, row.runcode, "", row.phase_name() )


# EditorScript is the panel or the menu. A missing callback skips the walk.
func _editor_rows( paths:PackedStringArray, editor_rows:Callable ) -> bool:
	if not editor_rows.is_valid():
		return false

	var walked:Variant = await editor_rows.call( paths )
	if walked is bool:
		return walked

	return false


# Tell listeners the report is ready, then the menu's callback or the printed report.
func _finish_batch( id:int, paths:PackedStringArray, after_batch:Callable ) -> void:
	host_batch.emit( id, paths )
	if after_batch.is_valid():
		await after_batch.call( id, paths )
	else:
		_show_report( id, paths )


# The host already wrote the report. The toast is the exit line.
# A column click defers this launch. The frame leaves that flush before the pack export,
# which opens the editor progress dialog, and it draws the Running cards first.
func _host_batch( id:int, batch:PackedStringArray, should_halt:Callable ) -> bool:
	await _paint_results()
	host_started.emit( id, batch )
	await _paint_results()
	var on_row:Callable = func( row:TR_Result ) -> void:
		host_row.emit( id, row )
		# The tree keeps the cell. This is the same file EditorScript writes.
		if row.path != "":
			store_editor_run( row.path, row )
	var on_text:Callable = Callable()
	if batch.size() == 1:
		on_text = func( text:String ) -> void:
			host_line.emit( batch[ 0 ], text )
	var ran:Dictionary = await HostLaunch.start( id, batch, should_halt, on_row, on_text )
	var started:bool = ran.ok
	if started:
		var output:Array = []
		var stored:Variant = ran.output
		if stored is Array:
			output = stored
		_toast_report( output, str( ran.summary ) )
	return started




## Paths and the reason [method can_resolve_targets] reports. The error is empty on a hit.
func _target_match( spec:String ) -> Dictionary:
	var none := PackedStringArray()
	var token:String = spec.strip_edges()
	if token.is_empty():
		return { &"paths": none, &"error": "empty target" }

	if token.to_lower() == "all":
		var all_paths:Array[String] = []
		for g:Variant in groups:
			var gd:Dictionary = g
			for s:Variant in gd.scripts:
				var sd:Dictionary = s
				all_paths.append( str( sd.path ) )
		return { &"paths": PackedStringArray( all_paths ), &"error": "" }

	if token.to_lower().begins_with( "group:" ):
		var gname:String = token.substr( 6 ).strip_edges()
		if gname.is_empty():
			return { &"paths": none, &"error": "group: requires a name" }
		var matched:Array[String] = []
		for g:Variant in groups:
			var gd:Dictionary = g
			if not _group_spec_matches( gd, gname ):
				continue
			for s:Variant in gd.scripts:
				var sd:Dictionary = s
				matched.append( str( sd.path ) )
		if matched.is_empty():
			return {
				&"paths": none,
				&"error": "unknown group '%s'" % gname,
			}
		return { &"paths": PackedStringArray( matched ), &"error": "" }

	if token.begins_with( "res://" ) or token.begins_with( "user://" ):
		if not ResourceLoader.exists( token ) and not FileAccess.file_exists( token ):
			return {
				&"paths": none,
				&"error": "script not found: %s" % token,
			}
		return { &"paths": PackedStringArray( [ token ] ), &"error": "" }

	var basename:String = token
	if not basename.ends_with( ".gd" ):
		basename = basename + ".gd"
	var hits:Array[String] = []
	for g:Variant in groups:
		var gd:Dictionary = g
		for s:Variant in gd.scripts:
			var sd:Dictionary = s
			var f:String = str( sd.file )
			var p:String = str( sd.path )
			if f == basename or f == token or p.ends_with( "/" + basename ):
				hits.append( p )
	if hits.is_empty():
		return {
			&"paths": none,
			&"error": "no test matching '%s'" % token,
		}
	if hits.size() > 1:
		return {
			&"paths": none,
			&"error": "ambiguous test name '%s' (%d matches)" % [token, hits.size()],
		}
	return { &"paths": PackedStringArray( hits ), &"error": "" }


## Rescan when the configured folders changed, or when nothing is cached yet.
func _ensure_roots() -> void:
	if groups.is_empty() \
	or case_paths != TR_Opts.cases_roots():
		reload()


func _groups_from_tree( nodes:Array, prefix:String ) -> Array:
	var out:Array = []
	for node_v:Variant in nodes:
		if not node_v is Dictionary:
			continue
		var node:Dictionary = node_v
		var leaf:String = str( node.name )
		var gname:String = leaf if prefix.is_empty() else prefix + "/" + leaf
		var scripts_raw:Array = node.test_scripts
		if not scripts_raw.is_empty():
			var scripts:Array = []
			var folder_path:String = str( node.folder_path )
			for f:Variant in scripts_raw:
				scripts.append( {
					&"file": str( f ),
					&"path": folder_path.path_join( str( f ) ),
				} )
			out.append( {
				&"group": gname,
				&"folder": folder_path,
				&"scripts": scripts,
			} )
		var kids:Array = node.children
		if not kids.is_empty():
			out.append_array( _groups_from_tree( kids, gname ) )
	return out


# One walk per case root. Files in the root sit beside the child folders.
func _scan_cases() -> Array:
	var roots:PackedStringArray = case_paths
	if roots.is_empty():
		roots = TR_Opts.cases_roots()
		case_paths = roots

	var out:Array = []
	for root:String in roots:
		var files:Array[String] = StrategySession.row_files( root )
		var tree:Array[Dictionary] = TestScan.collect_test_tree(
				root, max_scan_depth, StrategySession.is_row_name, _folder_filter )
		var label:String = root.get_file()
		if label.is_empty():
			label = root
		else:
			# The full path when two folders share that name.
			var copies:int = 0
			for other:String in roots:
				if other.get_file() == label:
					copies += 1
			if copies > 1:
				label = root
		out.append( {
			&"root": root,
			&"label": label,
			&"files": files,
			&"tree": tree,
		} )
	return out


# Flat groups for TESTS_LIST. A folder with no scripts is left out.
func _groups_from_scan( scan:Array ) -> Array:
	var out:Array = []
	for entry_v:Variant in scan:
		if not ( entry_v is Dictionary ):
			continue

		var entry:Dictionary = entry_v
		var root:String = str( entry.root )
		var label:String = str( entry.label )
		var raw_files:Variant = entry.files
		if raw_files is Array:
			var files:Array = raw_files
			if not files.is_empty():
				out.append( {
					&"group": label,
					&"folder": root,
					&"scripts": _script_rows( root, files ),
				} )

		var nested:Array = []
		var raw_tree:Variant = entry.tree
		if raw_tree is Array:
			var tree:Array = raw_tree
			nested = _groups_from_tree( tree, label )
		for g:Variant in nested:
			if not ( g is Dictionary ):
				continue

			var gd:Dictionary = g
			var scripts:Array = gd.scripts
			if scripts.is_empty():
				continue

			out.append( gd )
	return out


func _script_rows( folder:String, files:Array ) -> Array:
	var scripts:Array = []
	for f:Variant in files:
		var file_name:String = str( f )
		scripts.append( {
			&"file": file_name,
			&"path": folder.path_join( file_name ),
		} )
	return scripts


func _group_spec_matches( gd:Dictionary, spec:String ) -> bool:
	var want:String = spec.to_lower()
	var gn:String = str( gd.group ).to_lower()
	if gn == want \
	or gn.begins_with( want + "/" ):
		return true
	var folder:String = str( gd.folder )
	return folder.get_file().to_lower() == want \
	or folder.get_file().to_pascal_case().to_lower() == want


func _result_lvl( results:Dictionary ) -> int:
	var got:Variant = results.get( &"lvl", Log.Level.DEFAULT )
	if got is int:
		return got
	return Log.Level.DEFAULT


#region Report
#MARK: Report
func                        __Report_________________              ()->void:pass
# │ ___                   _
# │| _ \___ _ __  ___ _ _| |_
# │|   / -_) '_ \/ _ \ '_|  _|
# │|_|_\___| .__/\___/_|  \__|
# ╰────────|_|─────────────────

# A context-menu launch has no panel callback.
func _show_report( _id:int, _paths:PackedStringArray ) -> void:
	for row:TR_Result in CaseSession.load_report():
		row.show()


# A child that wrote no case line still leaves its process text.
func _toast_report( captured:Array, empty_toast:String ) -> void:
	var rows:Array[TR_Result] = CaseSession.load_report()
	if rows.is_empty():
		for entry:Variant in captured:
			var text:String = str( entry ).strip_edges()
			if text != "":
				printerr( text )
	_toast( empty_toast )


# A headless editor has no toaster.
func _toast( text:String ) -> void:
	if DisplayServer.get_name() == "headless":
		return
	EditorInterface.get_editor_toaster().push_toast( text )


func _dict_launch( entry:Dictionary ) -> int:
	var value:Variant = entry.get( &"launch", 0 )
	if value is int:
		return value

	if value is float:
		var number:float = value
		return int( number )

	return 0


func _format_log( results:Dictionary ) -> String:
	var lines:Array = []
	var tests_v:Array = results.tests
	var launch_name:String = ""
	for item:Variant in tests_v:
		if not item is Dictionary:
			continue

		var first:Dictionary = item
		launch_name = CaseSession.launch_def( _dict_launch( first ) ).name
		break

	var head:Array[String] = [
		"run_id=%s" % str( results.run_id ),
	]
	if launch_name != "":
		head.append( "launch=%s" % launch_name )
	head.append( "ok=%s" % str( results.ok ) )
	head.append( "ran=%s" % str( results.ran ) )
	head.append( "passed=%s" % str( results.passed ) )
	head.append( "failed=%s" % str( results.failed ) )
	head.append( "lvl=%s" % Log.level_name( _result_lvl( results ) ) )
	head.append( "parallel=%s" % str( results.parallel ) )
	head.append( "godot=%s" % str( results.godot ) )
	lines.append( " ".join( PackedStringArray( head ) ) )
	if tests_v.size() > 1:
		lines.append( "" )
		lines.append( format_summary_table( results, false ) )
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue
		var td:Dictionary = t
		lines.append( "" )
		lines.append( "=== %s [%s] launch=%s retcode=%s ===" % [
				str( td.path ),
				_status_label( td ),
				CaseSession.launch_def( _dict_launch( td ) ).name,
				str( td.retcode ),
		] )
		var why:String = str( td.get( &"reason", "" ) )
		if why != "":
			lines.append( why )
		for line:String in TR_Result.weave( td.get( &"output", [] ), td.get( &"sections", [] ) ):
			lines.append( line )
	return "\n".join( lines )


func _write_text( path:String, text:String ) -> void:
	var f:FileAccess = FileAccess.open( path, FileAccess.WRITE )
	if f == null:
		push_warning(
				"TestRunnerService: failed to write %s: %s"
				% [path, error_string( FileAccess.get_open_error() )]
		)
		return
	var _ok:bool = f.store_string( text )
	f.close()


func _load_last_json() -> Dictionary:
	if not FileAccess.file_exists( LAST_JSON_PATH ):
		return {}
	var raw:String = FileAccess.get_file_as_string( LAST_JSON_PATH )
	if raw.is_empty():
		return {}
	var parsed:Variant = JSON.parse_string( raw )
	if parsed is Dictionary:
		return parsed
	return {}


## Color the logger's WARNING label. The stored line stays plain.
func _color_output_line( line:String ) -> String:
	if line.begins_with( "WARNING:" ):
		return "[color=gold]WARNING[/color]" + line.substr( 7 )
	return line
#endregion Report
