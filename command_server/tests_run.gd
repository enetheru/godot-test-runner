@tool
extends CommandServerTool

##[codeblock lang=text]
##│ _____       _        ___
##│|_   _|__ __| |_ ___ | _ \_  _ _ _
##│  | |/ -_|_-<  _(_-< |   / || | ' \
##│  |_|\___/__/\__/__/ |_|_\\_,_|_||_|
##╰──────────────────────────────────────
##[/codeblock]Privileged: confirm dialog then the service runs the case scripts.
##
## Description.
##[br][br]
## More detail…

# Privileged: confirm dialog then the service runs the case scripts.
# Default sequential; [code]parallel[/code] matches TestRunner UI (launch all,
# no await between suites). Do NOT await here — bare RefCounted coroutines are
# unreliable. Service is a Node and completes via begin_run → on_done.

const PlayVariant = preload("uid://cyi5moua4b0el")
const CaseSession = preload("uid://blrcpfnrs606p")

const Common = preload( "uid://byjo8kv2agqny" )
const Log = preload( "uid://br7jtx5cntuan" )
const Service = preload( "../runner/service.gd" )
const _ConfirmScene = preload( "../../enetheru.command-server/ui/confirm.tscn" )
const _ConfirmScript = preload( "../../enetheru.command-server/ui/confirm.gd" )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func get_command_name() -> String:
	return "TESTS_RUN"


func get_description() -> String:
	return "Confirm-and-run tests or case scripts (all | group:Name | path | file) [level=<notice|info|debug|trace>] [parallel] [play=editor|debug|release|all]."


func get_usage() -> String:
	return "TESTS_RUN <all|group:Name|res://path.gd|file.gd> [level=<notice|info|debug|trace>] [parallel] [play=editor|debug|release|all]"


func is_privileged() -> bool:
	return true


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"target": {
				"type": "string",
				"description": "all | group:Name | res://path.gd | file.gd",
			},
			"level": {
				"type": "string",
				"description": "Inclusive log ceiling for this run: notice, info, debug, or trace.",
				"enum": ["notice", "info", "debug", "trace"],
			},
			"parallel": {
				"type": "boolean",
				"description": "Launch every suite without awaiting the previous.",
			},
			"play": {
				"type": "string",
				"description": "Play host. editor, debug, or release is one mode. all runs EditorScript, the three play hosts, and headless for each test, skipping a host the case does not allow, and stops at the first failure. Each result is a card on the Test Runner panel.",
				"enum": ["editor", "debug", "release", "all"],
			},
		},
		"required": ["target"],
		"additionalProperties": false,
	}


func arguments_from_line( line:String, _tail:String ) -> Dictionary:
	var parsed:Dictionary = Common.parse_flags( line )
	if parsed.has( &"error" ):
		return parsed
	var positional:PackedStringArray = parsed.get( &"positional", PackedStringArray() )
	if positional.is_empty():
		return { &"error": "ERROR: Usage: " + get_usage() }
	if positional.size() > 1:
		return {
			&"error": "ERROR: expected one target (all|group:…|path|file), got: %s"
					% " ".join( positional ),
		}
	var out:Dictionary = { &"target": positional[0] }
	if parsed.get( &"lvl_set", false ):
		out[&"level"] = parsed.get( &"lvl", -1 )
	if parsed.get( &"parallel_set", false ):
		out[&"parallel"] = parsed.get( &"parallel", false )
	if parsed.get( &"play_set", false ):
		out[&"play"] = parsed.get( &"play", "" )
	return out


func _execute_line( _args:String, _context:Dictionary ) -> String:
	return "ERROR: TESTS_RUN requires async begin_execute (internal)"


