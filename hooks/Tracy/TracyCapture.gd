@tool
extends TR_Hook

## Capture hook. The runner loads this script, calls [method pre] and [method post], and reads [member retcode].
##
## [method _pre] runs before setup. [method _post] runs after the procedure,
## including a timeout. Paths, the budget, and the phase times come from
## [member session]. The executable, Python, and pad come from this hook's
## options. The trace is the script's name, the run kind, and [code].tracy[/code],
## in that script's folder.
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

# Process start beside the connect wait. Pre may also wait out a server that is already attached.
const _LAUNCH_SLACK_S:float = 1.0

# One Python process on the main thread. Post runs the stop signal, then each crop script.
const _PYTHON_STEP_S:float = 2.0

# Ctrl+C on the capture's own console. Same stop as -s: the process writes the file.
# Exit 4 means the console is shared, so the signal is not sent.
const _SIGINT_CODE:String = "import ctypes,time;k=ctypes.windll.kernel32;u=ctypes.c_uint32;k.AttachConsole.argtypes=[u];k.GenerateConsoleCtrlEvent.argtypes=[u,u];k.SetConsoleCtrlHandler.argtypes=[ctypes.c_void_p,ctypes.c_bool];k.GetConsoleProcessList.argtypes=[ctypes.POINTER(u),u];k.GetConsoleProcessList.restype=u;pid=%d;k.FreeConsole();ok=k.AttachConsole(pid);buf=(u*32)();n=k.GetConsoleProcessList(buf,32) if ok else 0;me=k.GetCurrentProcessId();shared=any(buf[i] not in (me,pid) for i in range(n));k.SetConsoleCtrlHandler(None,True);sent=k.GenerateConsoleCtrlEvent(0,0) if ok and not shared else 0;time.sleep(0.2);k.FreeConsole();raise SystemExit(2 if not ok else 4 if shared else 0 if sent else 3)"

# One read from a capture pipe whose write end has already closed.
const _PIPE_READ:int = 65536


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

# True when another Tracy server was already attached.
var _server_already_connected:bool = false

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

# Fired from the connect signal, or from the deadline when that signal does not come.
signal _handshake_settled( ok:bool )

# Fired when the server leaves, or from the deadline when it stays.
signal _quiet_settled( dropped:bool )

# Failure clock for the connect and quiet waits. A connect or a disconnect disarms it.
# The node stays for the next case. Nothing frees it while a server is connected.
var _deadline_timer:Timer
var _deadline_msec:float = 0
var _deadline_fire:Callable

# Host loop, read once before the first arm. The same for every case in the process.
static var _host_loop:MainLoop
static var _use_iterated:bool = false
static var _host_ready:bool = false

# True after server_disconnected has restored the profiler.
var _recording_closed:bool = false

# Name-idle timer was started and paused before recording. Post only unpauses it.
var _idle_ready:bool = false

# Name-idle wait. One wake of the deadline, before the stop signal.
signal _idle_settled

# Milliseconds when the Tracy server left. Zero until that is known.
var _disconnect_msec:int = 0

# Milliseconds when the procedure returned and post began.
var _procedure_end_msec:int = 0

# True after the budget gap has been reported for this capture.
var _gap_reported:bool = false

#             ███████ ██    ██ ███████ ███    ██ ████████ ███████              #
#             ██      ██    ██ ██      ████   ██    ██    ██                   #
#             █████   ██    ██ █████   ██ ██  ██    ██    ███████              #
#             ██       ██  ██  ██      ██  ██ ██    ██         ██              #
#             ███████   ████   ███████ ██   ████    ██    ███████              #
func                        __________EVENTS_________              ()->void:pass

## [signal Profiler.server_connected]. The capture process is that server.
## [method _arm_recording] queues the enable and returns. The frame flush
## applies that queue, then the deferred signal resumes [method _pre].
func _on_server_connected() -> void:
	if not _handshake_open:
		return

	_handshake_open = false
	_disarm_deadline()
	_prepare_idle()
	_capture_started_msec = Time.get_ticks_msec()
	_arm_recording()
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


