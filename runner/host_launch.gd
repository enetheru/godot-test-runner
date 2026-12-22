@tool
extends RefCounted

##[codeblock lang=text]
##│ _  _        _   _                      _
##│| || |___ __| |_| |   __ _ _  _ _ _  __| |_
##│| __ / _ (_-<  _| |__/ _` | || | ' \/ _| ' \
##│|_||_\___/__/\__|____\__,_|\_,_|_||_\__|_||_|
##╰───────────────────────────────────────────────
##[/codeblock]Start one play or headless batch.
##
## Play Editor starts this executable on the player scene. A template row launches
## the configured binary with the reused pack. Either player starts with
## [code]--headless[/code] unless a case in the batch sets
## [constant TR_Case.Flags.NEEDS_WINDOW]. Headless starts this executable
## with [code]-s[/code]. The editor keeps processing while that child runs.
## The report file is cleared first. [code]CASE_REPORT[/code]
## is set for the child and cleared before this returns.


const CaseSession = preload( "uid://blrcpfnrs606p" )
const PlayPack = preload( "uid://bmt02dy5hnmht" )

const PLAYER_SCENE: String = "res://addons/enetheru.test-runner/runner/player/player.tscn"
const SCRIPT_HOST: String = "res://addons/enetheru.test-runner/runner/script_host.gd"
const _PIPE_READ: int = 4096


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Start the host for [param id].
## [param should_stop] is checked between frames of a template or headless child.
## True ends that child.
## [code]ok[/code] is false when the binary or the pack is missing.
## [code]summary[/code] is the exit line for a process that has already finished.
## [code]output[/code] is the text that process printed.
static func start(
		id: int,
		paths: PackedStringArray,
		should_stop: Callable = Callable(),
		on_row: Callable = Callable(),
		on_text: Callable = Callable() ) -> Dictionary:
	CaseSession.clear_report()
	OS.set_environment( CaseSession.REPORT_ENV, CaseSession.report_file() )
	var outcome: Dictionary = await _start_host( id, paths, should_stop, on_row, on_text )
	OS.unset_environment( CaseSession.REPORT_ENV )
	return outcome


## Start [param scene_path] in the template binary and leave that process running.
## [code]--scene[/code] is accepted because this binary was built with path overrides.
## [code]-1[/code] when the binary is missing.
static func play_scene( debug: bool, scene_path: String ) -> int:
	var opts: TR_Opts = TR_Opts.shared() as TR_Opts
	var which: String = "template_debug" if debug else "template_release"
	var exe: String = opts.template_debug if debug else opts.template_release
	if exe == "" or not FileAccess.file_exists( exe ):
		printerr( "Set %s" % which )
		return -1

	var project: String = ProjectSettings.globalize_path( "res://" )
	var args := PackedStringArray( [ "--path", project, "--scene", scene_path ] )
	return OS.create_process( exe, args )


## Walk [param paths] one launch batch at a time.
## [param start_batch] receives the launch id and one batch, and returns whether it started.
## [param on_batch] is awaited with the id and the paths whose results are ready.
## [param should_stop] is checked between batches. True ends the walk and this returns true.
static func walk( id: int, paths: PackedStringArray, start_batch: Callable, on_batch: Callable, should_stop: Callable ) -> bool:
	var runnable: PackedStringArray = CaseSession.launch_paths( id, paths )
	var queue: Array[PackedStringArray] = CaseSession.launch_batches( runnable )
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
			missing = CaseSession.unreported( batch )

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


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

static func _start_host(
		id: int,
		paths: PackedStringArray,
		should_stop: Callable,
		on_row: Callable,
		on_text: Callable ) -> Dictionary:
	var output: Array = []
	var summary: String = ""
	var ok: bool = false
	match id:
		CaseSession.Launch.PLAY_EDITOR:
			var play_code: int = await _play( paths, output, should_stop, on_row, on_text )
			ok = play_code >= 0
			if ok:
				summary = "play editor exit %d" % play_code

		CaseSession.Launch.PLAY_DEBUG:
			var debug_code: int = await _template( paths, true, output, should_stop, on_row, on_text )
			ok = debug_code >= 0
			if ok:
				summary = "template_debug exit %d" % debug_code

		CaseSession.Launch.PLAY_RELEASE:
			var release_code: int = await _template( paths, false, output, should_stop, on_row, on_text )
			ok = release_code >= 0
			if ok:
				summary = "template_release exit %d" % release_code

		CaseSession.Launch.HEADLESS:
			var host_code: int = await _script_host( paths, output, should_stop, on_row, on_text )
			ok = host_code >= 0
			if ok:
				summary = "script host exit %d" % host_code

	return {
		"ok": ok,
		"summary": summary,
		"output": output,
	}


## Exit code of this executable running the player scene.
## [code]-1[/code] when the process does not start.
## One process. The editor Run Instances count is not used.
static func _play(
		paths: PackedStringArray,
		output: Array,
		should_stop: Callable,
		on_row: Callable,
		on_text: Callable ) -> int:
	_mark_project()
	var args: Array[String] = []
	if not CaseSession.batch_needs_window( paths ):
		args.append( "--headless" )

	args.append( "--path" )
	args.append( ProjectSettings.globalize_path( "res://" ) )
	args.append( "--scene" )
	args.append( PLAYER_SCENE )
	args.append( "--" )
	for path: String in paths:
		args.append( path )

	return await _await_process( OS.get_executable_path(), PackedStringArray( args ), output, should_stop, on_row, on_text )


