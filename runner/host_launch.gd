@tool
extends RefCounted

## Start one play or headless batch.
##
## Play Editor starts the player scene in this editor. A template row launches
## the configured binary with the reused pack. Headless starts this executable
## with [code]-s[/code]. The report file is cleared first. [code]CASE_REPORT[/code]
## is set for the child and cleared before this returns.


const CaseSessionScript = preload( "uid://blrcpfnrs606p" )
const PlayPack = preload( "uid://bmt02dy5hnmht" )

const PLAYER_SCENE: String = "res://addons/enetheru.test-runner/runner/player/player.tscn"
const SCRIPT_HOST: String = "res://addons/enetheru.test-runner/runner/script_host.gd"


#                 ███████ ████████  █████  ████████ ██  ██████                 #
#                 ██         ██    ██   ██    ██    ██ ██                      #
#                 ███████    ██    ███████    ██    ██ ██                      #
#                      ██    ██    ██   ██    ██    ██ ██                      #
#                 ███████    ██    ██   ██    ██    ██  ██████                 #
func                        __________STATIC_________              ()->void:pass

## Start the host for [param id].
## [code]ok[/code] is false when the binary or the pack is missing.
## [code]summary[/code] is the exit line for a process that has already finished.
## [code]output[/code] is the text that process printed.
static func start( id: int, paths: PackedStringArray ) -> Dictionary:
	CaseSessionScript.clear_report()
	OS.set_environment( CaseSessionScript.REPORT_ENV, CaseSessionScript.report_file() )
	var outcome: Dictionary = _start_host( id, paths )
	OS.unset_environment( CaseSessionScript.REPORT_ENV )
	return outcome


static func _start_host( id: int, paths: PackedStringArray ) -> Dictionary:
	var output: Array = []
	var summary: String = ""
	var ok: bool = false
	match id:
		TR_CaseSession.Launch.PLAY_EDITOR:
			ok = _play( paths )

		TR_CaseSession.Launch.PLAY_DEBUG:
			var debug_code: int = _template( paths, true, output )
			ok = debug_code >= 0
			if ok:
				summary = "template_debug exit %d" % debug_code

		TR_CaseSession.Launch.PLAY_RELEASE:
			var release_code: int = _template( paths, false, output )
			ok = release_code >= 0
			if ok:
				summary = "template_release exit %d" % release_code

		TR_CaseSession.Launch.HEADLESS:
			var host_code: int = _script_host( paths, output )
			ok = host_code >= 0
			if ok:
				summary = "script host exit %d" % host_code

	return {
		"ok": ok,
		"summary": summary,
		"output": output,
	}


static func _play( paths: PackedStringArray ) -> bool:
	_mark_project()
	OS.set_environment( CaseSessionScript.PATH_ENV, ";".join( paths ) )
	EditorInterface.play_custom_scene( PLAYER_SCENE )
	OS.unset_environment( CaseSessionScript.PATH_ENV )
	return true


## Exit code of the template. [code]-1[/code] when the binary or the pack is missing.
static func _template( paths: PackedStringArray, debug: bool, output: Array ) -> int:
	var opts: TR_Opts = TR_Opts.shared() as TR_Opts
	var which: String = "template_debug" if debug else "template_release"
	var exe: String = opts.template_debug if debug else opts.template_release
	if exe == "" or not FileAccess.file_exists( exe ):
		printerr( "Set %s" % which )
		return -1

	var pack: String = str( PlayPack.ensure( debug, PLAYER_SCENE ) )
	if pack == "":
		printerr( "Play pack export failed" )
		return -1

	_mark_project()
	var args: PackedStringArray = PackedStringArray()
	args = _append( args, "--main-pack" )
	args = _append( args, pack )
	args = _append( args, "--" )
	for path: String in paths:
		args = _append( args, path )

	return OS.execute( exe, args, output, true )


## Exit code of the script host.
static func _script_host( paths: PackedStringArray, output: Array ) -> int:
	_mark_project()
	var args: PackedStringArray = PackedStringArray()
	args = _append( args, "--headless" )
	args = _append( args, "--path" )
	args = _append( args, ProjectSettings.globalize_path( "res://" ) )
	args = _append( args, "-s" )
	args = _append( args, SCRIPT_HOST )
	args = _append( args, "--" )
	for path: String in paths:
		args = _append( args, path )

	return OS.execute( OS.get_executable_path(), args, output, true )


static func _mark_project() -> void:
	OS.set_environment( CaseSessionScript.PROJECT_ENV, ProjectSettings.globalize_path( "res://" ) )


static func _append( args: PackedStringArray, item: String ) -> PackedStringArray:
	# append returns the Error. OK is 0, so false means the argument was stored.
	if args.append( item ):
		push_error( "host_launch._append: append failed" )
	return args


## Walk [param paths] one launch batch at a time.
## [param start_batch] receives the launch id and one batch, and returns whether it started.
## [param on_batch] is awaited with the id and the paths whose results are ready.
## [param should_stop] is checked between batches. True ends the walk and this returns true.
static func walk( id: int, paths: PackedStringArray, start_batch: Callable, on_batch: Callable, should_stop: Callable ) -> bool:
	var queue: Array[PackedStringArray] = CaseSessionScript.launch_batches( paths )
	var index: int = 0
	while index < queue.size():
		if _halted( should_stop ):
			return true

		var batch: PackedStringArray = queue[ index ]
		index += 1
		var started: bool = await _started( start_batch, id, batch )
		if _halted( should_stop ):
			if on_batch.is_valid():
				await on_batch.call( id, batch )
			return true

		var missing: PackedStringArray = PackedStringArray()
		if started and batch.size() > 1:
			missing = CaseSessionScript.unreported( batch )

		var peel: bool = not missing.is_empty()
		if on_batch.is_valid():
			if peel:
				var reported: PackedStringArray = _without( batch, missing )
				if not reported.is_empty():
					await on_batch.call( id, reported )
			else:
				await on_batch.call( id, batch )

		if peel:
			_requeue( queue, index, missing )

	return false


static func _started( start_batch: Callable, id: int, batch: PackedStringArray ) -> bool:
	if not start_batch.is_valid():
		return false

	var result: Variant = await start_batch.call( id, batch )
	return result if result is bool else false


static func _halted( should_stop: Callable ) -> bool:
	if not should_stop.is_valid():
		return false

	var stopped: Variant = should_stop.call()
	return stopped if stopped is bool else false


static func _without( paths: PackedStringArray, drop: PackedStringArray ) -> PackedStringArray:
	var kept: PackedStringArray = PackedStringArray()
	for path: String in paths:
		if drop.has( path ):
			continue

		if kept.append( path ):
			push_error( "host_launch._without: append failed" )
			break

	return kept


static func _requeue( queue: Array[PackedStringArray], index: int, missing: PackedStringArray ) -> void:
	var alone: PackedStringArray = PackedStringArray()
	if alone.append( missing[ 0 ] ):
		push_error( "host_launch._requeue: append failed" )
		return

	@warning_ignore( "return_value_discarded" )
	queue.insert( index, alone )
	if missing.size() < 2:
		return

	var rest: PackedStringArray = PackedStringArray()
	for at: int in range( 1, missing.size() ):
		if rest.append( missing[ at ] ):
			push_error( "host_launch._requeue: append failed" )
			return

	var follow: Array[PackedStringArray] = CaseSessionScript.launch_batches( rest )
	var place: int = index + 1
	for batch: PackedStringArray in follow:
		@warning_ignore( "return_value_discarded" )
		queue.insert( place, batch )
		place += 1
