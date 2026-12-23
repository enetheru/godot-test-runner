@tool
extends EditorInspectorPlugin

##[codeblock lang=text]
##│  ___       _        ___                      _
##│ / _ \ _ __| |_ ___ |_ _|_ _  ____ __  ___ __| |_ ___ _ _
##│| (_) | '_ \  _(_-<  | || ' \(_-< '_ \/ -_) _|  _/ _ \ '_|
##│ \___/| .__/\__/__/ |___|_||_/__/ .__/\___\__|\__\___/_|
##╰──────|_|───────────────────────|_|─────────────────────────
##[/codeblock]Custom inspector for the shared Test Runner options, and for each hook's options.
##
## One plugin covers both. A hook resource opened on its own, or as one of the
## folds under Hook Opts, uses [method TR_HookOpts.property_editor].

const _HookCatalog = preload( "../runner/hook_catalog.gd" )


##[codeblock lang=text]
##│ _                _ ___    _ _ _
##│| |   _____ _____| | __|__| (_) |_ ___ _ _
##│| |__/ -_) V / -_) | _|/ _` | |  _/ _ \ '_|
##│|____\___|\_/\___|_|___\__,_|_|\__\___/_|
##╰─────────────────────────────────────────────
##[/codeblock]Full ceiling list. The exported enum only has Notice and above.
class LevelEditor extends EditorProperty:
	const _Log = preload( "uid://br7jtx5cntuan" )

	# Ceiling list. _init builds it.
	var _option:OptionButton


	func _on_selected( index:int ) -> void:
		if index < 0 or index >= _Log.CEILINGS.size():
			return
		emit_changed( &"logging_level", _Log.CEILINGS[ index ] )


	func _init() -> void:
		_option = OptionButton.new()
		_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for mask:int in _Log.CEILINGS:
			_option.add_item( _Log.level_label( mask ) )
		add_child( _option )
		add_focusable( _option )
		var err := _option.item_selected.connect( _on_selected )
		if err != OK:
			push_error( "opts_inspector.LevelEditor: select connect failed (%s)" % error_string( err ) )


	func _update_property() -> void:
		var opts:TR_Opts = get_edited_object() as TR_Opts
		if opts == null:
			return
		var idx:int = _Log.CEILINGS.find( opts.logging_level )
		if idx < 0:
			idx = 0
		_option.set_block_signals( true )
		_option.select( idx )
		_option.set_block_signals( false )


##[codeblock lang=text]
##│ ___          _     ___ _           _
##│|   \ ___  __| |__ / __| |_  ___ __| |__
##│| |) / _ \/ _| / /| (__| ' \/ -_) _| / /
##│|___/\___/\__|_\_\ \___|_||_\___\__|_\_\
##╰─────────────────────────────────────────
##[/codeblock]One dock check. It follows the resource, and the panel check follows it back.
class DockCheck extends EditorProperty:
	# The check the editor draws.
	var _check:CheckBox
	# Property name on the options resource.
	var _prop:StringName
	# True after [signal Resource.changed] is connected.
	var _listening:bool = false


	func _on_toggled( on:bool ) -> void:
		emit_changed( _prop, on )


	func _init( prop:StringName, caption:String ) -> void:
		_prop = prop
		_check = CheckBox.new()
		_check.text = caption
		_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child( _check )
		add_focusable( _check )
		var err:int = _check.toggled.connect( _on_toggled )
		if err != OK:
			push_error( "opts_inspector.DockCheck: toggle connect failed (%s)" % error_string( err ) )


	func _update_property() -> void:
		var opts:TR_Opts = get_edited_object() as TR_Opts
		if opts != null and not _listening:
			var err:int = opts.changed.connect( _sync )
			if err != OK:
				push_error( "opts_inspector.DockCheck: changed connect failed (%s)" % error_string( err ) )
			else:
				_listening = true
		_sync()


	func _sync() -> void:
		var opts:TR_Opts = get_edited_object() as TR_Opts
		if opts == null:
			return

		var on:bool = false
		match _prop:
			&"autoscroll":
				on = opts.autoscroll
			&"inspector":
				on = opts.inspector
		_check.set_pressed_no_signal( on )


