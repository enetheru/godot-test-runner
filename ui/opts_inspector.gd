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
## One plugin covers both. A hook resource opened on its own uses
## [method TR_HookOpts.property_editor]. The fold panel below the main
## options opens the same inspector for that resource, so a second plugin
## for the hook resource would parse it again.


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
		emit_changed( &"lvl", _Log.CEILINGS[ index ] )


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
		var idx:int = _Log.CEILINGS.find( opts.lvl )
		if idx < 0:
			idx = 0
		_option.set_block_signals( true )
		_option.select( idx )
		_option.set_block_signals( false )


##[codeblock lang=text]
##│ _  _          _     ___               _
##│| || |___  ___| |__ | _ \__ _ _ _  ___| |
##│| __ / _ \/ _ \ / / |  _/ _` | ' \/ -_) |
##│|_||_\___/\___/_\_\ |_| \__,_|_||_\___|_|
##╰───────────────────────────────────────────
##[/codeblock]One hook's options. The heading stays when the body is folded.
class HookPanel extends FoldableContainer:
	func _init( script_path:String, cfg:TR_HookOpts ) -> void:
		title = script_path.get_file().get_basename()
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if cfg == null:
			var missing := Label.new()
			missing.text = "This hook has no options."
			add_child( missing )
			return
		var inspector := EditorInspector.new()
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
	hint.text = "This resource is the shared Test Runner options. The dock and the case menu read it. Each hook's options are in a panel below."
	add_custom_control( hint )


func _parse_end( object:Object ) -> void:
	if not object is TR_Opts:
		return
	for path:String in TR_Opts.hook_paths():
		var cfg:TR_HookOpts = TR_Opts.configuration_for( path )
		add_custom_control( HookPanel.new( path, cfg ) )


func _parse_property(
		_object:Object,
		_type:Variant.Type,
		prop:String,
		_hint_type:PropertyHint,
		_hint_string:String,
		_usage:int,
		_wide:bool,
	) -> bool:
	if _object is TR_Opts and prop == "lvl":
		add_property_editor( "lvl", LevelEditor.new() )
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
