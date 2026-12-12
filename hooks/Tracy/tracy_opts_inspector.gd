@tool
extends RefCounted

##[codeblock lang=text]
##│ _____                 ___                      _
##│|_   _| _ __ _ __ _  _|_ _|_ _  ____ __  ___ __| |_ ___ _ _
##│  | || '_/ _` / _| || || || ' \(_-< '_ \/ -_) _|  _/ _ \ '_|
##│  |_||_| \__,_\__|\_, |___|_||_/__/ .__/\___\__|\__\___/_|
##╰──────────────────|__/────────────|_|─────────────────────────
##[/codeblock]Controls for the Tracy options resource.
##
## [method TR_HookOpts.property_editor] loads this from the same folder as
## [code]tracy_opts.gd[/code], and only in the editor.

const _Capture = preload( "uid://c38qii7m273x0" )

const _READY_TIP:String = "Capture a Tracy trace for each run."
const _LOCKED_TIP:String = "Set the Tracy capture executable, Python, and crop scripts before this can be enabled."
const _NO_PROFILER_TIP:String = "This editor has no Profiler, so Tracy capture is unavailable."


##[codeblock lang=text]
##│ ___           _    _        _
##│| __|_ _  __ _| |__| |___ __| |
##│| _|| ' \/ _` | '_ \ / -_) _` |
##│|___|_||_\__,_|_.__/_\___\__,_|
##╰─────────────────────────────────
##[/codeblock]Check box for the enabled flag.
class Enabled extends EditorProperty:
	# Switch. _init builds it.
	var _check:CheckButton
	# True while this editor is writing the control, so the signal does not echo.
	var _listening:bool = false


	func _on_toggled( pressed:bool ) -> void:
		emit_changed( &"enabled", pressed )


	func _init() -> void:
		_check = CheckButton.new()
		_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child( _check )
		add_focusable( _check )
		# 0 is the default connect flags, and that enum has no member for it.
		@warning_ignore( "int_as_enum_without_cast" )
		var err := _check.toggled.connect( _on_toggled )
		if err != OK:
			push_error( "tracy_inspector.Enabled: toggle connect failed (%s)" % error_string( err ) )


	func _update_property() -> void:
		_listen()
		_sync()


	func _listen() -> void:
		if _listening:
			return
		var opts:Resource = get_edited_object() as Resource
		if opts == null:
			return
		# 0 is the default connect flags, and that enum has no member for it.
		@warning_ignore( "int_as_enum_without_cast" )
		var err := opts.changed.connect( _sync )
		if err != OK:
			push_error( "tracy_inspector.Enabled: changed connect failed (%s)" % error_string( err ) )
			return
		_listening = true


	func _sync() -> void:
		var opts:Object = get_edited_object()
		if opts == null:
			return
		var supported:bool = Engine.has_singleton( &"Profiler" )
		var capture_ready:bool = supported and _Capture.is_configured( opts )
		var enabled:Variant = opts.get( &"enabled" )
		var on:bool = enabled if enabled is bool else false
		_check.visible = supported
		_check.disabled = not capture_ready
		if not supported:
			_check.tooltip_text = _NO_PROFILER_TIP
			_check.set_pressed_no_signal( false )
			return
		if capture_ready:
			_check.tooltip_text = _READY_TIP
			_check.set_pressed_no_signal( on )
			return
		_check.tooltip_text = _LOCKED_TIP
		_check.set_pressed_no_signal( false )


##[codeblock lang=text]
##│ ___         _
##│| _ \__ _ __| |
##│|  _/ _` / _` |
##│|_| \__,_\__,_|
##╰─────────────────
##[/codeblock]Slider for the capture pad, in seconds.
class Pad extends EditorProperty:
	# Pad slider. _init builds it.
	var _slider:EditorSpinSlider
	# True while this editor is writing the control, so the signal does not echo.
	var _listening:bool = false


	func _on_value( value:float ) -> void:
		if _slider.read_only:
			return
		emit_changed( &"pad_s", value, &"", true )


	func _on_ungrabbed() -> void:
		if _slider.read_only:
			return
		emit_changed( &"pad_s", _slider.value )


	func _init() -> void:
		_slider = EditorSpinSlider.new()
		_slider.min_value = 0.0
		_slider.max_value = 120.0
		_slider.step = 0.01
		_slider.suffix = "s"
		_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child( _slider )
		add_focusable( _slider )
		# 0 is the default connect flags, and that enum has no member for it.
		@warning_ignore( "int_as_enum_without_cast" )
		var err := _slider.value_changed.connect( _on_value )
		if err != OK:
			push_error( "tracy_inspector.Pad: value connect failed (%s)" % error_string( err ) )
		# 0 is the default connect flags, and that enum has no member for it.
		@warning_ignore( "int_as_enum_without_cast" )
		var grab_err := _slider.ungrabbed.connect( _on_ungrabbed )
		if grab_err != OK:
			push_error( "tracy_inspector.Pad: ungrab connect failed (%s)" % error_string( grab_err ) )


	func _update_property() -> void:
		_listen()
		_sync()


	func _listen() -> void:
		if _listening:
			return
		var opts:Resource = get_edited_object() as Resource
		if opts == null:
			return
		# 0 is the default connect flags, and that enum has no member for it.
		@warning_ignore( "int_as_enum_without_cast" )
		var err := opts.changed.connect( _sync )
		if err != OK:
			push_error( "tracy_inspector.Pad: changed connect failed (%s)" % error_string( err ) )
			return
		_listening = true


	func _sync() -> void:
		var opts:Object = get_edited_object()
		if opts == null:
			return
		var capture_ready:bool = Engine.has_singleton( &"Profiler" ) and _Capture.is_configured( opts )
		var raw:Variant = opts.get( &"pad_s" )
		var pad:float = raw if raw is float else 0.0
		_slider.read_only = not capture_ready
		_slider.tooltip_text = _READY_TIP if capture_ready else _LOCKED_TIP
		_slider.set_value_no_signal( pad )


#         ███    ███ ███████ ████████ ██   ██  ██████  ██████  ███████         #
#         ████  ████ ██         ██    ██   ██ ██    ██ ██   ██ ██              #
#         ██ ████ ██ █████      ██    ███████ ██    ██ ██   ██ ███████         #
#         ██  ██  ██ ██         ██    ██   ██ ██    ██ ██   ██      ██         #
#         ██      ██ ███████    ██    ██   ██  ██████  ██████  ███████         #
func                        _________METHODS_________              ()->void:pass

static func for_property( prop_name:String ) -> EditorProperty:
	if prop_name == "enabled":
		return Enabled.new()
	if prop_name == "pad_s":
		return Pad.new()
	return null