##[codeblock lang=text]
##│ ___            _   _         _
##│| _ \_  _ _ _  | |_(_)_ _  __| |___
##│|   / || | ' \ | / / | ' \/ _` (_-<
##│|_|_\\_,_|_||_| |_\_\_|_|_\__,_/__/
##╰────────────────────────────────────
##[/codeblock]Checks for the launch menu. Each row is one [enum CaseSession.Launch].
class RunKinds extends EditorProperty:

	const CaseSession = preload("uid://blrcpfnrs606p")

	# One check per launch row.
	var _checks:Array[CheckBox] = []
	# Launch id for the check at the same index.
	var _ids:Array[int] = []


	func _on_toggled( _on:bool ) -> void:
		var mask:int = 0
		for index:int in _checks.size():
			if not _checks[ index ].button_pressed:
				continue

			mask |= 1 << _ids[ index ]
		emit_changed( &"enabled_run_kinds", mask )


	func _init() -> void:
		var box:VBoxContainer = VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for id:int in CaseSession.Launch.values():
			var check:CheckBox = CheckBox.new()
			check.text = CaseSession.launch_defs[ id ].name
			check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var err:int = check.toggled.connect( _on_toggled )
			if err != OK:
				push_error( "opts_inspector.RunKinds: toggle connect failed (%s)" % error_string( err ) )
			box.add_child( check )
			_checks.append( check )
			_ids.append( id )
		add_child( box )


	func _update_property() -> void:
		var opts:TR_Opts = get_edited_object() as TR_Opts
		if opts == null:
			return

		for index:int in _checks.size():
			_checks[ index ].set_pressed_no_signal( opts.has_run_kind( _ids[ index ] ) )


##[codeblock lang=text]
##│ _  _          _     ___               _
##│| || |___  ___| |__ | _ \__ _ _ _  ___| |
##│| __ / _ \/ _ \ / / |  _/ _` | ' \/ -_) |
##│|_||_\___/\___/_\_\ |_| \__,_|_||_\___|_|
##╰───────────────────────────────────────────
##[/codeblock]One hook's options. The heading stays when the body is folded.
class HookPanel extends FoldableContainer:
	var _path:String = ""


	func _is_on() -> bool:
		var opts:TR_Opts = TR_Opts.shared()
		if opts == null:
			return true

		var flags:Dictionary[String, bool] = opts.enabled_hooks
		if flags.has( _path ):
			return flags[ _path ]
		return true


	func _on_toggled( on:bool ) -> void:
		var opts:TR_Opts = TR_Opts.shared()
		if opts == null:
			return

		var flags:Dictionary[String, bool] = opts.enabled_hooks
		flags[ _path ] = on
		opts.enabled_hooks = flags


	func _init( script_path:String, cfg:TR_HookOpts ) -> void:
		_path = script_path
		title = script_path.get_file().get_basename()
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box:CheckBox = CheckBox.new()
		box.text = ""
		box.tooltip_text = "Enable this hook"
		box.focus_mode = Control.FOCUS_NONE
		box.mouse_filter = Control.MOUSE_FILTER_STOP
		box.button_pressed = _is_on()
		var err:int = box.toggled.connect( _on_toggled )
		if err != OK:
			push_error( "HookPanel: toggle connect failed (%s)" % error_string( err ) )
		add_title_bar_control( box )
		if cfg == null:
			var missing:Label = Label.new()
			missing.text = "This hook has no options."
			add_child( missing )
			return

		var inspector:EditorInspector = EditorInspector.new()
		inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inspector.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_MAXIMIZE_FIRST
		inspector.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child( inspector )
		inspector.edit( cfg )


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _can_handle( object:Object ) -> bool:
	return object is TR_Opts or object is TR_HookOpts


func _parse_begin( object:Object ) -> void:
	if not object is TR_Opts:
		return
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.text = "This resource is the shared Test Runner options. The dock and the case menu read it. Each hook under Hook Opts opens that hook's options."
	add_custom_control( hint )


func _parse_property(
		_object:Object,
		_type:Variant.Type,
		prop:String,
		_hint_type:PropertyHint,
		_hint_string:String,
		_usage:int,
		_wide:bool,
	) -> bool:
	if _object is TR_Opts and prop == "logging_level":
		add_property_editor( "logging_level", LevelEditor.new() )
		return true
	if _object is TR_Opts and prop == "autoscroll":
		add_property_editor( "autoscroll", DockCheck.new( &"autoscroll", "Autoscroll" ) )
		return true
	if _object is TR_Opts and prop == "inspector":
		add_property_editor( "inspector", DockCheck.new( &"inspector", "Inspector" ) )
		return true
	if _object is TR_Opts and prop == "enabled_run_kinds":
		add_property_editor( "enabled_run_kinds", RunKinds.new() )
		return true
	# The fold header is the control. The property stays in the list for Project Settings.
	if _object is TR_Opts and prop == "enabled_hooks":
		return true
	if _object is TR_Opts and prop == "hook_opts":
		for path:String in _HookCatalog.paths():
			var cfg:TR_HookOpts = _HookCatalog.configuration_for( path )
			add_custom_control( HookPanel.new( path, cfg ) )
		return true
	if _object is TR_HookOpts:
		var opts:TR_HookOpts = _object
		var editor_v:Variant = opts.call( &"property_editor", prop )
		if not editor_v is EditorProperty:
			return false
		var editor:EditorProperty = editor_v
		add_property_editor( prop, editor )
		return true
	return false
