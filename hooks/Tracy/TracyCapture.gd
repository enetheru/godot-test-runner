@tool
extends TR_Hook

##[codeblock lang=text]
##│ _____                    ___           _
##│|_   _| _ __ _ __ _  _   / __|__ _ _ __| |_ _  _ _ _ ___
##│  | || '_/ _` / _| || | | (__/ _` | '_ \  _| || | '_/ -_)
##│  |_||_| \__,_\__|\_, |  \___\__,_| .__/\__|\_,_|_| \___|
##╰──────────────────|__/────────────|_|──────────────────────
##[/codeblock]Capture hook. The runner loads this script, calls [method pre] and [method post], and reads [member retcode].
##
## [method _pre] runs before setup. [method _post] runs after the procedure,
## including a timeout. Paths, the budget, and the phase times come from
## [member session]. The executable, Python, and pad come from this hook's
## options. The trace is written beside that run's result. The file name
## is the result's, plus the child name when this run is a strategy child,
## and [code].tracy[/code].
## The crop is [code]trim_tracy_tail.py[/code] then [code]shift_tracy_start.py[/code]
## [code]--trim-init[/code]. Another Tracy server already attached refuses
## the connection. [signal Profiler.server_disconnected] is watched until the
## capture process exits. A disconnect during the procedure warns and names a
## higher budget. One second open after the procedure is allowed. Past that,
## a lower budget is named when the window would shrink and still leave that second.

const Log = preload( "uid://br7jtx5cntuan" )
const TracyOpts = preload( "tracy_opts.gd" )

# After silence, before the socket drops. Five of the client's 10 ms idle polls.
const _NAME_IDLE_MSEC:int = 50

# One Python process on the main thread. Post runs the stop signal, then each crop script.
const _PYTHON_STEP_S:float = 2.0

# Ctrl+C on the capture's own console. Same stop as -s: the process writes the file.
# Exit 4 means the console is shared, so the signal is not sent.
const _SIGINT_CODE:String = "import ctypes,time;k=ctypes.windll.kernel32;u=ctypes.c_uint32;k.AttachConsole.argtypes=[u];k.GenerateConsoleCtrlEvent.argtypes=[u,u];k.SetConsoleCtrlHandler.argtypes=[ctypes.c_void_p,ctypes.c_bool];k.GetConsoleProcessList.argtypes=[ctypes.POINTER(u),u];k.GetConsoleProcessList.restype=u;pid=%d;k.FreeConsole();ok=k.AttachConsole(pid);buf=(u*32)();n=k.GetConsoleProcessList(buf,32) if ok else 0;me=k.GetCurrentProcessId();shared=any(buf[i] not in (me,pid) for i in range(n));k.SetConsoleCtrlHandler(None,True);sent=k.GenerateConsoleCtrlEvent(0,0) if ok and not shared else 0;time.sleep(0.2);k.FreeConsole();raise SystemExit(2 if not ok else 4 if shared else 0 if sent else 3)"

# One read from a capture pipe whose write end has already closed.
const _PIPE_READ:int = 65536

# How often post looks at the capture process. The tool sleeps this long between its own checks.
const _REAP_SLICE_S:float = 0.1

# The tool polls for its first packet on that same interval, and only then installs the handler that writes the file.
const _TOOL_READY_MSEC:int = 300


# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

static var _local_opts:TracyOpts

## Saved options for this capture. Filled when the session owner is bound.
var opts:TracyOpts

## True when [member opts] is the empty stand-in, not the saved resource.
var _opts_fallback:bool = false

# tracy-capture process id. -1 until launch.
var _capture_pid:int = -1

# Ctrl+C helper exit code. -1 when post did not send the signal.
var _stop_code:int = -1

# Exit code from the latest Ctrl+C helper, including a stop of the previous pid.
var _stop_exit:int = -1

# stdout and stderr from that process, plus text read so far.
var _capture_out:FileAccess
var _capture_err:FileAccess
var _capture_log:String = ""

# Plain capture output for the info card.
var _capture_output:String = ""

# Trace file this capture writes.
var _trace_path:String = ""

# Profiler singleton, and whether it was already enabled.
var _profiler:Object
var _profiler_was_enabled:bool = false

# True when this capture turned the profiler on and must restore it.
var _arm_profiler:bool = false

# Category bits from before this capture. Meaningful while _masks_saved is true.
var _saved_category_mask:int = 0

# Feature bits from before this capture. Meaningful while _masks_saved is true.
var _saved_feature_mask:int = 0

# True once this capture has snapshotted the profiler mask.
var _masks_saved:bool = false

# Whole seconds passed to -s. Zero when this capture did not launch one.
var _window_sec:int = 0

# Clock stamps. Launch, the first connected frame, and exit.
var _capture_launched_msec:int = 0
var _capture_started_msec:int
var _capture_ended_msec:int = 0

# True while _pre is waiting for this capture's server.
var _handshake_open:bool = false

# True while _pre or _post is waiting for the current server to leave.
var _quiet_open:bool = false

# Failure clock for the connect and quiet waits. A connect or a disconnect disarms it.
# The node stays for the next case. Nothing frees it while a server is connected.
var _deadline_timer:Timer
var _deadline_msec:float = 0
var _deadline_fire:Callable

# Host loop, read once before the first arm. The same for every case in the process.
static var _host_loop:MainLoop
static var _use_iterated:bool = false
static var _host_ready:bool = false

# Last capture this process launched. Post may never run, so the next case can still see the pid.
static var _prev_pid:int = -1
static var _prev_stop:int = -1
static var _prev_left_alive:bool = false
static var _prev_launched_msec:int = 0
static var _prev_window_sec:int = 0
static var _prev_disconnected:bool = false

# Wait the open hook is inside. The phase clock reads it after that await is cancelled.
static var _open_wait:String = ""
static var _open_pid:int = -1

# True after server_disconnected has restored the profiler.
var _recording_closed:bool = false

# Name-idle timer was started and paused before recording. Post only unpauses it.
var _idle_ready:bool = false

# Milliseconds when the Tracy server left. Zero until that is known.
var _disconnect_msec:int = 0

# Milliseconds when the procedure returned and post began.
var _procedure_end_msec:int = 0

# True after the budget gap has been reported for this capture.
var _gap_reported:bool = false

#            ███████ ██  ██████  ███    ██  █████  ██      ███████             #
#            ██      ██ ██       ████   ██ ██   ██ ██      ██                  #
#            ███████ ██ ██   ███ ██ ██  ██ ███████ ██      ███████             #
#                 ██ ██ ██    ██ ██  ██ ██ ██   ██ ██           ██             #
#            ███████ ██  ██████  ██   ████ ██   ██ ███████ ███████             #
func                        _________SIGNALS_________              ()->void:pass

# Fired from the connect signal, or from the deadline when that signal does not come.
signal _handshake_settled( ok:bool )

# Fired when the server leaves, or from the deadline when it stays.
signal _quiet_settled( dropped:bool )

# Name-idle wait. One wake of the deadline, before the stop signal.
signal _idle_settled

# One slice of the reap wait. The process exiting ends the loop, not this signal.
signal _reap_settled

#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