func begin_execute(
		arguments:Dictionary,
		context:Dictionary,
		on_done:Callable
) -> void:
	var parsed:Dictionary = arguments
	var extra:String = line_from_arguments( arguments ).strip_edges()
	if not extra.is_empty() or not (
			arguments.has( &"target" ) or arguments.has( "target" )
	):
		parsed = arguments_from_line( extra, "" )
	_begin_parsed(
			parsed,
			context,
			func( reply:String ) -> void:
				on_done.call( result_from_text( reply ) )
	)


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _begin( args:String, context:Dictionary, on_done:Callable ) -> void:
	var parsed:Dictionary = arguments_from_line( args, "" )
	if parsed.has( &"error" ):
		on_done.call( str( parsed[&"error"] ) )
		return
	_begin_parsed( parsed, context, on_done )


func _begin_parsed(
		parsed:Dictionary,
		context:Dictionary,
		on_done:Callable
) -> void:
	var parse_err:String = Common.dict_error( parsed )
	if not parse_err.is_empty():
		on_done.call( parse_err )
		return
	var svc:Service = Common.get_service()
	if svc == null:
		on_done.call( Common.SERVICE_MISSING )
		return

	var target:String = Common.string_arg( parsed, &"target", "" )
	if target.is_empty():
		on_done.call( "ERROR: Usage: " + get_usage() )
		return
	var why:String = svc.can_resolve_targets( target )
	if not why.is_empty():
		on_done.call( "ERROR: " + why )
		return
	var paths:PackedStringArray = svc.resolve_targets( target )
	if paths.is_empty():
		on_done.call( "ERROR: no tests matched '%s'" % target )
		return
	var busy:String = svc.can_begin_run()
	if not busy.is_empty():
		on_done.call( "ERROR: " + busy )
		return

	var opts:Dictionary = {}
	var has_level:bool = parsed.has( &"level" ) or parsed.has( "level" )
	if has_level:
		var raw:Variant = parsed[&"level"] if parsed.has( &"level" ) \
				else parsed["level"]
		var level:int = Log.parse_level( raw )
		if level < 0:
			on_done.call(
					"ERROR: bad level '%s' (notice|info|debug|trace)" % str( raw )
			)
			return
		opts["lvl"] = level
	if parsed.has( &"parallel" ) or parsed.has( "parallel" ):
		opts["parallel"] = Common.bool_arg( parsed, &"parallel", false )
	var play:String = ""
	if parsed.has( &"play" ) or parsed.has( "play" ):
		play = Common.string_arg( parsed, &"play", "" )
	if not play.is_empty() and opts.get( "parallel", false ):
		on_done.call( "ERROR: play runs one case at a time" )
		return
	if not play.is_empty():
		opts["play"] = play

	var use_lvl:int = svc.lvl
	var got_lvl:Variant = opts.get( "lvl", use_lvl )
	if got_lvl is int:
		use_lvl = got_lvl
	var use_p:bool = opts.get( "parallel", false )

	var plugin:EditorPlugin = null
	var server_v:Variant = context.get( &"server" )
	if server_v is EditorPlugin:
		plugin = server_v

	var label:String = "%s (%d test(s), level=%s parallel=%s)" % [
			target,
			paths.size(),
			Log.level_name( use_lvl ),
			str( use_p ),
	]
	if not play.is_empty():
		label += " play=%s" % play
	_toast( "Command Server: TESTS_RUN awaiting approval", label )
	_show_confirm_dialog( plugin, svc, paths, opts, label, on_done )


