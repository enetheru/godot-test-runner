extends SceneTree

## Prints the feature tags a run variant stores, then quits.
## Another binary is started with [code]-s[/code] on this script.


func _init() -> void:
	var tags:PackedStringArray = PackedStringArray()
	if OS.has_feature( "editor" ):
		var _editor:bool = tags.append( "editor" )
	if OS.has_feature( "debug" ):
		var _debug:bool = tags.append( "debug" )
	if OS.has_feature( "template_release" ) or OS.has_feature( "release" ):
		var _release:bool = tags.append( "release" )
	print( "TR_VARIANT_FEATURES %s" % ",".join( tags ) )
	quit()