## [signal Profiler.server_connected]. The capture process is that server.
## The enable is queued and returns. The frame flush
## applies that queue, then the deferred signal resumes [method _pre].
func _on_server_connected() -> void:
	if not _handshake_open:
		return

	_handshake_open = false
	_disarm_deadline()
	# The name-idle timer starts paused, before recording. Post only unpauses it.
	if _deadline_timer != null \
	and _NAME_IDLE_MSEC > 0:
		_deadline_timer.paused = true
		_deadline_timer.wait_time = maxf( float( _NAME_IDLE_MSEC ) / 1000.0, 0.001 )
		_deadline_timer.start()
		_idle_ready = true
	_capture_started_msec = Time.get_ticks_msec()
	# The tool flushes only the "Connecting..." line before it saves. Read that now,
	# and record our own connect so a later kill is not the only line in the log.
	_hold_capture_text()
	if session != null:
		session._note( "capture connected port=%d pid=%d" % [ Profiler.get_port(), _capture_pid ] )
	# Queue the profiler enable. Masks are already written. The frame flush applies it.
	if _arm_profiler \
	and _profiler != null \
	and not _opts_fallback:
		_profiler.call( &'set_enabled', true )
	_handshake_settled.emit.call_deferred( true )


## [signal Profiler.server_disconnected]. The server is gone, so the file receives nothing further.
## A quiet wait resumes from here. Otherwise the profiler is restored, and [method _post] reports the gap.
func _on_server_disconnected() -> void:
	if _quiet_open:
		_resolve_quiet.call_deferred( true )
		return

	if _disconnect_msec <= 0:
		_disconnect_msec = Time.get_ticks_msec()
	_close_recording()


func _on_deadline_tick() -> void:
	if not _deadline_fire.is_valid() \
	or Time.get_ticks_msec() < _deadline_msec:
		return

	_fire_deadline()


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

static func _hook_opts() -> GDScript:
	return TracyOpts


## Pre covers this capture connecting. Post covers the name idle, the stop,
## the file closing, and the crop. Both add that wait onto the seconds the case already stored.
func _bind_host( owner:Object ) -> void:
	super._bind_host( owner )
	_bind_opts()
	if session == null:
		return

	var connect_s:float = opts.connect_wait_s
	var pre_s:float = connect_s
	var tools:int = 1
	if opts.capture_crop:
		tools += 2

	var post_s:float = float( _NAME_IDLE_MSEC ) / 1000.0 \
		+ opts.capture_timeout_s \
		+ _PYTHON_STEP_S * float( tools )
	session.extend_phase( Phase.PRE, pre_s )
	session.extend_phase( Phase.POST, post_s )


## Options-list gate. [member CaseSession.hook_paths] still runs this script. A case may also append an instance in [method TR_Case._configure].
func _accept() -> bool:
	_bind_opts()
	return opts.enabled and is_configured( opts ) and Engine.has_singleton( &"Profiler" )