func _show_confirm_dialog(
			plugin:EditorPlugin,
			svc:Service,
			paths:PackedStringArray,
			opts:Dictionary,
			label:String,
			on_done:Callable ) -> void:
	var host:Control = EditorInterface.get_base_control()
	if host == null:
		on_done.call( "ERROR: no editor base control" )
		return

	var made:Node = _ConfirmScene.instantiate()
	if not made is _ConfirmScript:
		on_done.call( "ERROR: Failed to instantiate confirm dialog" )
		return

	var dlg:_ConfirmScript = made

	var preview:Array = []
	var max_show:int = mini( 12, paths.size() )
	for i:int in max_show:
		preview.append( "  • " + paths[i] )
	if paths.size() > max_show:
		preview.append( "  … +%d more" % ( paths.size() - max_show ) )
	var mode_line:String = (
			"Runs in parallel on the editor main thread. Each case is a card on the Test Runner panel."
			if opts.get( "parallel", false )
			else "Runs sequentially on the editor main thread. Each case is a card on the Test Runner panel."
	)
	var play_mode:String = str( opts.get( "play", "" ) )
	if not play_mode.is_empty():
		mode_line = (
				"Play mode %s. One host at a time. Cases that can share a process stay together. "
				+ "Stops at the first failure. Each result is a card on the Test Runner panel."
		) % play_mode
	var message:String = (
			"A remote client requested TESTS_RUN.\n"
			+ "%s\n\n"
			+ "Scripts:\n%s\n\n"
			+ "%s May crash the editor."
	) % [label, "\n".join( preview ), mode_line]

	dlg.configure(
			"Command Server: Run tests?",
			message,
			"Run tests",
			"",
			Vector2i( 520, 320 ) )

	var _c:int = dlg.connect(
			&"finished",
			func( approved:bool, response:String = "" ) -> void:
				if not approved:
					on_done.call( _ConfirmScript.with_response(
							"ERROR: User cancelled TESTS_RUN",
							response ) )
					return
				if not is_instance_valid( svc ):
					on_done.call( _ConfirmScript.with_response(
							"ERROR: TestRunner service gone",
							response ) )
					return
				var busy:String = svc.can_begin_run()
				if not busy.is_empty():
					on_done.call( _ConfirmScript.with_response(
							"ERROR: " + busy,
							response ) )
					return
				if not play_mode.is_empty():
					_begin_play( svc, paths, play_mode, response, on_done )
					return
				# Snapshot the existing session_logger ring. Do NOT OS.add_logger —
				# a second Logger around @tool TR_Base batches deadlocked / crashed.
				var bus:RefCounted = _event_bus( plugin )
				var since_seq:int = _bus_seq( bus )
				svc.begin_run(
						paths,
						opts,
						func( results:Dictionary ) -> void:
							# Off the TR_Base / Logger stack. Reading the bus (or
							# stringifying) here deadlocks session_logger.emit vs since.
							_complete_run.call_deferred(
									svc,
									bus,
									since_seq,
									results,
									response,
									on_done )
				)
	)
	dlg.open( plugin, host )


# One host for every case, then the next host. The panel paints each card.
# Cases that can share a process stay in one launch.
# all is the current editor rows, then each added play row.
# A host the case does not allow is skipped.
func _begin_play(
		svc:Service,
		paths:PackedStringArray,
		play_mode:String,
		response:String,
		on_done:Callable
) -> void:
	var runner:Object = Common.find_test_runner_plugin()
	if runner == null:
		on_done.call( _ConfirmScript.with_response(
				"ERROR: Test Runner plugin is not loaded",
				response ) )
		return
	var panel:Node = runner.get( &"main_panel_instance" )
	var tree:Node = null
	if panel != null:
		tree = panel.get_node_or_null( "TestOutput/TreePanel" )
	if tree == null or not tree.has_method( &"run_play_set" ):
		on_done.call( _ConfirmScript.with_response(
				"ERROR: Test Runner panel cannot run play",
				response ) )
		return

	var kinds:Array[int] = []
	if play_mode == "all":
		for launch_id:int in CaseSession.launch_order():
			kinds.append( launch_id )
	else:
		var variant:PlayVariant = _variant_for_play_mode( play_mode )
		if variant == null:
			on_done.call( _ConfirmScript.with_response(
					"ERROR: bad play '%s'" % play_mode,
					response ) )
			return
		kinds.append( variant.launch_id )

	svc.is_running = true
	# The panel owns the await. A bare call from this callback would stop at the first wait.
	tree.call_deferred(
			&"run_play_set",
			paths,
			kinds,
			func( text:String ) -> void:
				if is_instance_valid( svc ):
					svc.is_running = false
				on_done.call( _ConfirmScript.with_response( text, response ) )
	)


