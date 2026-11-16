@tool
extends Node

## Headless façade for TestRunner discovery and batch runs.
## Owned by the TestRunner EditorPlugin. Safe for Command Server callers.
## A [TR_Case] script runs through [TR_CaseSession] in this editor. The batch
## runner owns each script.
## UI (main_panel) remains the Tree view; this object owns agent-facing state.
## Default batch is sequential. The batch reads [code]opts.parallel[/code] when it starts.

const TestScan = preload( "uid://dk7mscanwalk1" )
const Log = preload( "uid://br7jtx5cntuan" )
const _BATCH_UID := "uid://bsx0nrerfipri"

const LAST_JSON_PATH:String = "user://test_runner_last.json"
const RESULTS_DIR:String = "user://test_runner_results"
const DEFAULT_CASE_PATH:String = TR_Opts.DEFAULT_CASES_DIR


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Defaults. A caller can replace the paths and the ceiling before a run.

## Folders of TR_Case scripts.
var case_paths:PackedStringArray = PackedStringArray([DEFAULT_CASE_PATH])

## Junction and symlink cycle guard. Not a group-name depth limit.
var max_scan_depth:int = TestScan.DEFAULT_MAX_SCAN_DEPTH

## Inclusive [constant Log.Level] copied onto each instance as [code]local_lvl[/code].
var lvl:int = Log.Level.DEFAULT

# Discovery filter. Accepts every folder. Children may hold the scripts.
var _folder_filter:Callable = default_folder_filter

# [method reload] fills this.

## Cached groups from the last discovery. Each entry is group, folder, and scripts.
var groups:Array = []

# [method begin_run] sets the flag. The batch writes the payload when it finishes.

## True from [method begin_run] until the batch finishes.
var is_running:bool = false

## Last batch payload. Command Server reads this.
var last_results:Dictionary = {}

## Log written beside [member last_results]. Empty until a run finishes.
var last_log_path:String = ""


#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

signal flags_changed
signal tests_reloaded
signal results_cleared
signal batch_progress( current:int, total:int, entry:Dictionary )
signal batch_finished( results:Dictionary )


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
func set_lvl( level:int ) -> void:
	if lvl == level:
		return
	lvl = level
	flags_changed.emit()


## Rescan case folders and hook folders, then refresh [member groups].
func reload() -> void:
	case_paths = TR_Opts.cases_roots()
	groups = _case_groups()
	TR_Opts.scan_hooks()
	tests_reloaded.emit()


## Clear last batch results (in-memory). Does not delete log files.
func clear_results() -> void:
	last_results = {}
	last_log_path = ""
	results_cleared.emit()


func list_tests() -> Array:
	_ensure_roots()
	return groups.duplicate( true )


## Empty when [param spec] names a run. Otherwise the reason.
## [code]all[/code] stays legal when the scan has no scripts.
func can_resolve_targets( spec:String ) -> String:
	_ensure_roots()
	return str( _target_match( spec )[&"error"] )


## Script paths for a spec [method can_resolve_targets] already accepted.
## [param spec]: `all`, `group:Name`, `res://…/test_x.gd`, or basename.
func resolve_targets( spec:String ) -> PackedStringArray:
	_ensure_roots()
	var found:Dictionary = _target_match( spec )
	var why:String = str( found[&"error"] )
	assert( why.is_empty() )
	var paths:PackedStringArray = found[&"paths"]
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
		on_done:Callable
) -> void:
	assert( can_begin_run().is_empty() )
	assert( not paths.is_empty() )
	assert( on_done.is_valid() )

	is_running = true
	# Deferred so the runner owns the async stack (caller is sync begin_execute).
	_runner().call_deferred( &"start", paths, opts, on_done )


func report_progress( current:int, total:int, entry:Dictionary ) -> void:
	batch_progress.emit( current, total, entry )


func report_finished( results:Dictionary ) -> void:
	batch_finished.emit( results )