#          ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████         #
#         ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██              #
#         ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████           #
#         ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██              #
#          ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████         #
func                        ________OVERRIDE_________              ()->void:pass

static func _hook_opts() -> GDScript:
	return TracyOpts


## Pre covers a server that is already attached and this capture connecting.
## Post covers the name idle, the stop, the file closing, and the crop.
## A phase the case already stored stays as the case wrote it.
func _bind_host( owner:Object ) -> void:
	super._bind_host( owner )
	_bind_opts()
	if session == null:
		return

	var connect_s:float = opts.connect_wait_s
	var pre_s:float = connect_s + connect_s + _LAUNCH_SLACK_S
	var tools:int = 1
	if opts.capture_crop:
		tools += 2

	var post_s:float = float( _NAME_IDLE_MSEC ) / 1000.0 \
		+ opts.capture_timeout_s \
		+ _PYTHON_STEP_S * float( tools )
	if not session.phase_budget.has( CaseSession.Phase.PRE ):
		session.phase_budget[ CaseSession.Phase.PRE ] = maxf( session.budget_s, pre_s )
	if not session.phase_budget.has( CaseSession.Phase.POST ):
		session.phase_budget[ CaseSession.Phase.POST ] = maxf( session.budget_s, post_s )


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
	_remember_host()

	# A fresh process is already silent. A queued silence lands on the next
	# frame mark, before a later connect signal arms this capture.
	_arm_profiler = true
	if _profiler_was_enabled:
		_profiler.call( &'set_enabled', false )

	_listen_server_connected()
	_listen_server_disconnected()

	# Masks land before the arm, so the connect flush only queues the enable.
	if not _opts_fallback:
		_apply_masks()

	# A capture still attached from the previous case shares this console, and
	# the stopper then refuses Ctrl+C. Wait for it to drop. A server that
	# stays is someone else's profiler.
	if Profiler.is_server_connected():
		var quiet:bool = await _await_server_quiet( opts.connect_wait_s )
		if not quiet:
			session._lvl = Log.Level.WARNING
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "Tracy server is already connected" )
			_server_already_connected = true
			_arm_recording()
			return OK

	var exe:String = _saved_or_env( opts.capture_exe, "TRACY_CAPTURE", false )
	if exe.is_empty():
		session._lvl = Log.Level.ERROR
		if (session._log_mask & Log.Level.EXCLUSIVE_ERROR) != 0:
			session.rec( "tracy-capture was not found" )
		_restore_profiler()
		return ERR_FILE_NOT_FOUND

	var script_path:String = _script_path()
	# Trace file name. The run kind keeps each launch's file.
	var kind:String = "editorscript"
	if session != null and not session.run_kind.is_empty():
		kind = session.run_kind
	var capture_file:String = "%s.%s.tracy" % [ script_path.get_basename(), kind ]
	_trace_path = _absolute_trace( capture_file )
	session._lvl = Log.Level.NOTICE
	if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
		session.rec( "script %s" % script_path )

	# Capture window. Declared harness time plus the stored pad, in whole seconds.
	var window_sec:int = maxi( 1, ceili( _budget_s() + opts.pad_s ) )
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
	var launched:Dictionary = OS.execute_with_pipe( exe, _capture_cmd, false )
	if not launched.is_empty():
		_capture_pid = launched.pid
		_capture_out = launched.stdio
		_capture_err = launched.stderr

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
	var connected:bool = await _await_handshake()
	if not connected:
		await _stop_capture()
		_keep_capture( "timed out waiting for tracy-capture to connect on port %d" % Profiler.get_port() )
		return ERR_CANT_CONNECT

	return OK