## Launch the capture and wait until this process accepts it.
func _pre() -> Error:
	if session == null:
		Log.err( "no owner" )
		return ERR_UNCONFIGURED

	_profiler = Engine.get_singleton(&'Profiler')
	if _profiler == null:
		session._lvl = Log.Level.ERROR
		if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
			session.rec( "Profiler singleton is missing. This binary has no Tracy client." )
		return ERR_UNAVAILABLE

	_profiler_was_enabled = _profiler.call(&'is_enabled')
	# Read the host loop once. A script host has [signal iterated]. An editor tree does not.
	if not _host_ready:
		_host_ready = true
		_host_loop = Engine.get_main_loop()
		_use_iterated = _host_loop != null and _host_loop.has_signal( &'iterated' )

	# A fresh process is already silent. A queued silence lands on the next
	# frame mark, before a later connect signal arms this capture.
	_arm_profiler = true
	if _profiler_was_enabled:
		_profiler.call( &'set_enabled', false )

	# Listen for [signal Profiler.server_connected] for this capture's handshake.
	var connected_sig:Signal = Signal( _profiler, &'server_connected' )
	if not connected_sig.is_connected( _on_server_connected ):
		var connect_err:int = connected_sig.connect( _on_server_connected )
		if connect_err != OK:
			push_error( "TracyCapture connect listen failed (%s)" % error_string( connect_err ) )

	# Listen for [signal Profiler.server_disconnected] until the capture wait ends.
	var disconnected_sig:Signal = Signal( _profiler, &'server_disconnected' )
	if not disconnected_sig.is_connected( _on_server_disconnected ):
		@warning_ignore("return_value_discarded")
		disconnected_sig.connect( _on_server_disconnected )

	# Masks land before the arm, so the connect flush only queues the enable.
	# Snapshot the live mask, then write the selected categories and features.
	# A second call keeps the first snapshot.
	if not _opts_fallback and not _masks_saved:
		_saved_category_mask = _read_mask( TracyOpts.CATEGORY_BITS )
		_saved_feature_mask = _read_mask( TracyOpts.FEATURE_BITS )
		_masks_saved = true
		_write_mask( TracyOpts.CATEGORY_BITS, _flags_to_mask( opts.categories, TracyOpts.CATEGORY_BITS ) )
		_write_mask( TracyOpts.FEATURE_BITS, _flags_to_mask( opts.features, TracyOpts.FEATURE_BITS ) )

	# The previous case must have closed its capture. A server or a live pid here is that capture.
	if Profiler.is_server_connected() \
	or ( _prev_pid >= 0 and OS.is_process_running( _prev_pid ) ):
		var server_up:bool = Profiler.is_server_connected()
		session._note( "capture already running pid=%d server=%s" % [
			_prev_pid, "yes" if server_up else "no",
		] )
		return ERR_ALREADY_IN_USE

	var exe:String = _saved_or_env( opts.capture_exe, "TRACY_CAPTURE", false )
	if exe.is_empty():
		session._lvl = Log.Level.ERROR
		if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
			session.rec( "tracy-capture was not found" )
		_restore_profiler()
		return ERR_FILE_NOT_FOUND

	var script_path:String = _script_path()
	# Beside this run's result. A strategy child already carries the walk's path.
	var beside:String = ""
	var child:String = ""
	if session != null:
		beside = session.result_path
		child = session.child_name.replace( "/", "_" ).replace( "\\", "_" )
	if beside.begins_with( "user://" ) or beside.begins_with( "res://" ):
		beside = ProjectSettings.globalize_path( beside )
	var folder:String = TR_Opts.output_folder()
	var capture_file:String = "trace.tracy"
	if not beside.is_empty():
		var stem:String = beside.get_file()
		if stem.is_empty():
			stem = "trace"
		if child.is_empty():
			capture_file = "%s.tracy" % stem
		else:
			capture_file = "%s.%s.tracy" % [ stem, child ]
		var rel_dir:String = beside.get_base_dir()
		if not rel_dir.is_empty():
			folder = rel_dir
	_trace_path = folder.path_join( capture_file )
	if _trace_path.begins_with( "user://" ) or _trace_path.begins_with( "res://" ):
		_trace_path = ProjectSettings.globalize_path( _trace_path )
	var trace_dir:String = _trace_path.get_base_dir()
	var mk:Error = DirAccess.make_dir_recursive_absolute( trace_dir )
	if mk != OK and not DirAccess.dir_exists_absolute( trace_dir ):
		session._lvl = Log.Level.ERROR
		if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
			session.rec( "could not create the results folder" )
		_restore_profiler()
		return ERR_CANT_CREATE
	session._lvl = Log.Level.NOTICE
	if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
		session.rec( "script %s" % script_path )

	# Setup, run, and cleanup, plus the pad, so the file outlasts those three clocks.
	var procedure_s:float = session.phase_budget[ Phase.SETUP ] \
		+ session.phase_budget[ Phase.RUN ] \
		+ session.phase_budget[ Phase.CLEANUP ] \
		+ opts.pad_s
	var window_sec:int = maxi( 1, ceili( procedure_s ) )
	_window_sec = window_sec
	var _capture_cmd := PackedStringArray([
		"-o", _trace_path,
		"-a", "127.0.0.1",
		"-p", str(Profiler.get_port()),
		"-f",
		"-s", str(window_sec),
	])
	session._lvl = Log.Level.DEBUG
	if (session._log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0:
		session.rec( "tracy-capture " + " ".join( _capture_cmd ) )
	_capture_launched_msec = Time.get_ticks_msec()
	_open_wait = "launch"
	var launched:Dictionary = OS.execute_with_pipe( exe, _capture_cmd, false )
	_open_wait = ""
	if not launched.is_empty():
		_capture_pid = launched.pid
		_capture_out = launched.stdio
		_capture_err = launched.stderr
		# The next case can still see this pid when post never runs.
		_open_pid = _capture_pid
		_prev_pid = _capture_pid
		_prev_stop = -1
		_stop_code = -1
		_prev_left_alive = true
		_prev_launched_msec = _capture_launched_msec
		_prev_window_sec = _window_sec
		_prev_disconnected = false

	if _capture_pid < 0:
		_restore_profiler()
		session._lvl = Log.Level.ERROR
		if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
			session.rec( "tracy-capture failed to start" )
		return ERR_CANT_CREATE

	session._lvl = Log.Level.NOTICE
	if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
		session.rec( "capture %s pid=%d port=%d window=%ds" % [
			capture_file, _capture_pid, Profiler.get_port(), window_sec,
		] )

	# The connect signal queues the enable. The resolve runs after that flush
	# applies it. The deadline is only the path where the signal does not come.
	# True when [signal Profiler.server_connected] arrives before [member TracyOpts.connect_wait_s] elapses.
	# The resume is deferred until the frame flush has applied the queued enable.
	var connected:bool = false
	var wait_s:float = opts.connect_wait_s
	if wait_s > 0.0:
		_handshake_open = true
		_open_wait = "handshake"
		# A scene tree waits on [method SceneTree.create_timer]. The node timer does not tick
		# while an editor script is running. The script host waits on [signal iterated].
		if _capture_server_up():
			_on_server_connected()
		if _handshake_open:
			var handshake_deadline:float = Time.get_ticks_msec() + wait_s * 1000.0
			if session != null and session.scene_tree != null:
				# Wake on the connect signal. A 100 ms slice keeps recording
				# frames after the tool has already connected.
				var woke:SceneTreeTimer = session.scene_tree.create_timer( wait_s, true )
				var timeout_err:int = woke.timeout.connect( _resolve_handshake.bind( false ), CONNECT_ONE_SHOT )
				if timeout_err != OK:
					push_error( "TracyCapture handshake timer failed (%s)" % error_string( timeout_err ) )
				connected = await _handshake_settled
			elif _use_iterated and _host_loop != null:
				var handshake_sig:Signal = Signal( _host_loop, &'iterated' )
				while _handshake_open and Time.get_ticks_msec() < handshake_deadline:
					await handshake_sig
				connected = not _handshake_open
				if _handshake_open:
					_handshake_open = false
					connected = false
			else:
				_arm_deadline( wait_s, _resolve_handshake.bind( false ) )
				connected = await _handshake_settled
		else:
			# The server was already up, so this call queued the enable and
			# returned. The frame mark has not applied it yet. The deferred
			# settle runs on the next turn, after that mark.
			connected = await _handshake_settled
		_open_wait = ""
	# The deferred settle can resume before the frame mark applies the enable.
	# One host turn crosses that mark. A 100 ms slice records idle frames first.
	if connected \
	and _arm_profiler \
	and not _opts_fallback \
	and _profiler != null:
		var enable_deadline:float = Time.get_ticks_msec() + wait_s * 1000.0
		var enabled:Variant = _profiler.call( &'is_enabled' )
		while not (enabled is bool and enabled) \
		and Time.get_ticks_msec() < enable_deadline:
			if session != null and session.scene_tree != null:
				await session.scene_tree.process_frame
			elif _use_iterated and _host_loop != null:
				await Signal( _host_loop, &'iterated' )
			else:
				break
			enabled = _profiler.call( &'is_enabled' )
		connected = enabled is bool and enabled
	if not connected:
		# Post already owns the process.
		if _post_started:
			return ERR_CANT_CONNECT
		# End a capture that will not save. Returns once that server is gone.
		# [method OS.kill] does not flush the trace. Use it only when the process failed to connect.
		_pull_capture_output()
		var pid:int = _capture_pid
		if pid >= 0 \
		and OS.is_process_running( pid ):
			var killed:Error = OS.kill( pid )
			if killed != OK:
				session._lvl = Log.Level.ERROR
				if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
					session.rec( "tracy-capture did not die" )

		# Block until the server leaves, or until the capture timeout elapses.
		# A server that stays does not hold the case. Recording still closes.
		_open_wait = "server-left"
		if _profiler == null \
		or not _profiler.call( &'is_server_connected' ):
			_open_wait = ""
			_close_recording()
		else:
			# True when the server leaves before the wait elapses.
			var left:bool = true
			if Profiler.is_server_connected() and opts.capture_timeout_s > 0.0:
				_quiet_open = true
				_arm_deadline( opts.capture_timeout_s, _resolve_quiet.bind( false ) )
				left = await _quiet_settled
			elif Profiler.is_server_connected():
				left = false
			_open_wait = ""
			session._lvl = Log.Level.WARNING
			if not left and (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "Tracy server stayed connected" )
			_close_recording()
		_report_capture_output()
		_seal_handoff()
		_capture_pid = -1
		_restore_profiler()
		_keep_capture( "timed out waiting for tracy-capture to connect on port %d" % Profiler.get_port() )
		return ERR_CANT_CONNECT

	return OK


## Wait until tracy-capture has written the file and exited, then crop it.
func _post() -> Error:
	# Pre may still be in its handshake. This phase owns the shutdown.
	_handshake_open = false
	# The procedure has returned. Silence, let the client commit names, then stop.
	# The file is done when tracy-capture has exited. The profiler is restored after that.
	# Record the procedure end. A server that has already left is stamped from the handshake.
	_procedure_end_msec = Time.get_ticks_msec()
	if _disconnect_msec <= 0 \
	and _profiler != null \
	and not _profiler.call( &'is_server_connected' ):
		# [code]-s[/code] deadline when the frame mark has not emitted the signal yet.
		var now:int = Time.get_ticks_msec()
		if _capture_started_msec <= 0 or _window_sec <= 0:
			_disconnect_msec = now
		else:
			var deadline:int = _capture_started_msec + _window_sec * 1000
			if deadline > 0 and deadline < now:
				_disconnect_msec = deadline
			else:
				_disconnect_msec = now

	# Stay enabled for a fixed interval from now. A short case can pass the launch
	# stamp without ever sending the welcome packet, and [code]SIGINT[/code] then
	# kills the tool before it installs the handler that writes the file.
	_disarm_deadline()
	_open_wait = "idle"
	var ready_at:int = Time.get_ticks_msec() + _TOOL_READY_MSEC
	var still_starting:Callable = func() -> bool:
		if Time.get_ticks_msec() >= ready_at:
			return false
		if _capture_pid >= 0 and not OS.is_process_running( _capture_pid ):
			return false
		return true
	await _sleep_slice( _REAP_SLICE_S, still_starting )
	_open_wait = ""
	_arm_profiler = false
	if _profiler != null:
		_profiler.call( &'set_enabled', false )

	# Stay until tracy-capture has left. Drain its output each look so a full pipe cannot hold it open.
	# A connected server is asked to disconnect first, so it writes the file.
	# [method OS.kill] skips the write.
	if _capture_pid < 0:
		_close_recording()
	else:
		_open_wait = "reap"
		var reap:Dictionary = {
			&"stop_sent": false,
			&"passes": 0,
			&"sleep_noted": false,
		}
		# The write handler is installed only after WaitForConnection returns.
		# A signal before that kills the process and skips the file. Let the
		# client disconnect end the loop first.
		var signal_at:int = Time.get_ticks_msec() + _TOOL_READY_MSEC
		await _sleep_slice( _REAP_SLICE_S, func() -> bool:
			if not OS.is_process_running( _capture_pid ):
				return false

			_hold_capture_text()
			if not reap.stop_sent and _capture_server_up() and Time.get_ticks_msec() >= signal_at:
				reap.stop_sent = true
				# Ctrl+C sets the capture tool's disconnect flag. The tool writes the file after that, then exits.
				_stop_exit = -1
				var configured:String = opts.python_exe
				var from_env:String = OS.get_environment( "TRACY_PYTHON" )
				var stop_python:String = _saved_or_env( configured, "TRACY_PYTHON", false )
				if stop_python.is_empty():
					session._note( "stop skipped. python_exe=\"%s\" TRACY_PYTHON=\"%s\"" % [ configured, from_env ] )
				else:
					# The helper attaches to that process's console and sends Ctrl+C.
					# A shared console is refused: the signal would hit every process on it.
					var captured:Array = []
					var exit_code:int = OS.execute(
							stop_python,
							PackedStringArray([ "-c", _SIGINT_CODE % _capture_pid ]),
							captured, true )
					_stop_exit = exit_code
					_stop_code = _stop_exit
					var detail:String = ""
					for chunk:Variant in captured:
						detail += str( chunk )
					detail = detail.strip_edges()
					if detail.is_empty():
						session._note( "stop exit=%d pid=%d python=\"%s\"" % [ exit_code, _capture_pid, stop_python ] )
					else:
						session._note( "stop exit=%d pid=%d python=\"%s\" %s" % [ exit_code, _capture_pid, stop_python, detail ] )
			_note_reap()
			if not OS.is_process_running( _capture_pid ):
				return false

			if not reap.sleep_noted:
				reap.sleep_noted = true
				# Which clock this sleep is waiting on.
				var reap_clock:String = "immediate"
				if session != null and session.scene_tree != null:
					reap_clock = "frame"
				elif _use_iterated:
					reap_clock = "iterated"
				session._note( "reap sleep %s" % reap_clock )
			reap.passes = reap.passes + 1
			return true
		)
		_note_reap()
		_hold_capture_text()
		if session != null:
			var passes:int = reap.passes
			session._note( "reap woke passes=%d" % passes )
			if not reap.stop_sent:
				var server_up:bool = _capture_server_up()
				session._note( "reap ended without stop server=%s" % [ "yes" if server_up else "no" ] )
		_open_wait = ""
		_close_recording()
	_capture_ended_msec = Time.get_ticks_msec()
	if _disconnect_msec <= 0:
		_disconnect_msec = _capture_ended_msec
	_pull_capture_output()
	_report_capture_output()
	_report_gap()
	# The pad is the launch-to-setup gap. Incomplete phases stay out of that sample.
	if session != null \
	and _capture_launched_msec > 0 \
	and _capture_ended_msec > 0:
		var setup_s:float = session.phase_took( Phase.SETUP )
		var run_s:float = session.phase_took( Phase.RUN )
		var cleanup_s:float = session.phase_took( Phase.CLEANUP )
		if setup_s < 0.0 \
		or run_s < 0.0 \
		or cleanup_s < 0.0:
			session._lvl = Log.Level.NOTICE
			if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
				session.rec( "capture ended with phases incomplete" )
			session._lvl = Log.Level.DEBUG
			if (session._log_mask & Log.Level.EXCLUSIVE_DEBUG) != 0:
				session.rec( "capture start=%d end=%d" % [
					_capture_launched_msec, _capture_ended_msec,
				] )

		var wall:float = ( _capture_ended_msec - _capture_launched_msec ) / 1000.0
		var harness:float = setup_s + run_s + cleanup_s
		# Time from launch until setup. Folding wall-minus-harness would grow every run,
		# because [code]-s[/code] holds the process open for the whole window.
		var sample:float = 0.0
		var mark:int = session.harness_mark_msec
		if mark > _capture_launched_msec:
			sample = ( mark - _capture_launched_msec ) / 1000.0
		session._lvl = Log.Level.NOTICE
		if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
			session.rec( "capture wall=%.3f harness=%.3f pad=%.3f start=%d end=%d" % [
				wall, harness, sample, _capture_launched_msec, _capture_ended_msec,
			] )
		# Fold one measured pad into the setting. The mean keeps the last 32 samples.
		var n:int = opts.pad_samples
		var avg:float = opts.pad_s
		var next:float = maxf( sample, 0.0 )
		var next_n:int = 1
		if n > 0:
			var weight:int = mini( n, 31 )
			next = ( avg * float( weight ) + sample ) / float( weight + 1 )
			next_n = mini( n + 1, 32 )
		opts.pad_s = next
		opts.pad_samples = next_n

	_seal_handoff()
	_capture_pid = -1
	_drop_server_disconnected()
	# Trim the saved tail, then drop the startup frames. The file at [member _trace_path] is the result.
	# Both scripts refuse an output path equal to the input, so the crop lands in temps first.
	if _trace_path.is_empty() or not FileAccess.file_exists( _trace_path ):
		_keep_capture( "tracy capture was not saved" )
		return ERR_FILE_NOT_FOUND

	if not opts.capture_crop:
		session._lvl = Log.Level.NOTICE
		if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
			session.rec( "crop off. raw capture left at " + _trace_path )
		return OK

	var python:String = _saved_or_env( opts.python_exe, "TRACY_PYTHON", false )
	if python.is_empty():
		# Trimming is optional. The raw capture is still a successful result.
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "python was not found. Raw capture left at " + _trace_path )
		return OK

	var scripts:String = _saved_or_env( opts.capture_scripts, "TRACY_SCRIPTS", true )
	if scripts.is_empty():
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "tracy python scripts were not found. Raw capture left at " + _trace_path )
		return OK

	# Temps stay out of the project. A new file under res:// reloads the editor
	# script that is still waiting on this run.
	# Absolute folder for crop temps. Outside the project, so the editor does not rescan.
	var folder:String = ProjectSettings.globalize_path( "user://case_crop" )
	var work:String = ""
	if DirAccess.dir_exists_absolute( folder ):
		work = folder
	else:
		var made:Error = DirAccess.make_dir_recursive_absolute( folder )
		if made == OK or DirAccess.dir_exists_absolute( folder ):
			work = folder
	if work.is_empty():
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "could not create the crop folder. Raw capture left at " + _trace_path )
		return OK

	var trimmed:String = work.path_join( _trace_path.get_file() + ".tail" )
	var tight:String = work.path_join( _trace_path.get_file() + ".tight" )
	var trim_code:Error = _run_tracy_script( python, scripts.path_join( "trim_tracy_tail.py" ), PackedStringArray([
		_trace_path, "-o", trimmed, "--force",
	]) )
	if trim_code != OK:
		_drop_file( trimmed )
		_drop_file( tight )
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "trim left the raw capture at " + _trace_path )
		return OK

	var shift_code:Error = _run_tracy_script( python, scripts.path_join( "shift_tracy_start.py" ), PackedStringArray([
		trimmed, "--trim-init", "-o", tight, "--force",
	]) )
	_drop_file( trimmed )
	if shift_code != OK:
		_drop_file( tight )
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "shift left the raw capture at " + _trace_path )
		return OK

	# Move the cropped file onto [member _trace_path].
	# Park the raw capture until the cropped file is in its place.
	session._lvl = Log.Level.WARNING
	var parked:String = _trace_path + ".raw"
	var installed:Error = OK
	if FileAccess.file_exists( parked ):
		var cleared:Error = DirAccess.remove_absolute( parked )
		if cleared != OK:
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "could not clear " + parked )
			installed = cleared
	if installed == OK:
		var moved:Error = DirAccess.rename_absolute( _trace_path, parked )
		if moved != OK:
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "could not park the raw capture" )
			installed = moved
	if installed == OK:
		var placed:Error = DirAccess.rename_absolute( tight, _trace_path )
		if placed != OK:
			var back:Error = DirAccess.rename_absolute( parked, _trace_path )
			if back != OK:
				if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
					session.rec( "cropped trace is at " + tight + " and the raw capture is at " + parked )
			else:
				if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
					session.rec( "could not install the cropped capture" )
			installed = placed
		else:
			var dropped:Error = DirAccess.remove_absolute( parked )
			if dropped != OK and (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "cropped capture is in place. raw copy remains at " + parked )
	if installed != OK:
		_drop_file( tight )
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "cropped capture was not installed. Raw file left at " + _trace_path )
		return OK

	return OK