## Exit code of the template. [code]-1[/code] when the binary or the pack is missing.
static func _template(
		paths: PackedStringArray,
		debug: bool,
		output: Array,
		should_stop: Callable,
		on_row: Callable,
		on_text: Callable ) -> int:
	var opts: TR_Opts = TR_Opts.shared() as TR_Opts
	var which: String = "template_debug" if debug else "template_release"
	var exe: String = opts.template_debug if debug else opts.template_release
	if exe == "" or not FileAccess.file_exists( exe ):
		printerr( "Set %s" % which )
		return -1

	# export_pack parents the editor progress dialog. process_frame resumes
	# inside SceneTree::process, and that add_child kills the editor.
	# frame_post_draw runs after the tick has returned.
	var tree: SceneTree = _editor_tree()
	if tree != null:
		await RenderingServer.frame_post_draw

	var pack: String = str( PlayPack.ensure( debug, PLAYER_SCENE ) )
	if pack == "":
		printerr( "Play pack export failed" )
		return -1

	_mark_project()
	var args: Array[String] = []
	if not CaseSession.batch_needs_window( paths ):
		args.append( "--headless" )

	args.append( "--main-pack" )
	args.append( pack )
	args.append( "--" )
	for path: String in paths:
		args.append( path )

	return await _await_process( exe, PackedStringArray( args ), output, should_stop, on_row, on_text )


## Exit code of the script host.
static func _script_host(
		paths: PackedStringArray,
		output: Array,
		should_stop: Callable,
		on_row: Callable,
		on_text: Callable ) -> int:
	_mark_project()
	var args: Array[String] = [
		"--headless",
		"--path",
		ProjectSettings.globalize_path( "res://" ),
		"-s",
		SCRIPT_HOST,
		"--",
	]
	for path: String in paths:
		args.append( path )

	return await _await_process( OS.get_executable_path(), PackedStringArray( args ), output, should_stop, on_row, on_text )


## Exit code of [param exe]. [code]-1[/code] when the process does not start.
## The editor scene tree advances once per check, so the docks keep drawing.
static func _await_process(
		exe: String,
		args: PackedStringArray,
		output: Array,
		should_stop: Callable,
		on_row: Callable,
		on_text: Callable ) -> int:
	var tree: SceneTree = _editor_tree()
	if tree == null:
		return OS.execute( exe, args, output, true )

	var launched: Dictionary = OS.execute_with_pipe( exe, args, false )
	if launched.is_empty():
		return -1

	var pid: int = launched.pid
	var stdio: FileAccess = launched.stdio
	var err_pipe: FileAccess = launched.stderr
	var text: String = ""
	var seen: int = 0
	while OS.is_process_running( pid ):
		var piece: String = _read_live( stdio )
		piece += _read_live( err_pipe )
		if piece != "" and on_text.is_valid():
			on_text.call( piece )
		text += piece
		seen = _emit_rows( seen, on_row )
		if _halted( should_stop ):
			var killed: Error = OS.kill( pid )
			if killed != OK:
				push_error( "host_launch._await_process: stop failed (%s)" % error_string( killed ) )
			break

		await tree.process_frame

	text += _read_rest( stdio )
	text += _read_rest( err_pipe )
	seen = _emit_rows( seen, on_row )
	_close_pipe( stdio )
	_close_pipe( err_pipe )
	output.append( text )
	if OS.is_process_running( pid ):
		return -1

	return OS.get_process_exit_code( pid )


static func _emit_rows( seen: int, on_row: Callable ) -> int:
	if not on_row.is_valid():
		return seen

	var rows: Array[TR_Result] = CaseSession.load_report()
	while seen < rows.size():
		on_row.call( rows[ seen ] )
		seen += 1

	return seen


static func _editor_tree() -> SceneTree:
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return null

	return base.get_tree()


static func _read_live( pipe: FileAccess ) -> String:
	if pipe == null or not pipe.is_open():
		return ""

	var available: int = pipe.get_length()
	if available <= 0:
		return ""

	var chunk: PackedByteArray = pipe.get_buffer( available )
	if chunk.is_empty():
		return ""

	return chunk.get_string_from_utf8()


static func _read_rest( pipe: FileAccess ) -> String:
	if pipe == null or not pipe.is_open():
		return ""

	var text: String = ""
	var chunk: PackedByteArray = pipe.get_buffer( _PIPE_READ )
	while not chunk.is_empty():
		text += chunk.get_string_from_utf8()
		if chunk.size() < _PIPE_READ:
			return text

		chunk = pipe.get_buffer( _PIPE_READ )

	return text


static func _close_pipe( pipe: FileAccess ) -> void:
	if pipe != null and pipe.is_open():
		pipe.close()


static func _mark_project() -> void:
	OS.set_environment( CaseSession.PROJECT_ENV, ProjectSettings.globalize_path( "res://" ) )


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
	var kept: Array[String] = []
	for path: String in paths:
		if drop.has( path ):
			continue

		kept.append( path )

	return PackedStringArray( kept )


static func _requeue( queue: Array[PackedStringArray], index: int, missing: PackedStringArray ) -> void:
	var alone: PackedStringArray = PackedStringArray( [ missing[ 0 ] ] )

	@warning_ignore( "return_value_discarded" )
	queue.insert( index, alone )
	if missing.size() < 2:
		return

	var rest: Array[String] = []
	for at: int in range( 1, missing.size() ):
		rest.append( missing[ at ] )

	var follow: Array[PackedStringArray] = CaseSession.launch_batches( PackedStringArray( rest ) )
	var place: int = index + 1
	for batch: PackedStringArray in follow:
		@warning_ignore( "return_value_discarded" )
		queue.insert( place, batch )
		place += 1