## Wait until the capture process saves the file, then crop it.
func _post() -> Error:
	# The procedure has returned. Silence, let the client commit names, then stop.
	# [signal Profiler.server_disconnected] restores the profiler. The file is done then.
	_mark_procedure_end()
	if _server_already_connected:
		_profiler.call( &'set_enabled', _profiler_was_enabled )
		_report_gap()
		return OK

	_arm_profiler = false
	_profiler.call( &'set_enabled', false )
	await _await_idle()

	# [code]SIGINT[/code] is the stop [code]-s[/code] uses. The process writes the file, then exits.
	# Python is optional here. Without it, [code]-s[/code] still closes the file.
	if _capture_pid >= 0 \
	and OS.is_process_running( _capture_pid ):
		if _saved_or_env( opts.python_exe, "TRACY_PYTHON", false ).is_empty():
			session._lvl = Log.Level.WARNING
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "python was not found. capture left until -s ends" )
		else:
			_signal_capture()

	await _await_server_left()
	_capture_ended_msec = Time.get_ticks_msec()
	if _disconnect_msec <= 0:
		_disconnect_msec = _capture_ended_msec
	_pull_capture_output()
	_report_capture_output()
	_report_gap()
	_remember_pad()
	_capture_pid = -1
	_drop_server_disconnected()
	var cropped:Error = _crop_trace()
	return cropped


## Write [param text] into the open capture.
func _message( text:String ) -> void:
	# [method Profiler.message] is dropped while recording is silenced.
	if _profiler == null:
		return

	_profiler.call( &'message', text )


## Capture text and the trace path for the result inspector. Empty when this hook did not capture.
func _section() -> Dictionary:
	if _trace_path.is_empty() and _capture_output == "":
		return {}

	return {
		&"name": "tracy-capture",
		&"text": _capture_output,
		&"trace": _trace_path,
	}


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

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


## Read the host loop once. A script host has [signal iterated]. An editor tree does not.
func _remember_host() -> void:
	if _host_ready:
		return

	_host_ready = true
	_host_loop = Engine.get_main_loop()
	_use_iterated = _host_loop != null and _host_loop.has_signal( &'iterated' )


## TR_Case script path when the owner has one. Otherwise the owner's own script.
func _script_path() -> String:
	if session == null \
	or not session.case_path.ends_with( ".gd" ):
		return ""

	return session.case_path


## Native path beside the script. A pack has no project directory, so [code]CASE_PROJECT[/code] supplies it.
func _absolute_trace( res_path:String ) -> String:
	var native:String = ProjectSettings.globalize_path( res_path )
	if native.is_absolute_path():
		return native

	var root:String = OS.get_environment( "CASE_PROJECT" )
	if root.is_empty():
		return native

	return root.path_join( native )


func _budget_s() -> float:
	if session == null:
		return 1.0
	return maxf( session.budget_s, 0.0 )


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

## Listen for [signal Profiler.server_connected] for this capture's handshake.
func _listen_server_connected() -> void:
	if _profiler == null:
		return

	var connected_sig:Signal = Signal( _profiler, &'server_connected' )
	if connected_sig.is_connected( _on_server_connected ):
		return

	var err:int = connected_sig.connect( _on_server_connected )
	if err != OK:
		push_error( "TracyCapture connect listen failed (%s)" % error_string( err ) )


## Listen for [signal Profiler.server_disconnected] until the capture wait ends.
func _listen_server_disconnected() -> void:
	if _profiler == null:
		return

	var disconnected_sig:Signal = Signal(_profiler, &'server_disconnected')
	if disconnected_sig.is_connected(_on_server_disconnected):
		return

	@warning_ignore("return_value_discarded")
	disconnected_sig.connect(_on_server_disconnected)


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

## True when [signal Profiler.server_connected] arrives before [member TracyOpts.connect_wait_s] elapses.
## The resume is deferred until the frame flush has applied the queued enable.
func _await_handshake() -> bool:
	var wait_s:float = opts.connect_wait_s
	if wait_s <= 0.0:
		return false

	_handshake_open = true
	_arm_deadline( wait_s, _resolve_handshake.bind( false ) )
	return await _handshake_settled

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

## True when the server leaves before [param wait_s] elapses.
## The resume is deferred until the frame flush that reported the disconnect has returned.
func _await_server_quiet( wait_s:float ) -> bool:
	if not Profiler.is_server_connected():
		return true

	if wait_s <= 0.0:
		return false

	_quiet_open = true
	_arm_deadline( wait_s, _resolve_quiet.bind( false ) )
	return await _quiet_settled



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
		_ensure_deadline_timer( tree )
		# The name-idle leaves this shared node paused. start() does not clear that.
		_deadline_timer.paused = false
		_deadline_timer.start( maxf( wait_s, 0.001 ) )
	elif _use_iterated:
		_listen_iterated()
	else:
		fire.call()


