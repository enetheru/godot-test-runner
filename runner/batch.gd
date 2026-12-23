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

	# The panel and the tree listen to the selection the service opens here.
	service.begin_selection()
	if use_parallel:
		_run_parallel( paths, results, run_id, on_done )
	else:
		var stopped:bool = await _run_sequential( paths, results, run_id )
		_finish( results, on_done, stopped )


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# Each script is one [method TR_Service.process_test]. Cancel stops before the next one.
# True when the walk stopped early.
func _run_sequential(
			paths:PackedStringArray,
			results:Dictionary,
			run_id:String ) -> bool:
	var total:int = paths.size()
	var i:int = 0
	for path:String in paths:
		if service.is_halting():
			return true

		i += 1
		var ran:TR_Result = await service.process_test( path )
		var entry:Dictionary = _record( results, path, ran )
		var tests_arr:Array = results.tests
		tests_arr.append( entry )
		service.report_progress( i, total, entry )
		# Persist after each test so a crash mid-batch keeps partial progress.
		service.store_results( results, run_id )

	return false


## Each script is one [method TR_Service.process_test], started without waiting.
## The panel sees every case. The calls overlap. Default runs stay sequential.
func _run_parallel(
			paths:PackedStringArray,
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
		_finish( results, on_done, false )
		return

	for i:int in total:
		# No await. Each slot is one process_test, and the slots overlap.
		@warning_ignore("missing_await")
		_run_slot(
				paths[i],
				i,
				total,
				results,
				run_id,
				left,
				on_done
		)


# One overlapping script. The summary slot keeps discovery order.
func _run_slot(
			path:String,
			index:int,
			total:int,
			results:Dictionary,
			run_id:String,
			left:Array,
			on_done:Callable ) -> void:
	var ran:TR_Result = await service.process_test( path )
	var entry:Dictionary = _record( results, path, ran )
	var tests_arr:Array = results.tests
	tests_arr[index] = entry

	var done_n:int = results.ran
	service.report_progress( done_n, total, entry )
	service.store_results( results, run_id )

	left[0] = left[0] - 1
	if left[0] <= 0:
		_finish( results, on_done, service.is_halting() )


# The panel row and the command reply share this entry.
func _record( results:Dictionary, path:String, ran:TR_Result ) -> Dictionary:
	var entry:Dictionary = service.stored_entry( path, ran, service.group_for_path( path ) )
	results.ran = results.ran + 1
	if ran.runcode == OK:
		results.passed = results.passed + 1
	else:
		results.failed = results.failed + 1
		results.ok = false
	return entry


# The selection closes before the command receives the summary.
func _finish( results:Dictionary, on_done:Callable, stopped:bool ) -> void:
	service.end_selection( stopped )
	service.last_results = results
	service.last_log_path = str( results.log_path )
	service.is_running = false
	service.report_finished( results )
	if on_done.is_valid():
		on_done.call( results )