## Write [param text] into the open capture.
func _message( text:String ) -> void:
	# [method Profiler.message] is dropped while recording is silenced.
	if _profiler == null:
		return

	_profiler.call( &'message', text )


## The post budget stores this when cleanup did not finish. Empty when this capture is not involved.
func _clock_line() -> String:
	# [method OS.kill] does not flush the trace. The phase clock uses it so the process cannot outlive the case.
	var closed:int = _capture_pid
	if closed < 0:
		closed = _open_pid
	if closed < 0:
		closed = _prev_pid
	if closed < 0 or not OS.is_process_running( closed ):
		closed = -1
	else:
		var killed:Error = OS.kill( closed )
		if killed != OK:
			closed = -1
		else:
			# The process is gone before this returns. The profiler flag follows the socket,
			# which the client thread drops after the kill. Do not return while it still says connected.
			var deadline_msec:int = Time.get_ticks_msec() + 1000
			while Engine.has_singleton( &'Profiler' ) and Profiler.is_server_connected():
				if Time.get_ticks_msec() >= deadline_msec:
					break
				OS.delay_msec( 10 )
	var server:bool = Engine.has_singleton( &'Profiler' ) and Profiler.is_server_connected()
	var now_alive:bool = _prev_pid >= 0 and OS.is_process_running( _prev_pid )
	var open_alive:bool = _open_pid >= 0 and OS.is_process_running( _open_pid )
	if closed < 0 and _open_wait == "" and not server and not now_alive and not open_alive:
		return ""

	var left_s:float = 0.0
	if _prev_launched_msec > 0 and _prev_window_sec > 0:
		var end_msec:int = _prev_launched_msec + _prev_window_sec * 1000
		var remain:int = end_msec - Time.get_ticks_msec()
		if remain > 0:
			left_s = float( remain ) / 1000.0

	var wait:String = _open_wait
	if wait == "":
		wait = "none"
	var text:String = "capture wait=%s server=%s prev=%d left_alive=%s now_alive=%s stop=%d window=%d left=%.1f disconnected=%s" % [
		wait,
		"yes" if server else "no",
		_prev_pid,
		"yes" if _prev_left_alive else "no",
		"yes" if now_alive else "no",
		_prev_stop,
		_prev_window_sec,
		left_s,
		"yes" if _prev_disconnected else "no",
	]
	if _open_pid >= 0 and _open_pid != _prev_pid:
		text += " open=%d open_alive=%s" % [ _open_pid, "yes" if open_alive else "no" ]
	if closed >= 0:
		text += " closed=%d" % closed
	return text