func _ensure_deadline_timer( tree:SceneTree ) -> void:
	if _deadline_timer != null:
		return

	var prior:Node = tree.root.get_node_or_null( "TracyCaptureDeadline" )
	if prior is Timer:
		_deadline_timer = prior
		for conn:Dictionary in _deadline_timer.timeout.get_connections():
			@warning_ignore("unsafe_call_argument")
			_deadline_timer.timeout.disconnect( conn.callable )
		var adopt_err:int = _deadline_timer.timeout.connect( _fire_deadline )
		if adopt_err != OK:
			push_error( "TracyCapture deadline adopt failed (%s)" % error_string( adopt_err ) )
		return

	var timer := Timer.new()
	timer.one_shot = true
	timer.name = "TracyCaptureDeadline"
	var err:int = timer.timeout.connect( _fire_deadline )
	if err != OK:
		push_error( "TracyCapture deadline connect failed (%s)" % error_string( err ) )
		return

	tree.root.add_child( timer )
	_deadline_timer = timer


func _fire_deadline() -> void:
	var fire:Callable = _deadline_fire
	_deadline_fire = Callable()
	if _deadline_timer != null:
		_deadline_timer.stop()
	_drop_iterated()
	if fire.is_valid():
		fire.call()


func _on_deadline_tick() -> void:
	if not _deadline_fire.is_valid() \
	or Time.get_ticks_msec() < _deadline_msec:
		return

	_fire_deadline()


## Stop the deadline. The node stays for the next case.
func _disarm_deadline() -> void:
	_deadline_fire = Callable()
	if _deadline_timer != null:
		_deadline_timer.stop()
		_deadline_timer.paused = false
	_drop_iterated()


func _listen_iterated() -> void:
	var sig:Signal = Signal( _host_loop, &'iterated' )
	if sig.is_connected( _on_deadline_tick ):
		return

	var err:int = sig.connect( _on_deadline_tick )
	if err != OK:
		push_error( "TracyCapture deadline tick failed (%s)" % error_string( err ) )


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

func _prepare_idle() -> void:
	if _deadline_timer == null \
	or _NAME_IDLE_MSEC <= 0:
		return

	_deadline_timer.paused = true
	_deadline_timer.wait_time = maxf( float( _NAME_IDLE_MSEC ) / 1000.0, 0.001 )
	_deadline_timer.start()
	_idle_ready = true


## One wake of the deadline. The client uses it to commit names before the stop signal.
## The timer was started and paused before recording. This only unpauses it.
func _await_idle() -> void:
	if _NAME_IDLE_MSEC <= 0:
		return

	if _idle_ready \
	and _deadline_timer != null:
		_deadline_fire = _resolve_idle
		_deadline_msec = Time.get_ticks_msec() + _NAME_IDLE_MSEC
		_deadline_timer.paused = false
		await _idle_settled
		_idle_ready = false
		return

	_arm_deadline( float( _NAME_IDLE_MSEC ) / 1000.0, _resolve_idle )
	await _idle_settled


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

## Snapshot the live mask, then write the selected categories and features.
## A second call keeps the first snapshot.
func _apply_masks() -> void:
	if _masks_saved:
		return

	_saved_category_mask = _read_mask( TracyOpts.CATEGORY_BITS )
	_saved_feature_mask = _read_mask( TracyOpts.FEATURE_BITS )
	_masks_saved = true
	_write_mask( TracyOpts.CATEGORY_BITS, _flags_to_mask( opts.categories, TracyOpts.CATEGORY_BITS ) )
	_write_mask( TracyOpts.FEATURE_BITS, _flags_to_mask( opts.features, TracyOpts.FEATURE_BITS ) )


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