# editor is the current editor's play row. debug and release are the first row of that build.
func _variant_for_play_mode( play_mode:String ) -> PlayVariant:
	if play_mode == "editor":
		return CaseSession.variant_for_host( PlayVariant.HostMode.PLAY )

	var wanted:PlayVariant.Build = PlayVariant.Build.DEBUG
	if play_mode == "release":
		wanted = PlayVariant.Build.RELEASE
	elif play_mode != "debug":
		return CaseSession.variant_by_token( play_mode )

	var opts:TR_Opts = TR_Opts.shared()
	if opts == null:
		return null
	opts.ensure_play_variants()
	for variant:PlayVariant in opts.play_variants:
		if variant != null and not variant.read_only and variant.build == wanted:
			return variant
	return null


func _event_bus( plugin:EditorPlugin ) -> RefCounted:
	if plugin == null or not is_instance_valid( plugin ):
		return null
	var bus_v:Variant = plugin.get( "event_bus" )
	if bus_v is RefCounted:
		return bus_v
	return null


func _bus_seq( bus:RefCounted ) -> int:
	if bus == null or not bus.has_method( &"get_seq" ):
		return 0
	var seq_v:Variant = bus.call( &"get_seq" )
	if seq_v is int:
		var n:int = seq_v
		return n
	return 0


func _complete_run(
		svc:Service,
		bus:RefCounted,
		since_seq:int,
		results:Dictionary,
		response:String,
		on_done:Callable
) -> void:
	var lines:Array[String] = _bus_log_lines( bus, since_seq )
	var reply:String = "ERROR: service lost after run"
	if is_instance_valid( svc ):
		reply = svc.format_results_reply( results, "TESTS_RUN complete" )
	reply = _reply_with_log( reply, lines )
	reply = _ConfirmScript.with_response( reply, response )
	if on_done.is_valid():
		on_done.call( reply )


func _bus_log_lines( bus:RefCounted, since_seq:int ) -> Array[String]:
	var out:Array[String] = []
	if bus == null or not bus.has_method( &"since" ):
		return out
	const SCAN:int = 200
	const KEEP:int = 50
	var rows_v:Variant = bus.call( &"since", since_seq, SCAN )
	if not ( rows_v is Array ):
		return out
	for row_v:Variant in rows_v:
		if not ( row_v is Dictionary ):
			continue
		var row:Dictionary = row_v
		if str( row.get( &"type", "" ) ) != "log":
			continue
		var data_v:Variant = row.get( &"data", {} )
		if not ( data_v is Dictionary ):
			continue
		var data:Dictionary = data_v
		var lvl:String = str( data.get( "lvl", "print" ) )
		# Skip PRINT flood from ConsoleReporter. Keep engine failures.
		if lvl != "error" and lvl != "script" and lvl != "warning" \
				and lvl != "stderr":
			continue
		var msg:String = str( data.get( "msg", "" ) )
		var loc:String = str( data.get( "loc", "" ) )
		var line:String = "%s: %s" % [lvl.to_upper(), msg] if loc.is_empty() \
				else "%s: %s — %s" % [lvl.to_upper(), loc, msg]
		out.append( line )
		if out.size() >= KEEP:
			break
	return out


func _reply_with_log( reply:String, lines:Array[String] ) -> String:
	if lines.is_empty():
		return reply
	var log_block:String = "--- log ---\n" + "\n".join( PackedStringArray( lines ) )
	var nl:int = reply.find( "\n" )
	if nl < 0:
		return reply + "\n" + log_block
	return reply.substr( 0, nl ) + "\n" + log_block + reply.substr( nl )


func _toast( title:String, body:String ) -> void:
	if EditorInterface.has_method( &"get_editor_toaster" ):
		var toaster_v:Variant = EditorInterface.call( &"get_editor_toaster" )
		if toaster_v is Object:
			var t:Object = toaster_v
			if t.has_method( &"push_toast" ):
				t.call( &"push_toast", title + " — " + body, 0, body )
				return
	print( "Command Server: ", title, " — ", body )