## Write the batch json and log. Called by the runner after each script.
func store_results( results:Dictionary, run_id:String ) -> void:
	var abs_dir:String = ProjectSettings.globalize_path( RESULTS_DIR )
	var mk:Error = DirAccess.make_dir_recursive_absolute( abs_dir )
	if mk != OK and not DirAccess.dir_exists_absolute( abs_dir ):
		push_warning( "TestRunnerService: cannot create %s" % RESULTS_DIR )

	var json_path:String = RESULTS_DIR.path_join( "%s.json" % run_id )
	var text_path:String = RESULTS_DIR.path_join( "%s.log" % run_id )
	results["log_path"] = json_path

	var json_text:String = JSON.stringify( results, "\t" )
	_write_text( json_path, json_text )
	_write_text( LAST_JSON_PATH, json_text )
	_write_text( text_path, _format_log( results ) )


## Write one editor run into [constant RESULTS_DIR]. A batch writes its own file.
func store_editor_run( script_path:String, ran:Dictionary ) -> void:
	var stamp:String = Time.get_datetime_string_from_system( false, true )
	stamp = stamp.replace( ":", "-" ).replace( " ", "_" )
	var run_id:String = "run_%s" % stamp
	var retcode:int = TR_CaseSession.TEST_FAILED
	var got:Variant = ran.get( "retcode", TR_CaseSession.TEST_FAILED )
	if got is int:
		retcode = got
	var passed:bool = retcode == TR_CaseSession.TEST_OK
	var output:Array = []
	var raw:Variant = ran.get( "output", [] )
	if raw is Array:
		output = raw
	var entry:Dictionary = {
		"path": script_path,
		"group": group_for_path( script_path ),
		"retcode": retcode,
		"status": str( ran.get( "status", "FAILED" ) ),
		"output": output,
	}
	var got_sections:Variant = ran.get( "sections", [] )
	if got_sections is Array:
		var rows:Array = got_sections
		if not rows.is_empty():
			entry["sections"] = rows
	var results:Dictionary = {
		"ok": passed,
		"ran": 1,
		"passed": 1 if passed else 0,
		"failed": 0 if passed else 1,
		"lvl": lvl,
		"parallel": false,
		"run_id": run_id,
		"godot": str( Engine.get_version_info().get( "string", "" ) ),
		"log_path": "",
		"tests": [ entry ],
	}
	store_results( results, run_id )
	last_results = results
	last_log_path = str( results.get( "log_path", "" ) )


## Group whose folder contains [param script_path]. The parent folder name otherwise.
func group_for_path( script_path:String ) -> String:
	var best:String = ""
	var best_len:int = -1
	for g:Variant in groups:
		var gd:Dictionary = g
		var folder:String = str( gd.get( "folder", "" ) )
		if script_path.begins_with( folder + "/" ) \
		or script_path.begins_with( folder + "\\" ):
			if folder.length() > best_len:
				best = str( gd.get( "group", "" ) )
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
		var scripts:Array = gd.get( "scripts", [] )
		lines.append( "  [%s] %s (%d)" % [
				str( gd.get( "group", "" ) ),
				str( gd.get( "folder", "" ) ),
				scripts.size(),
		] )
		for s:Variant in scripts:
			var sd:Dictionary = s
			lines.append( "    - %s" % str( sd.get( "file", "" ) ) )
	return "\n".join( lines )