## Write the snapshotted categories and features back.
func _restore_masks() -> void:
	if _profiler == null \
	or not _masks_saved:
		_masks_saved = false
		return

	_write_mask( TracyOpts.CATEGORY_BITS, _saved_category_mask )
	_write_mask( TracyOpts.FEATURE_BITS, _saved_feature_mask )
	_masks_saved = false

#endregion Masks


#region Enable - Queue the enable, and put the profiler back
#MARK: Enable
func                        __Enable_________________              ()->void:pass
# │ ___           _    _
# │| __|_ _  __ _| |__| |___
# │| _|| ' \/ _` | '_ \ / -_)
# │|___|_||_\__,_|_.__/_\___|
# ╰───────────────────────────

## Queue the profiler enable. Masks are already written.
## The profiler stays a singleton call.
func _arm_recording() -> void:
	if not _arm_profiler \
	or _profiler == null:
		return

	if _opts_fallback:
		return

	_profiler.call( &'set_enabled', true )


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
	_restore_masks()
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

## Stop a connected capture so [code]-s[/code] does not have to run out.
## The helper attaches to that process's console and sends Ctrl+C.
## A shared console is refused: the signal would hit every process on it.
func _signal_capture() -> void:
	# [method OS.execute] starts the path itself. A bare python on PATH is not enough.
	var python:String = _saved_or_env( opts.python_exe, "TRACY_PYTHON", false )
	assert( not python.is_empty() )

	var captured:Array = []
	var exit_code:int = OS.execute(
			python,
			PackedStringArray([ "-c", _SIGINT_CODE % _capture_pid ]),
			captured, true )

	if exit_code == 0:
		return

	session._lvl = Log.Level.WARNING
	if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) == 0:
		return

	var detail:String = ""
	for chunk:Variant in captured:
		detail += str(chunk)

	detail = detail.strip_edges()
	if detail.is_empty():
		session.rec( "tracy-capture stop signal failed (%d)" % exit_code )
		return

	session.rec( "tracy-capture stop signal failed (%d) %s" % [exit_code, detail] )


## End a capture that will not save. Returns once that server is gone.
func _stop_capture() -> void:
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

	await _await_server_left()
	_report_capture_output()
	_capture_pid = -1
	_restore_profiler()


## Block until [signal Profiler.server_disconnected], or until [member TracyOpts.capture_timeout_s] elapses.
## A server that stays does not hold the case. [method _close_recording] still runs.
func _await_server_left() -> void:
	if _profiler == null \
	or not _profiler.call( &'is_server_connected' ):
		_close_recording()
		return

	var dropped:bool = await _await_server_quiet( opts.capture_timeout_s )
	session._lvl = Log.Level.WARNING
	if not dropped and (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
		session.rec( "Tracy server stayed connected" )

	_close_recording()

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


## Keep the capture process output for the info card and close the pipes.
func _report_capture_output() -> void:
	_pull_capture_output()
	_capture_output = _plain_capture( _capture_log )
	_capture_log = ""
	# Close both capture pipes.
	if _capture_out != null and _capture_out.is_open():
		_capture_out.close()
	if _capture_err != null and _capture_err.is_open():
		_capture_err.close()
	_capture_out = null
	_capture_err = null


func _plain_capture( text:String ) -> String:
	var flat:String = text.replace( "\r\n", "\n" ).replace( "\r", "\n" )
	var ansi := RegEx.new()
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

## Record the procedure end. A server that has already left is stamped from the handshake.
func _mark_procedure_end() -> void:
	_procedure_end_msec = Time.get_ticks_msec()

	if _disconnect_msec > 0 \
	or _profiler == null:
		return

	if _profiler.call(&'is_server_connected'):
		return

	_disconnect_msec = _estimate_disconnect_msec()


## [code]-s[/code] deadline when the frame mark has not emitted the signal yet.
func _estimate_disconnect_msec() -> int:
	var now:int = Time.get_ticks_msec()
	if _capture_started_msec <= 0 or _window_sec <= 0:
		return now
	var deadline:int = _capture_started_msec + _window_sec * 1000
	if deadline > 0 and deadline < now:
		return deadline
	return now


## Warn with the gap, and a budget change when the window would move.
func _report_gap() -> void:
	if _gap_reported or _procedure_end_msec <= 0 or _disconnect_msec <= 0:
		return

	_gap_reported = true
	var where:String = _script_path()
	if where.is_empty():
		where = "unknown test"
	var early_ms:int = _procedure_end_msec - _disconnect_msec
	if early_ms > 0:
		_report_early(where, early_ms)
		return

	_report_late(where, -early_ms)


## The capture ended while the procedure was still running.
func _report_early( where:String, early_ms:int ) -> void:
	session._lvl = Log.Level.WARNING
	if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) == 0:
		return

	var early_s:float = early_ms / 1000.0
	var suggestion:String = _early_suggestion()
	if suggestion.is_empty():
		session.rec( "Tracy server disconnected %.3fs before the test finished: %s" % [early_s, where] )
		return
	session.rec( "Tracy server disconnected %.3fs before the test finished: %s. %s" % [early_s, where, suggestion] )


