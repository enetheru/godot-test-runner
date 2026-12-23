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

const PlayVariant = preload("uid://cyi5moua4b0el")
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
##│ ___ _           __   __        _         _
##│| _ \ |__ _ _  _ \ \ / /_ _ _ _(_)__ _ _ _| |_ ___
##│|  _/ / _` | || | \ V / _` | '_| / _` | ' \  _(_-<
##│|_| |_\__,_|\_, |  \_/\__,_|_| |_\__,_|_||_\__/__/
##╰────────────|__/───────────────────────────────────
##[/codeblock]One fold per run. The header holds the enable check. An added row also has the bin. The current editor rows stay first.
class PlayVariants extends VBoxContainer:

	var _list:VBoxContainer
	var _writing:bool = false
	# Variant instance id to the title callback, so a rebuild does not stack connections.
	var _row_listen:Dictionary = {}
	# Variant instance id to the executable that was already probed.
	var _seen_exe:Dictionary = {}


	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box:VBoxContainer = VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_list = VBoxContainer.new()
		_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child( _list )
		var add:Button = Button.new()
		add.text = "Add Play Variant"
		add.theme_type_variation = &"InspectorActionButton"
		add.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var editor_theme:Theme = EditorInterface.get_editor_theme()
		if editor_theme != null:
			add.icon = editor_theme.get_icon( &"Add", &"EditorIcons" )
		var add_err:int = add.pressed.connect( _on_add )
		if add_err != OK:
			push_error( "opts_inspector.PlayVariants: add connect failed (%s)" % error_string( add_err ) )
		box.add_child( add )
		add_child( box )
		var opts:TR_Opts = TR_Opts.shared()
		if opts != null and not opts.changed.is_connected( _on_opts_changed ):
			var changed_err:int = opts.changed.connect( _on_opts_changed )
			if changed_err != OK:
				push_error( "opts_inspector.PlayVariants: changed connect failed (%s)" % error_string( changed_err ) )
		_rebuild()


	func _on_opts_changed() -> void:
		if _writing:
			return
		_rebuild()


	func _opts() -> TR_Opts:
		return TR_Opts.shared()


	func _rebuild() -> void:
		for child:Node in _list.get_children():
			_list.remove_child( child )
			child.queue_free()
		var opts:TR_Opts = _opts()
		if opts == null:
			return

		opts.ensure_play_variants()
		for variant:PlayVariant in opts.play_variants:
			if variant == null:
				continue
			if not variant.read_only and variant.exe != "" and not variant.features_read:
				_seen_exe[ variant.get_instance_id() ] = variant.exe
				variant.read_executable()
			_list.add_child( _row( variant ) )


	func _row( variant:PlayVariant ) -> FoldableContainer:
		var fold:FoldableContainer = FoldableContainer.new()
		fold.title = _variant_title( variant )
		fold.folded = true
		fold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var enable:CheckBox = CheckBox.new()
		enable.tooltip_text = "Enable this run"
		enable.focus_mode = Control.FOCUS_NONE
		enable.mouse_filter = Control.MOUSE_FILTER_STOP
		enable.set_pressed_no_signal( _is_enabled( variant ) )
		var enable_err:int = enable.toggled.connect( _on_enabled.bind( variant ) )
		if enable_err != OK:
			push_error( "opts_inspector.PlayVariants: enable connect failed (%s)" % error_string( enable_err ) )
		fold.add_title_bar_control( enable )
		if not variant.read_only:
			var remove:Button = Button.new()
			remove.tooltip_text = "Remove this variant"
			remove.focus_mode = Control.FOCUS_NONE
			remove.mouse_filter = Control.MOUSE_FILTER_STOP
			remove.flat = true
			var editor_theme:Theme = EditorInterface.get_editor_theme()
			if editor_theme != null:
				remove.icon = editor_theme.get_icon( &"Remove", &"EditorIcons" )
			# The fold is freed after this click. Defer so the button is not freed mid-signal.
			var remove_err:int = remove.pressed.connect( _on_remove.bind( variant ), CONNECT_DEFERRED )
			if remove_err != OK:
				push_error( "opts_inspector.PlayVariants: remove connect failed (%s)" % error_string( remove_err ) )
			fold.add_title_bar_control( remove )
		var inspector:EditorInspector = EditorInspector.new()
		inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inspector.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_MAXIMIZE_FIRST
		inspector.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		fold.add_child( inspector )
		inspector.edit( variant )
		_listen_row( variant, fold )
		return fold


	func _listen_row( variant:PlayVariant, fold:FoldableContainer ) -> void:
		var key:int = variant.get_instance_id()
		if _row_listen.has( key ):
			var previous:Callable = _row_listen[ key ]
			if variant.changed.is_connected( previous ):
				variant.changed.disconnect( previous )
		var cb:Callable = _on_row_changed.bind( variant, fold )
		var row_err:int = variant.changed.connect( cb )
		if row_err != OK:
			push_error( "opts_inspector.PlayVariants: row connect failed (%s)" % error_string( row_err ) )
			return
		_row_listen[ key ] = cb


	func _on_row_changed( variant:PlayVariant, fold:FoldableContainer ) -> void:
		if not is_instance_valid( variant ):
			return
		var row_id:int = variant.get_instance_id()
		if not is_instance_valid( fold ):
			if _row_listen.has( row_id ):
				var previous:Callable = _row_listen[ row_id ]
				if variant.changed.is_connected( previous ):
					variant.changed.disconnect( previous )
				var _erased:bool = _row_listen.erase( row_id )
			return
		fold.title = _variant_title( variant )
		if not variant.read_only and variant.exe != "" and str( _seen_exe.get( row_id, "" ) ) != variant.exe:
			_seen_exe[ row_id ] = variant.exe
			variant.read_executable()
		var opts:TR_Opts = _opts()
		if opts != null:
			opts.assign_play_variants()


	func _variant_title( variant:PlayVariant ) -> String:
		if variant.label != "":
			return variant.label
		if variant.resource_name != "":
			return variant.resource_name
		return "Play"


	func _is_enabled( variant:PlayVariant ) -> bool:
		var opts:TR_Opts = _opts()
		if opts == null:
			return false
		return opts.has_run_kind( variant.launch_id )


	func _on_enabled( on:bool, variant:PlayVariant ) -> void:
		if _writing or variant == null:
			return
		var opts:TR_Opts = _opts()
		if opts == null:
			return
		_writing = true
		opts.set_run_enabled( variant.launch_id, on )
		_writing = false


	func _on_add() -> void:
		var opts:TR_Opts = _opts()
		if opts == null:
			return
		_writing = true
		var rows:Array[PlayVariant] = []
		for item:PlayVariant in opts.play_variants:
			rows.append( item )
		var extra:PlayVariant = PlayVariant.new()
		extra.label = "Play"
		extra.host = PlayVariant.HostMode.PLAY
		rows.append( extra )
		opts.play_variants = rows
		_writing = false
		_rebuild()


	func _on_remove( variant:PlayVariant ) -> void:
		if variant != null and variant.read_only:
			return
		var opts:TR_Opts = _opts()
		if opts == null or variant == null:
			return
		_writing = true
		var rows:Array[PlayVariant] = []
		for item:PlayVariant in opts.play_variants:
			if item == variant:
				continue
			rows.append( item )
		opts.play_variants = rows
		_writing = false
		_rebuild.call_deferred()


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
		folded = true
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