## One line per suite + recap. Used by TCP/MCP and log files.
func format_summary_table( results:Dictionary, bbcode:bool = true ) -> String:
	var tests_v:Array = results.get( "tests", [] )
	var passed:int = 0
	passed = results.get( "passed", 0 )
	var failed:int = 0
	failed = results.get( "failed", 0 )
	var lines:PackedStringArray = PackedStringArray()
	var _n:int = lines.append( "[b]Summary[/b]" if bbcode else "Summary" )
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue
		var td:Dictionary = t
		var status:String = str( td.get( "status", "" ) )
		var group:String = str( td.get( "group", "" ) )
		var path:String = str( td.get( "path", "" ) )
		var file:String = path.get_file()
		if file.is_empty():
			file = path
		if bbcode:
			var color:String = "yellowgreen" if status == "OK" else "tomato"
			_n = lines.append( "  [color=%s]%s[/color]  %s  [i]%s[/i]" % [
					color, status, group, file ] )
		else:
			_n = lines.append( "  %s  %s  %s" % [status, group, file] )
	var recap:String = "%d passed, %d failed" % [passed, failed]
	_n = lines.append( "" )
	if bbcode:
		var recap_color:String = "yellowgreen" if failed == 0 else "tomato"
		_n = lines.append( "[b][color=%s]%s[/color][/b]" % [recap_color, recap] )
	else:
		_n = lines.append( recap )
	if failed > 0:
		for t:Variant in tests_v:
			if not ( t is Dictionary ):
				continue
			var td:Dictionary = t
			if str( td.get( "status", "" ) ) == "OK":
				continue
			var path:String = str( td.get( "path", "" ) )
			if bbcode:
				_n = lines.append( "  [color=tomato]FAIL[/color]  %s" % path )
			else:
				_n = lines.append( "  FAIL  %s" % path )
	return "\n".join( lines )


## Serialize results for TCP/MCP: OK line + BBCode body.
## Multi-suite runs print a compact table first. Per-suite logs follow only
## for failures, or for every suite when info is open / a single test.
## Full JSON stays in [member last_log_path] — do not dump it here; `[` in
## JSON arrays is not BBCode and [method @GlobalScope.print_rich] would eat it.
func format_results_reply( results:Dictionary, heading:String = "TESTS_RUN complete" ) -> String:
	if results.has( "error" ) and str( results.get( "error", "" ) ) != "":
		var err:String = str( results["error"] )
		var tests:Array = results.get( "tests" )
		if tests.is_empty():
			return "ERROR: %s" % err
	# Always OK: prefix for parseable multi-line; body carries status in BBCode.
	# Agent exit codes: godot-cmd treats OK: as success of the *command*, not tests.
	var header:String = "OK: %s ran=%s passed=%s failed=%s log=%s" % [
			heading,
			str( results.get( "ran", 0 ) ),
			str( results.get( "passed", 0 ) ),
			str( results.get( "failed", 0 ) ),
			str( results.get( "log_path", last_log_path ) ),
	]
	var lines:PackedStringArray = PackedStringArray()
	var _n:int = lines.append( header )
	var tests_v:Array = results.get( "tests", [] )
	var use_lvl:int = _result_lvl( results )
	var dump_all:bool = Log.allows( use_lvl, Log.Level.INFO ) \
			or tests_v.size() <= 1
	if tests_v.size() > 1:
		_n = lines.append( "" )
		_n = lines.append( format_summary_table( results, true ) )
	var dumped:bool = false
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue
		var td:Dictionary = t
		var status:String = str( td.get( "status", "" ) )
		if not dump_all and status == "OK":
			continue
		dumped = true
		var color:String = "yellowgreen" if status == "OK" else "tomato"
		_n = lines.append( "" )
		_n = lines.append( "[b]%s[/b]  [color=%s]%s[/color]  [i]%s[/i]" % [
				str( td.get( "group", "" ) ),
				color,
				status,
				str( td.get( "path", "" ) ),
		] )
		for o:Variant in td.get( "output", [] ):
			_n = lines.append( "\t%s" % _color_output_line( str( o ) ) )
		for extra:Variant in _section_lines( td.get( "sections", [] ) ):
			var extra_text:String = str( extra )
			if extra_text == "":
				_n = lines.append( "" )
			else:
				_n = lines.append( "\t%s" % extra_text )
	if dumped and tests_v.size() > 1:
		var failed:int = 0
		failed = results.get( "failed", 0 )
		var passed:int = 0
		passed = results.get( "passed", 0 )
		var recap:String = "%d passed, %d failed" % [passed, failed]
		var recap_color:String = "yellowgreen" if failed == 0 else "tomato"
		_n = lines.append( "" )
		_n = lines.append( "[b][color=%s]%s[/color][/b]" % [recap_color, recap] )
	return "\n".join( lines )