## Capture text and the trace path for the result inspector. Empty when this hook did not capture.
func _section() -> Dictionary:
	if _trace_path.is_empty() and _capture_output == "":
		return {}

	return {
		&"name": "tracy-capture",
		&"text": _capture_output,
		&"trace": _trace_path,
	}


## Inspector block for this capture. The button opens the trace when that file is on disk.
static func _inspect( data:Dictionary ) -> Control:
	var box:VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title:Label = Label.new()
	title.text = str( data.get( &"name", "tracy-capture" ) )
	box.add_child( title )
	var text:String = str( data.get( &"text", "" ) ).strip_edges()
	if text != "":
		box.add_child( CopyText.make( text ) )

	var trace:String = str( data.get( &"trace", "" ) ).strip_edges()
	if trace == "":
		return box

	if not FileAccess.file_exists( trace ):
		box.add_child( CopyText.make( "Trace missing" ) )
		return box

	var button:Button = Button.new()
	button.text = "Open trace"
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var err:int = button.pressed.connect( _open_trace.bind( trace ) )
	if err != OK:
		push_error( "TracyCapture: Open trace connect failed (%s)" % error_string( err ) )
	box.add_child( button )
	return box


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

## Capture executable, Python, and both crop scripts all resolve to files.
## [param source] is the resource already in hand. The inspector passes the edited object.
static func is_configured( source:Object = null ) -> bool:
	var configured:TracyOpts = source as TracyOpts
	var capture:String = ""
	var python:String = ""
	var scripts:String = ""
	if configured != null:
		capture = configured.capture_exe
		python = configured.python_exe
		scripts = configured.capture_scripts
	return not _saved_or_env( capture, "TRACY_CAPTURE", false ).is_empty() \
		and not _saved_or_env( python, "TRACY_PYTHON", false ).is_empty() \
		and not _saved_or_env( scripts, "TRACY_SCRIPTS", true ).is_empty()


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

# The Open trace button. [method _inspect] connects it.
static func _open_trace( path:String ) -> void:
	var native:String = path.replace( "/", "\\" ) if OS.get_name() == "Windows" else path
	var opened:Error = OS.shell_open( native )
	if opened != OK:
		push_error( "TracyCapture: could not open the trace (%s)" % error_string( opened ) )


#region Paths - Who owns the capture, and where the trace file is written
#MARK: Paths
func                        __Paths__________________              ()->void:pass
# │ ___      _   _
# │| _ \__ _| |_| |_  ___
# │|  _/ _` |  _| ' \(_-<
# │|_| \__,_|\__|_||_/__/
# ╰───────────────────────

## Resolve [member opts] once. A missing saved resource uses one empty stand-in.
func _bind_opts() -> void:
	if opts != null:
		return

	var loaded:TracyOpts = TracyOpts.shared() as TracyOpts
	if loaded == null:
		if _local_opts == null:
			_local_opts = TracyOpts.new()
			# A missing saved file has no measured pad. The resource default is one second.
			_local_opts.pad_s = 0.0
		opts = _local_opts
		_opts_fallback = true
		return

	opts = loaded


## TR_Case script path when the owner has one. Otherwise the owner's own script.
func _script_path() -> String:
	if session == null \
	or not session.case_path.ends_with( ".gd" ):
		return ""

	return session.case_path


# Post returned. Record whether the process and the server were still up.
func _seal_handoff() -> void:
	_open_wait = ""
	_open_pid = -1
	if _capture_pid < 0:
		return

	_prev_pid = _capture_pid
	_prev_left_alive = OS.is_process_running( _capture_pid )
	_prev_stop = _stop_code
	_prev_launched_msec = _capture_launched_msec
	_prev_window_sec = _window_sec
	var connected:bool = Engine.has_singleton( &'Profiler' ) and Profiler.is_server_connected()
	_prev_disconnected = not connected


