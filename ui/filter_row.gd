@tool
extends HBoxContainer

##[codeblock lang=text]
##│ ___ _ _ _             ___
##│| __(_) | |_ ___ _ _  | _ \_____ __ __
##│| _|| | |  _/ -_) '_| |   / _ \ V  V /
##│|_| |_|_|\__\___|_|   |_|_\___/\_/\_/
##╰────────────────────────────────────────
##[/codeblock]The line edit emits the current filter text.


@onready var filter: LineEdit = $Filter

signal filter_changed( filter_text:String )


func _ready() -> void:
	if not filter.text_changed.is_connected( filter_changed.emit ):
		var err:int = filter.text_changed.connect( filter_changed.emit )
		if err != OK:
			push_error( "filter_row: text_changed connect failed (%s)" % error_string( err ) )