#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _runner() -> Node:
	var found:Node = get_node_or_null( ^"Runner" )
	if found != null:
		return found
	var batch_scr:GDScript = load( _BATCH_UID ) as GDScript
	var created:Node = batch_scr.new()
	created.name = "Runner"
	created.set( &"service", self )
	add_child( created )
	return created


## Paths and the reason [method can_resolve_targets] reports. The error is empty on a hit.
func _target_match( spec:String ) -> Dictionary:
	var none := PackedStringArray()
	var token:String = spec.strip_edges()
	if token.is_empty():
		return { &"paths": none, &"error": "empty target" }

	if token.to_lower() == "all":
		var all_paths := PackedStringArray()
		for g:Variant in groups:
			var gd:Dictionary = g
			for s:Variant in gd.get( "scripts", [] ):
				var sd:Dictionary = s
				if all_paths.append( str( sd.get( "path", "" ) ) ):
					push_error( "TestRunnerService._target_match: append failed" )
		return { &"paths": all_paths, &"error": "" }

	if token.to_lower().begins_with( "group:" ):
		var gname:String = token.substr( 6 ).strip_edges()
		if gname.is_empty():
			return { &"paths": none, &"error": "group: requires a name" }
		var matched := PackedStringArray()
		for g:Variant in groups:
			var gd:Dictionary = g
			if not _group_spec_matches( gd, gname ):
				continue
			for s:Variant in gd.get( "scripts", [] ):
				var sd:Dictionary = s
				if matched.append( str( sd.get( "path", "" ) ) ):
					push_error( "TestRunnerService._target_match: append failed" )
		if matched.is_empty():
			return {
				&"paths": none,
				&"error": "unknown group '%s'" % gname,
			}
		return { &"paths": matched, &"error": "" }

	if token.begins_with( "res://" ) or token.begins_with( "user://" ):
		if not ResourceLoader.exists( token ) and not FileAccess.file_exists( token ):
			return {
				&"paths": none,
				&"error": "script not found: %s" % token,
			}
		var one := PackedStringArray()
		if one.append( token ):
			push_error( "TestRunnerService._target_match: append failed" )
		return { &"paths": one, &"error": "" }

	var basename:String = token
	if not basename.ends_with( ".gd" ):
		basename = basename + ".gd"
	var hits := PackedStringArray()
	for g:Variant in groups:
		var gd:Dictionary = g
		for s:Variant in gd.get( "scripts", [] ):
			var sd:Dictionary = s
			var f:String = str( sd.get( "file", "" ) )
			var p:String = str( sd.get( "path", "" ) )
			if f == basename or f == token or p.ends_with( "/" + basename ):
				if hits.append( p ):
					push_error( "TestRunnerService._target_match: append failed" )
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
	return { &"paths": hits, &"error": "" }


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
		var leaf:String = str( node.get( "name", "" ) )
		var gname:String = leaf if prefix.is_empty() else prefix + "/" + leaf
		var scripts_raw:Array = node.get( "test_scripts", [] )
		if not scripts_raw.is_empty():
			var scripts:Array = []
			var folder_path:String = str( node.get( "folder_path", "" ) )
			for f:Variant in scripts_raw:
				scripts.append( {
					"file": str( f ),
					"path": folder_path.path_join( str( f ) ),
				} )
			out.append( {
				"group": gname,
				"folder": folder_path,
				"scripts": scripts,
			} )
		var kids:Array = node.get( "children", [] )
		if not kids.is_empty():
			out.append_array( _groups_from_tree( kids, gname ) )
	return out


## TR_Case groups under [member case_paths]. Names start with [code]Cases[/code].
func _case_groups() -> Array:
	var roots:PackedStringArray = case_paths
	if roots.is_empty():
		roots = TR_Opts.cases_roots()
		case_paths = roots
	var out:Array = []
	if roots.size() == 1:
		out.append_array( _case_groups_under( roots[0], "Cases" ) )
		return out
	for root:String in roots:
		var label:String = "Cases/" + TR_Opts.case_leaf( root, roots )
		out.append_array( _case_groups_under( root, label ) )
	return out


