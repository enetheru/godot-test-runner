@tool
extends Node

##[codeblock lang=text]
##│ ___       _      _
##│| _ ) __ _| |_ __| |_
##│| _ \/ _` |  _/ _| ' \
##│|___/\__,_|\__\__|_||_|
##╰─────────────────────────
##[/codeblock]Runs one batch for the test runner service.
##
## Description.
##[br][br]
## More detail…

## Sequential by default. Parallel launches every script without awaiting the previous.

const CaseSession = preload("uid://blrcpfnrs606p")
const StrategySession = preload("uid://yfn2jm4gvf36")
const RunHost = CaseSession.RunHost

const TR_Service = preload( "uid://dmaf85hvsuhon" )


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

## Owner. The service assigns this before [method start].
var service:TR_Service


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## [param service] is already marked running. Completes via [param on_done].
func start(
		paths:PackedStringArray,
		opts:Dictionary,
		on_done:Callable ) -> void:
	var use_lvl:int = service.lvl
	var got_lvl:Variant = opts.get( &"lvl", service.lvl )
	if got_lvl is int:
		use_lvl = got_lvl
	var use_parallel:bool = opts.get( &"parallel", false )
	var stamp:String = Time.get_datetime_string_from_system( false, true )
	stamp = stamp.replace( ":", "-" ).replace( " ", "_" )
	var run_id:String = "run_%s" % stamp

	var results:Dictionary = {
		&"ok": true,
		&"ran": 0,
		&"passed": 0,
		&"failed": 0,
		&"lvl": use_lvl,
		&"parallel": use_parallel,
		&"run_id": run_id,
		&"godot": str( Engine.get_version_info().string ),
		&"log_path": "",
		&"tests": [],
	}

	if use_parallel:
		_run_parallel( paths, use_lvl, results, run_id, on_done )
	else:
		await _run_sequential( paths, use_lvl, results, run_id )
		_finish( results, on_done )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _run_sequential(
			paths:PackedStringArray,
			use_lvl:int,
			results:Dictionary,
			run_id:String ) -> void:
	var total:int = paths.size()
	var i:int = 0
	for path:String in paths:
		i += 1
		var entry:Dictionary = await _run_one( path, use_lvl )
		var tests_arr:Array = results.tests
		tests_arr.append( entry )
		results.ran = results.ran + 1
		if entry.retcode == OK:
			results.passed = results.passed + 1
		else:
			results.failed = results.failed + 1
			results.ok = false
		service.report_progress( i, total, entry )
		# Persist after each test so a crash mid-batch keeps partial progress.
		service.store_results( results, run_id )


## Parallel batch: same launch model as TestRunner UI process_selection.
## Why flag exists: sequential-only could not prove suite isolation under real
## concurrent load (UI Run-all). Default remains sequential.
func _run_parallel(
			paths:PackedStringArray,
			use_lvl:int,
			results:Dictionary,
			run_id:String,
			on_done:Callable ) -> void:
	var total:int = paths.size()
	# Array box so each worker mutates one shared remaining-count (int by value would not).
	var left:Array = [ total ]
	# Slots preserve discovery order in the reply even when finish order differs.
	var slots:Array = []
	var resize_err:int = slots.resize( total )
	assert( resize_err )
	for i:int in total:
		slots[i] = null
	results.tests = slots

	if total == 0:
		_finish( results, on_done )
		return

	for i:int in total:
		# No await — fire concurrent coroutines like process_test(file_item).
		@warning_ignore("missing_await")
		_run_slot(
				paths[i],
				i,
				total,
				use_lvl,
				results,
				run_id,
				left,
				on_done
		)


func _run_slot(
			path:String,
			index:int,
			total:int,
			use_lvl:int,
			results:Dictionary,
			run_id:String,
			left:Array,
			on_done:Callable ) -> void:
	var entry:Dictionary = await _run_one( path, use_lvl )
	var tests_arr:Array = results.tests
	tests_arr[index] = entry

	if entry.retcode == OK:
		results.passed = results.passed + 1
	else:
		results.failed = results.failed + 1
		results.ok = false
	results.ran = results.ran + 1

	var done_n:int = results.ran
	service.report_progress( done_n, total, entry )
	service.store_results( results, run_id )

	left[0] = left[0] - 1
	if left[0] <= 0:
		_finish( results, on_done )


func _finish( results:Dictionary, on_done:Callable ) -> void:
	service.last_results = results
	service.last_log_path = str( results.log_path )
	service.is_running = false
	service.report_finished( results )
	if on_done.is_valid():
		on_done.call( results )


func _run_one( script_path:String, _use_lvl:int ) -> Dictionary:
	var group_name:String = _group_for_path( script_path )
	var entry:Dictionary = {
		&"path": script_path,
		&"group": group_name,
		&"retcode": FAILED,
		&"status": CaseSession.Status.FAIL,
		&"output": [],
		&"launch": CaseSession.Launch.EDITORSCRIPT,
	}

	if not ResourceLoader.exists( script_path ) \
	and not FileAccess.file_exists( script_path ):
		entry.output = ["Resource not found: %s" % script_path]
		return entry

	var script_res:Resource = ResourceLoader.load(
			script_path,
			"",
			ResourceLoader.CACHE_MODE_REPLACE
	)
	if script_res == null \
	or not ( script_res is GDScript ):
		entry.output = ["Failed to load GDScript: %s" % script_path]
		return entry

	var script:GDScript = script_res
	if not script.can_instantiate():
		entry.output = ["Cannot instantiate: %s" % script_path]
		return entry

	if CaseSession.is_case_script( script ) \
	or StrategySession.is_strategy_script( script ):
		return await _run_loaded( script, entry )

	entry.output = ["Not a case: %s" % script_path]
	return entry


func _run_loaded( script:GDScript, entry:Dictionary ) -> Dictionary:
	var scene_tree:SceneTree = _host_tree()
	var path:String = entry.path
	var ran:TR_Result
	if CaseSession.is_case_script( script ):
		ran = await CaseSession.run_editor(
				script, scene_tree, RunHost.EDITOR, path )
	else:
		ran = await StrategySession.run_editor(
				script, scene_tree, RunHost.EDITOR, path )
	return _took( entry, ran )


func _host_tree() -> SceneTree:
	var scene_tree:SceneTree = get_tree()
	if scene_tree != null:
		return scene_tree
	var loop:MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return loop
	return null


func _took( entry:Dictionary, ran:TR_Result ) -> Dictionary:
	entry.retcode = ran.runcode
	entry.status = ran.status
	entry.phase = ran.phase
	entry.launch = ran.launch
	entry.output = ran.output
	entry.reason = ran.reason
	entry.extra = ran.extra
	if not ran.sections.is_empty():
		entry.sections = ran.sections
	return entry


func _group_for_path( script_path:String ) -> String:
	return service.group_for_path( script_path )