## Put [param why] and the capture text on the case. The result line prints both.
func _keep_capture( why:String ) -> void:
	if _capture_output.is_empty() \
	and not _capture_log.is_empty():
		_report_capture_output()

	var text:String = why
	if not _capture_output.is_empty():
		text += "\n" + _capture_output
	session._note( text )

#endregion Paths


#               ███████ ███████ ██████  ██    ██ ███████ ██████                #
#               ██      ██      ██   ██ ██    ██ ██      ██   ██               #
#               ███████ █████   ██████  ██    ██ █████   ██████                #
#                    ██ ██      ██   ██  ██  ██  ██      ██   ██               #
#               ███████ ███████ ██   ██   ████   ███████ ██   ██               #
func                        __________SERVER_________              ()->void:pass

#region Listen - Connect and disconnect watches
#MARK: Listen
func                        __Listen_________________              ()->void:pass
# │ _    _    _
# │| |  (_)__| |_ ___ _ _
# │| |__| (_-<  _/ -_) ' \
# │|____|_/__/\__\___|_||_|
# ╰─────────────────────────

## Drop the disconnect watch.
func _drop_server_disconnected() -> void:
	if _profiler == null:
		return

	var disconnected_sig:Signal = Signal(_profiler, &'server_disconnected')
	if disconnected_sig.is_connected(_on_server_disconnected):
		disconnected_sig.disconnect(_on_server_disconnected)

#endregion Listen


#region Handshake - Wait until this capture's server arrives
#MARK: Handshake
func                        __Handshake______________              ()->void:pass
# │ _  _              _    _         _
# │| || |__ _ _ _  __| |__| |_  __ _| |_____
# │| __ / _` | ' \/ _` (_-< ' \/ _` | / / -_)
# │|_||_\__,_|_||_\__,_/__/_||_\__,_|_\_\___|
# ╰───────────────────────────────────────────

func _resolve_handshake( ok:bool ) -> void:
	if not _handshake_open:
		return

	_handshake_open = false
	_disarm_deadline()
	_handshake_settled.emit( ok )

#endregion Handshake


#region Quiet - Wait until a server that is already attached leaves
#MARK: Quiet
func                        __Quiet__________________              ()->void:pass
# │  ___       _     _
# │ / _ \ _  _(_)___| |_
# │| (_) | || | / -_)  _|
# │ \__\_\\_,_|_\___|\__|
# ╰───────────────────────

func _resolve_quiet( dropped:bool ) -> void:
	if not _quiet_open:
		return

	_quiet_open = false
	_disarm_deadline()
	_quiet_settled.emit( dropped )

#endregion Quiet


#region Deadline - One timer for the connect, quiet, and name-idle waits
#MARK: Deadline
func                        __Deadline_______________              ()->void:pass
# │ ___              _ _ _
# │|   \ ___ __ _ __| | (_)_ _  ___
# │| |) / -_) _` / _` | | | ' \/ -_)
# │|___/\___\__,_\__,_|_|_|_||_\___|
# ╰──────────────────────────────────

## Wake the failure path. A scene tree reuses one timer. The script host uses [signal iterated].
func _arm_deadline( wait_s:float, fire:Callable ) -> void:
	_disarm_deadline()
	_deadline_fire = fire
	_deadline_msec = Time.get_ticks_msec() + wait_s * 1000.0

	# Scene tree. The editor reuses one timer. A script host has no tree.
	var tree:SceneTree = null
	if session != null:
		tree = session.scene_tree
	if tree != null:
		# One deadline timer on the scene tree. The next case reuses the node.
		if _deadline_timer == null:
			var prior:Node = tree.root.get_node_or_null( "TracyCaptureDeadline" )
			if prior is Timer:
				_deadline_timer = prior
				for conn:Dictionary in _deadline_timer.timeout.get_connections():
					@warning_ignore("unsafe_call_argument")
					_deadline_timer.timeout.disconnect( conn.callable )
				var adopt_err:int = _deadline_timer.timeout.connect( _fire_deadline )
				if adopt_err != OK:
					push_error( "TracyCapture deadline adopt failed (%s)" % error_string( adopt_err ) )
			else:
				var timer := Timer.new()
				timer.one_shot = true
				timer.name = "TracyCaptureDeadline"
				var timer_err:int = timer.timeout.connect( _fire_deadline )
				if timer_err != OK:
					push_error( "TracyCapture deadline connect failed (%s)" % error_string( timer_err ) )
				else:
					tree.root.add_child( timer )
					_deadline_timer = timer
		# The name-idle leaves this shared node paused. start() does not clear that.
		_deadline_timer.paused = false
		_deadline_timer.start( maxf( wait_s, 0.001 ) )
	elif _use_iterated:
		# The script host counts [signal iterated]. Disconnect first. A connect made
		# while that signal is still emitting is removed when the emit finishes.
		var sig:Signal = Signal( _host_loop, &'iterated' )
		if sig.is_connected( _on_deadline_tick ):
			sig.disconnect( _on_deadline_tick )
		var tick_err:int = sig.connect( _on_deadline_tick )
		if tick_err != OK:
			push_error( "TracyCapture deadline tick failed (%s)" % error_string( tick_err ) )
	else:
		fire.call()


func _fire_deadline() -> void:
	var fire:Callable = _deadline_fire
	_deadline_fire = Callable()
	if _deadline_timer != null:
		_deadline_timer.stop()
	_drop_iterated()
	if fire.is_valid():
		fire.call()


## Stop the deadline. The node stays for the next case.
func _disarm_deadline() -> void:
	_deadline_fire = Callable()
	if _deadline_timer != null:
		_deadline_timer.stop()
		_deadline_timer.paused = false
	_drop_iterated()


func _drop_iterated() -> void:
	if not _use_iterated:
		return

	var sig:Signal = Signal( _host_loop, &'iterated' )
	if sig.is_connected( _on_deadline_tick ):
		sig.disconnect( _on_deadline_tick )

#endregion Deadline


#region Idle - Let the client commit names before the stop signal
#MARK: Idle
func                        __Idle___________________              ()->void:pass
# │ ___    _ _
# │|_ _|__| | |___
# │ | |/ _` | / -_)
# │|___\__,_|_\___|
# ╰─────────────────

func _resolve_idle() -> void:
	_disarm_deadline()
	_idle_settled.emit()

#endregion Idle


#               ██████  ███████  ██████  ██████  ██████  ██████                #
#               ██   ██ ██      ██      ██    ██ ██   ██ ██   ██               #
#               ██████  █████   ██      ██    ██ ██████  ██   ██               #
#               ██   ██ ██      ██      ██    ██ ██   ██ ██   ██               #
#               ██   ██ ███████  ██████  ██████  ██   ██ ██████                #
func                        __________RECORD_________              ()->void:pass

#region Masks - Snapshot, write, and restore the category and feature bits
#MARK: Masks
func                        __Masks__________________              ()->void:pass
# │ __  __         _
# │|  \/  |__ _ __| |__ ___
# │| |\/| / _` (_-< / /(_-<
# │|_|  |_\__,_/__/_\_\/__/
# ╰─────────────────────────

## Stored bits among [param bits]. One query per bit: [method Profiler.is_mask_enabled] is true only when every bit in the argument is on.
func _read_mask( bits:PackedInt32Array ) -> int:
	var mask:int = 0
	for bit:int in bits:
		if Profiler.is_mask_enabled( bit ):
			mask |= bit

	return mask


