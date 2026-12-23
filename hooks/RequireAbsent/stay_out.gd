@tool
extends TR_Hook

## Sample hook. [code]require.cfg[/code] names a class this engine does not have, so the scanner must not load this script.


## The options list must not run this sample.
func _accept() -> bool:
	return false


func _pre() -> Error:
	return OK


func _post() -> Error:
	return OK