## The capture stayed open after the procedure. Slack within [member TracyOpts.late_allowance_s] is allowed.
func _report_late( where:String, slack_ms:int ) -> void:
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

	var used_s:float = (_procedure_end_msec - _capture_started_msec) / 1000.0
	var needed:int = maxi( 1, ceili( used_s + allowance ) )
	if needed >= _window_sec:
		return

	var pad:float = opts.pad_s
	var suggested:float = _harness_for_window(needed, pad, _observed_procedure_s())
	# Whole-second window for this budget and pad.
	if maxi( 1, ceili( suggested + pad ) ) >= _window_sec:
		return

	if suggested >= _budget_s() - 0.0005:
		return

	session.rec( "Tracy capture stayed open %.3fs after the test finished: %s. Lower %s from %.3f to %.3f." % [
		slack_s, where, "budget_s", _budget_s(), suggested,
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

## Raise the budget far enough that [code]-s[/code] still covers the procedure.
func _early_suggestion() -> String:
	if session == null or _window_sec <= 0 or _capture_started_msec <= 0:
		return ""
	var used_s:float = (_procedure_end_msec - _capture_started_msec) / 1000.0
	var needed:int = maxi(_window_sec + 1, ceili(used_s))
	var suggested:float = _harness_for_window(needed, opts.pad_s, _observed_procedure_s())
	return "Raise %s from %.3f to %.3f." % [ "budget_s", _budget_s(), suggested ]


## Setup, the body, and cleanup, or the span from the harness mark when a phase did not finish.
func _observed_procedure_s() -> float:
	if session == null:
		return 0.0

	if session.setup_s >= 0.0 and session.run_s >= 0.0 and session.cleanup_s >= 0.0:
		return session.setup_s + session.run_s + session.cleanup_s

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


#region Window - Declared capture window and the measured pad
#MARK: Window
func                        __Window_________________              ()->void:pass
# │__      ___         _
# │\ \    / (_)_ _  __| |_____ __ __
# │ \ \/\/ /| | ' \/ _` / _ \ V  V /
# │  \_/\_/ |_|_||_\__,_\___/\_/\_/
# ╰──────────────────────────────────

## Fold one measured pad into the setting. The mean keeps the last 32 samples.
func _store_pad( sample:float ) -> void:
	var n:int = opts.pad_samples
	var avg:float = opts.pad_s
	var next:float = maxf(sample, 0.0)
	var next_n:int = 1
	if n > 0:
		var weight:int = mini(n, 31)
		next = (avg * float(weight) + sample) / float(weight + 1)
		next_n = mini(n + 1, 32)
	opts.pad_s = next
	opts.pad_samples = next_n


func _remember_pad() -> void:
	if session == null \
	or _capture_launched_msec <= 0 \
	or _capture_ended_msec <= 0:
		return
	var setup_s:float = session.setup_s
	var run_s:float = session.run_s
	var cleanup_s:float = session.cleanup_s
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
	var wall:float = (_capture_ended_msec - _capture_launched_msec) / 1000.0
	var harness:float = setup_s + run_s + cleanup_s
	# Time from launch until setup. Folding wall-minus-harness would grow every run,
	# because [code]-s[/code] holds the process open for the whole window.
	var sample:float = 0.0
	var mark:int = session.harness_mark_msec
	if mark > _capture_launched_msec:
		sample = (mark - _capture_launched_msec) / 1000.0
	session._lvl = Log.Level.NOTICE
	if (session._log_mask & Log.Level.EXCLUSIVE_NOTICE) != 0:
		session.rec( "capture wall=%.3f harness=%.3f pad=%.3f start=%d end=%d" % [
			wall, harness, sample, _capture_launched_msec, _capture_ended_msec,
		] )
	_store_pad(sample)

#endregion Window


#region Tools - Capture executable, Python, and the crop scripts
#MARK: Tools
func                        __Tools__________________              ()->void:pass
# │ _____         _
# │|_   _|__  ___| |___
# │  | |/ _ \/ _ \ (_-<
# │  |_|\___/\___/_/__/
# ╰─────────────────────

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

## Trim the saved tail, then drop the startup frames. The file at [member _trace_path] is the result.
func _crop_trace() -> Error:
	# Both scripts refuse an output path equal to the input, so the crop lands in temps first.
	if _trace_path.is_empty() or not FileAccess.file_exists(_trace_path):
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
	var work:String = _crop_dir()
	if work.is_empty():
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "could not create the crop folder. Raw capture left at " + _trace_path )
		return OK

	var trimmed:String = work.path_join( _trace_path.get_file() + ".tail" )
	var tight:String = work.path_join( _trace_path.get_file() + ".tight" )
	var trim_code:Error = _run_tracy_script(python, scripts.path_join("trim_tracy_tail.py"), PackedStringArray([
		_trace_path, "-o", trimmed, "--force",
	]))
	if trim_code != OK:
		_drop_file(trimmed)
		_drop_file(tight)
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "trim left the raw capture at " + _trace_path )
		return OK

	var shift_code:Error = _run_tracy_script(python, scripts.path_join("shift_tracy_start.py"), PackedStringArray([
		trimmed, "--trim-init", "-o", tight, "--force",
	]))
	_drop_file(trimmed)
	if shift_code != OK:
		_drop_file(tight)
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "shift left the raw capture at " + _trace_path )
		return OK

	var installed:Error = _install_cropped(tight)
	if installed != OK:
		_drop_file(tight)
		session._lvl = Log.Level.WARNING
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "cropped capture was not installed. Raw file left at " + _trace_path )
		return OK

	return OK