## Turn [param bits] on or off so the stored field matches [param enabled].
## [constant Profiler.FEATURE_MEMORY] is ignored by the engine after startup.
func _write_mask( bits:PackedInt32Array, enabled:int ) -> void:
	var on:int = 0
	var off:int = 0
	for bit:int in bits:
		if ( enabled & bit ) != 0:
			on |= bit
		else:
			off |= bit

	if on != 0:
		Profiler.set_mask_enabled( on, true )

	if off != 0:
		Profiler.set_mask_enabled( off, false )


## Packed inspector flags to engine bits. Flag i selects [param bits] index i.
func _flags_to_mask( flags:int, bits:PackedInt32Array ) -> int:
	var mask:int = 0
	for index:int in bits.size():
		if ( flags & ( 1 << index ) ) != 0:
			mask |= bits[ index ]

	return mask

#endregion Masks


#region Enable - Queue the enable, and put the profiler back
#MARK: Enable
func                        __Enable_________________              ()->void:pass
# │ ___           _    _
# │| __|_ _  __ _| |__| |___
# │| _|| ' \/ _` | '_ \ / -_)
# │|___|_||_\__,_|_.__/_\___|
# ╰───────────────────────────

## Put the profiler back. The deadline node stays.
func _restore_profiler() -> void:
	_close_recording()
	_drop_server_disconnected()
	_profiler = null


## Masks and the enable bit. [signal Profiler.server_disconnected] calls this.
## A launch that never connected calls it directly.
func _close_recording() -> void:
	if _recording_closed:
		return

	_recording_closed = true
	_handshake_open = false
	_quiet_open = false
	_disarm_deadline()
	_arm_profiler = false
	if _profiler == null:
		return

	var connected_sig:Signal = Signal( _profiler, &'server_connected' )
	if connected_sig.is_connected( _on_server_connected ):
		connected_sig.disconnect( _on_server_connected )
	# Write the snapshotted categories and features back.
	if _masks_saved:
		_write_mask( TracyOpts.CATEGORY_BITS, _saved_category_mask )
		_write_mask( TracyOpts.FEATURE_BITS, _saved_feature_mask )
		_masks_saved = false
	_profiler.call( &'set_enabled', _profiler_was_enabled )
	_idle_settled.emit()

#endregion Enable


#                      ███████ ████████  ██████  ██████                        #
#                      ██         ██    ██    ██ ██   ██                       #
#                      ███████    ██    ██    ██ ██████                        #
#                           ██    ██    ██    ██ ██                            #
#                      ███████    ██     ██████  ██                            #
func                        __________STOP___________              ()->void:pass

#region Signal - Ctrl+C, then wait until that server is gone
#MARK: Signal
func                        __Signal_________________              ()->void:pass
# │ ___ _                _
# │/ __(_)__ _ _ _  __ _| |
# │\__ \ / _` | ' \/ _` | |
# │|___/_\__, |_||_\__,_|_|
# ╰──────|___/──────────────

func _capture_server_up() -> bool:
	if _profiler != null:
		var up:Variant = _profiler.call( &'is_server_connected' )
		if up is bool:
			var connected:bool = up
			return connected
		return false
	return Profiler.is_server_connected()


# One call for the whole wait. The next call overlaps this slice and opens another fiber.
func _sleep_slice( wait_s:float, waiting:Callable ) -> void:
	while true:
		var keep:bool = waiting.call()
		if not keep:
			return

		# A scene tree timer does not tick while an editor script is running.
		# [method SceneTree.create_timer] still fires when the tree is paused.
		if session != null and session.scene_tree != null:
			var woke:SceneTreeTimer = session.scene_tree.create_timer( maxf( wait_s, 0.001 ), true )
			await woke.timeout
			continue

		# The name-idle deadline emits [signal iterated] and resumes post on that stack.
		# Arming another listener there is undone when the emit ends. Wait for the next turn.
		if _use_iterated and _host_loop != null:
			var sig:Signal = Signal( _host_loop, &'iterated' )
			await sig
			continue

		_arm_deadline( wait_s, _resolve_reap )
		await _reap_settled


func _resolve_reap() -> void:
	_disarm_deadline()
	_reap_settled.emit()


# The clock line reads these. Launch stored the first values, and they stay wrong until post looks again.
func _note_reap() -> void:
	var alive:bool = _capture_pid >= 0 and OS.is_process_running( _capture_pid )
	_prev_left_alive = alive
	_prev_stop = _stop_code
	_prev_disconnected = not _capture_server_up()


#endregion Signal


#region Output - Text the capture process already wrote
#MARK: Output
func                        __Output_________________              ()->void:pass
# │  ___       _             _
# │ / _ \ _  _| |_ _ __ _  _| |_
# │| (_) | || |  _| '_ \ || |  _|
# │ \___/ \_,_|\__| .__/\_,_|\__|
# ╰───────────────|_|─────────────

## Read whatever tracy-capture has already written.
func _pull_capture_output() -> void:
	# The write end is gone once the process exits. Peeking that pipe reports
	# an error and drops whatever is still in it.
	var closed:bool = _capture_pid < 0 or not OS.is_process_running( _capture_pid )
	_pull_pipe( _capture_out, closed )
	_pull_pipe( _capture_err, closed )


func _pull_pipe( pipe:FileAccess, closed:bool ) -> void:
	if pipe == null \
	or not pipe.is_open():
		return

	if not closed:
		var available:int = pipe.get_length()
		if available <= 0:
			return

		var live:PackedByteArray = pipe.get_buffer( available )
		if live.is_empty():
			return

		_capture_log += live.get_string_from_utf8()
		return

	while true:
		var chunk:PackedByteArray = pipe.get_buffer( _PIPE_READ )
		if chunk.is_empty():
			return

		_capture_log += chunk.get_string_from_utf8()
		if chunk.size() < _PIPE_READ:
			return


# Copy whatever has already been read into the section text. The pipes stay open.
func _hold_capture_text() -> void:
	_pull_capture_output()
	_capture_output = _plain_capture_log()


## Keep the capture process output for the info card and close the pipes.
func _report_capture_output() -> void:
	_pull_capture_output()
	_capture_output = _plain_capture_log()
	_capture_log = ""
	# Close both capture pipes.
	if _capture_out != null and _capture_out.is_open():
		_capture_out.close()
	if _capture_err != null and _capture_err.is_open():
		_capture_err.close()
	_capture_out = null
	_capture_err = null


# The info card keeps the text without carriage returns or ANSI color.
func _plain_capture_log() -> String:
	var flat:String = _capture_log.replace( "\r\n", "\n" ).replace( "\r", "\n" )
	var ansi:RegEx = RegEx.new()
	if ansi.compile( "\u001b\\[[0-9;]*[A-Za-z]" ) == OK:
		flat = ansi.sub( flat, "", true )
	return flat.strip_edges()

#endregion Output


#region Report - Early, late, and a budget that would have fit
#MARK: Report
func                        __Report_________________              ()->void:pass
# │ ___                   _
# │| _ \___ _ __  ___ _ _| |_
# │|   / -_) '_ \/ _ \ '_|  _|
# │|_|_\___| .__/\___/_|  \__|
# ╰────────|_|─────────────────