func _case_groups_under( root:String, label:String ) -> Array:
	var out:Array = []
	var root_files:Array[String] = TR_StrategySession.row_files( root )
	if not root_files.is_empty():
		out.append( {
			"group": label,
			"folder": root,
			"scripts": _script_rows( root, root_files ),
		} )
	var tree:Array[Dictionary] = TestScan.collect_test_tree(
			root, max_scan_depth, _gd_file_filter, _folder_filter )
	var nested:Array = _groups_from_tree( tree, label )
	for g:Variant in nested:
		if not ( g is Dictionary ):
			continue
		var gd:Dictionary = g
		var folder:String = str( gd.get( "folder", "" ) )
		var files:Array[String] = TR_StrategySession.row_files( folder )
		if files.is_empty():
			continue
		gd["scripts"] = _script_rows( folder, files )
		out.append( gd )
	return out


func _script_rows( folder:String, files:Array ) -> Array:
	var scripts:Array = []
	for f:Variant in files:
		var file_name:String = str( f )
		scripts.append( {
			"file": file_name,
			"path": folder.path_join( file_name ),
		} )
	return scripts


func _gd_file_filter( filename:String ) -> bool:
	return filename.ends_with( ".gd" )


func _group_spec_matches( gd:Dictionary, spec:String ) -> bool:
	var want:String = spec.to_lower()
	var gn:String = str( gd.get( "group", "" ) ).to_lower()
	if gn == want \
	or gn.begins_with( want + "/" ):
		return true
	var folder:String = str( gd.get( "folder", "" ) )
	return folder.get_file().to_lower() == want \
	or folder.get_file().to_pascal_case().to_lower() == want


func _result_lvl( results:Dictionary ) -> int:
	var got:Variant = results.get( "lvl", Log.Level.DEFAULT )
	if got is int:
		return got
	return Log.Level.DEFAULT


func _format_log( results:Dictionary ) -> String:
	var lines:Array = []
	lines.append( "run_id=%s ok=%s ran=%s passed=%s failed=%s lvl=%s parallel=%s godot=%s" % [
			str( results.get( "run_id", "" ) ),
			str( results.get( "ok", false ) ),
			str( results.get( "ran", 0 ) ),
			str( results.get( "passed", 0 ) ),
			str( results.get( "failed", 0 ) ),
			Log.level_name( _result_lvl( results ) ),
			str( results.get( "parallel", false ) ),
			str( results.get( "godot", "" ) ),
	] )
	var tests_v:Array = results.get( "tests", [] )
	if tests_v.size() > 1:
		lines.append( "" )
		lines.append( format_summary_table( results, false ) )
	for t:Variant in tests_v:
		if not ( t is Dictionary ):
			continue
		var td:Dictionary = t
		lines.append( "" )
		lines.append( "=== %s [%s] retcode=%s ===" % [
				str( td.get( "path", "" ) ),
				str( td.get( "status", "" ) ),
				str( td.get( "retcode", "" ) ),
		] )
		for line:Variant in td.get( "output", [] ):
			lines.append( str( line ) )
		for extra:Variant in _section_lines( td.get( "sections", [] ) ):
			lines.append( str( extra ) )
	return "\n".join( lines )


## Lines for hook blocks. A blank line, then a title, then the body.
func _section_lines( sections:Variant ) -> Array:
	var lines:Array = []
	if not sections is Array:
		return lines
	var rows:Array = sections
	for row:Variant in rows:
		if not row is Dictionary:
			continue
		var hd:Dictionary = row
		var title:String = str( hd.get( "name", "" ) ).strip_edges()
		var text:String = str( hd.get( "text", "" ) ).strip_edges()
		if title == "" or text == "":
			continue
		lines.append( "" )
		lines.append( "--- %s ---" % title )
		for part:String in text.split( "\n" ):
			lines.append( part )
	return lines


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