func                        ________OVERRIDES________              ()->void:pass

func _can_handle( object:Object ) -> bool:
	return object is TR_Opts or object is TR_HookOpts or object is PlayVariant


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
	# Storage and the profile dictionary. Each variant fold has the check.
	if _object is TR_Opts and ( prop == "enabled_run_kinds" or prop == "enabled_runs" ):
		return true
	if _object is TR_Opts and prop == "play_variants":
		add_custom_control( PlayVariants.new() )
		return true
	# The fold header is the control. The property stays in the list for Project Settings.
	if _object is TR_Opts and prop == "enabled_hooks":
		return true
	if _object is TR_Opts and prop == "hook_opts":
		for path:String in _HookCatalog.paths():
			var cfg:TR_HookOpts = _HookCatalog.configuration_for( path )
			add_custom_control( HookPanel.new( path, cfg ) )
		return true
	if _object is PlayVariant:
		if prop == "launch_id" or prop == "read_only":
			return true
		var variant:PlayVariant = _object
		if prop == "features_read":
			return true
		if variant.read_only and prop == "exe":
			return true
		return false
	if _object is TR_HookOpts:
		var opts:TR_HookOpts = _object
		var editor_v:Variant = opts.call( &"property_editor", prop )
		if not editor_v is EditorProperty:
			return false
		var editor:EditorProperty = editor_v
		add_property_editor( prop, editor )
		return true
	return false