## Warn with the gap, and a budget change when the window would move.
func _report_gap() -> void:
	if _gap_reported or _procedure_end_msec <= 0 or _disconnect_msec <= 0:
		return

	_gap_reported = true
	var where:String = _script_path()
	if where.is_empty():
		where = "unknown test"
	var procedure_s:float = 0.0
	if session != null:
		procedure_s = session.phase_budget[ Phase.SETUP ] \
			+ session.phase_budget[ Phase.RUN ] \
			+ session.phase_budget[ Phase.CLEANUP ]
	var early_ms:int = _procedure_end_msec - _disconnect_msec
	if early_ms > 0:
		# The capture ended while the procedure was still running.
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) == 0:
			return

		var early_s:float = early_ms / 1000.0
		# Raise the budget far enough that [code]-s[/code] still covers the procedure.
		var suggestion:String = ""
		if session != null and _window_sec > 0 and _capture_started_msec > 0:
			var early_used_s:float = ( _procedure_end_msec - _capture_started_msec ) / 1000.0
			var early_needed:int = maxi( _window_sec + 1, ceili( early_used_s ) )
			var early_suggested:float = _harness_for_window( early_needed, opts.pad_s, _observed_procedure_s() )
			suggestion = "Raise the procedure from %.3f to %.3f." % [ procedure_s, early_suggested ]
		if suggestion.is_empty():
			session.rec( "Tracy server disconnected %.3fs before the test finished: %s" % [ early_s, where ] )
			return
		session.rec( "Tracy server disconnected %.3fs before the test finished: %s. %s" % [ early_s, where, suggestion ] )
		return

	# The capture stayed open after the procedure. Slack within [member TracyOpts.late_allowance_s] is allowed.
	var slack_ms:int = -early_ms
	if session == null:
		return
	session._lvl = Log.Level.WARNING
	if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) == 0:
		return
	if slack_ms <= 0 or _window_sec <= 0 or _capture_started_msec <= 0:
		return

	var slack_s:float = slack_ms / 1000.0
	var allowance:float = opts.late_allowance_s
	if slack_s <= allowance:
		return

	var used_s:float = ( _procedure_end_msec - _capture_started_msec ) / 1000.0
	var needed:int = maxi( 1, ceili( used_s + allowance ) )
	if needed >= _window_sec:
		return

	var pad:float = opts.pad_s
	var suggested:float = _harness_for_window( needed, pad, _observed_procedure_s() )
	# Whole-second window for this budget and pad.
	if maxi( 1, ceili( suggested + pad ) ) >= _window_sec:
		return

	if suggested >= procedure_s - 0.0005:
		return

	session.rec( "Tracy capture stayed open %.3fs after the test finished: %s. Lower the procedure from %.3f to %.3f." % [
		slack_s, where, procedure_s, suggested,
	] )

#endregion Report


#region Suggest - Window math for that budget
#MARK: Suggest
func                        __Suggest________________              ()->void:pass
# │ ___                       _
# │/ __|_  _ __ _ __ _ ___ __| |_
# │\__ \ || / _` / _` / -_|_-<  _|
# │|___/\_,_\__, \__, \___/__/\__|
# │         |___/|___/
# ╰────────────────────────────────

## Setup, the body, and cleanup, or the span from the harness mark when a phase did not finish.
func _observed_procedure_s() -> float:
	if session == null:
		return 0.0

	var setup_s:float = session.phase_took( Phase.SETUP )
	var run_s:float = session.phase_took( Phase.RUN )
	var cleanup_s:float = session.phase_took( Phase.CLEANUP )
	if setup_s >= 0.0 and run_s >= 0.0 and cleanup_s >= 0.0:
		return setup_s + run_s + cleanup_s

	if session.harness_mark_msec > 0 and _procedure_end_msec > session.harness_mark_msec:
		return ( _procedure_end_msec - session.harness_mark_msec ) / 1000.0

	return 0.0


## Smallest budget whose capture window is at least [param needed_window] seconds.
func _harness_for_window( needed_window:int, pad:float, floor_s:float ) -> float:
	var suggested:float = maxf(floor_s, float(needed_window) - pad)
	if suggested < 0.0:
		suggested = 0.0
	if ceili(suggested + pad) < needed_window:
		suggested = maxf(floor_s, float(needed_window - 1) + 0.001 - pad)
	return suggested

#endregion Suggest


#region Tools - Capture executable, Python, and the crop scripts
#MARK: Tools
func                        __Tools__________________              ()->void:pass
# │ _____         _
# │|_   _|__  ___| |___
# │  | |/ _ \/ _ \ (_-<
# │  |_|\___/\___/_/__/
# ╰─────────────────────

## A non-empty [param configured] path does not fall through to [param env_name].
## [method OS.execute] starts the path itself. A bare name on PATH is not enough.
static func _saved_or_env( configured:String, env_name:String, directory:bool ) -> String:
	if not configured.is_empty():
		if _path_ok( configured, directory ):
			return configured

		return ""

	var from_env:String = OS.get_environment( env_name )
	if _path_ok( from_env, directory ):
		return from_env

	return ""


static func _path_ok( path:String, directory:bool ) -> bool:
	if path.is_empty():
		return false

	if directory:
		# Crop scripts. An env override that names the wrong folder must miss.
		return FileAccess.file_exists( path.path_join( "trim_tracy_tail.py" ) ) \
			and FileAccess.file_exists( path.path_join( "shift_tracy_start.py" ) )

	return FileAccess.file_exists( path )

#endregion Tools


#region Crop - Trim the tail and shift the start
#MARK: Crop
func                        __Crop___________________              ()->void:pass
# │  ___
# │ / __|_ _ ___ _ __
# │| (__| '_/ _ \ '_ \
# │ \___|_| \___/ .__/
# ╰─────────────|_|────

## Run one crop script. [param args] follow the script path.
func _run_tracy_script(python:String, script:String, args:PackedStringArray) -> Error:
	# Refusals are printed on stderr. Asking for that stream puts them in the captured text.
	var captured:Array = []
	var command:PackedStringArray = PackedStringArray([script])
	command.append_array(args)
	var exit_code:int = OS.execute(python, command, captured, true)
	var text:String = ""
	for chunk:Variant in captured:
		if chunk is String:
			text += chunk
	text = text.strip_edges()
	if exit_code != 0:
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			var detail:String = "%s failed (%d)" % [ script.get_file(), exit_code ]
			var note:String = _crop_note( text )
			if not note.is_empty():
				detail += "\n" + note
			session.rec( detail )
		return ERR_SCRIPT_FAILED

	session._lvl = Log.Level.NOTICE
	if not text.is_empty() and (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
		session.rec( _crop_note( text ) )
	return OK


## Success text from a crop script. Drops the project root and keeps the file name.
func _crop_note(text:String) -> String:
	var root:String = ProjectSettings.globalize_path("res://").replace("\\", "/").trim_suffix("/")
	var note:String = ""
	for raw:String in text.split("\n"):
		var line:String = raw.replace("\\", "/")
		if not root.is_empty():
			line = line.replace(root + "/", "")
		if not note.is_empty():
			note += "\n"
		# Wrote line. Keep the file name and drop the directory.
		var mark:String = "wrote "
		if line.begins_with( mark ):
			var rest:String = line.substr( mark.length() )
			var colon:int = rest.find( ": " )
			if colon >= 0:
				line = mark + rest.substr( 0, colon ).get_file() + rest.substr( colon )
		note += line
	return note


## Remove a crop temp when it is still on disk.
func _drop_file(path:String) -> void:
	# A crop step can fail before the temp is written.
	if not FileAccess.file_exists(path):
		return

	var removed:Error = DirAccess.remove_absolute(path)
	session._lvl = Log.Level.WARNING
	if removed != OK and (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
		session.rec( "could not remove " + path )

#endregion Crop