## Absolute folder for crop temps. Outside the project, so the editor does not rescan.
func _crop_dir() -> String:
	var folder:String = ProjectSettings.globalize_path( "user://case_crop" )
	if DirAccess.dir_exists_absolute( folder ):
		return folder

	var made:Error = DirAccess.make_dir_recursive_absolute( folder )
	if made != OK and not DirAccess.dir_exists_absolute( folder ):
		return ""

	return folder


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


## Move [param tight] onto [member _trace_path].
func _install_cropped(tight:String) -> Error:
	session._lvl = Log.Level.WARNING
	# Park the raw capture until the cropped file is in its place.
	var parked:String = _trace_path + ".raw"
	if FileAccess.file_exists(parked):
		var cleared:Error = DirAccess.remove_absolute(parked)
		if cleared != OK:
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "could not clear " + parked )
			return cleared

	var moved:Error = DirAccess.rename_absolute(_trace_path, parked)
	if moved != OK:
		if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
			session.rec( "could not park the raw capture" )
		return moved

	var placed:Error = DirAccess.rename_absolute(tight, _trace_path)
	if placed != OK:
		var back:Error = DirAccess.rename_absolute(parked, _trace_path)
		if back != OK:
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "cropped trace is at " + tight + " and the raw capture is at " + parked )
		else:
			if (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
				session.rec( "could not install the cropped capture" )
		return placed

	var dropped:Error = DirAccess.remove_absolute(parked)
	if dropped != OK and (session._log_mask & Log.Level.EXCLUSIVE_WARNING) != 0:
		session.rec( "cropped capture is in place. raw copy remains at " + parked )
	return OK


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
