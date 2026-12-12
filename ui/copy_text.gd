extends RefCounted

## Selectable text for the run inspector.


static func make( text:String ) -> RichTextLabel:
	var body:RichTextLabel = RichTextLabel.new()
	body.text = text
	body.bbcode_enabled = false
	body.fit_content = true
	body.scroll_active = false
	body.selection_enabled = true
	body.context_menu_enabled = true
	body.shortcut_keys_enabled = true
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.focus_mode = Control.FOCUS_CLICK
	body.mouse_filter = Control.MOUSE_FILTER_STOP
	return body
