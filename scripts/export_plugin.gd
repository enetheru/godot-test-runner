@tool
extends EditorExportPlugin
##[codeblock lang=text]
##│ ___                   _   ___ _           _
##│| __|_ ___ __  ___ _ _| |_| _ \ |_  _ __ _(_)_ _
##│| _|\ \ / '_ \/ _ \ '_|  _|  _/ | || / _` | | ' \
##│|___/_\_\ .__/\___/_|  \__|_| |_|\_,_\__, |_|_||_|
##╰────────|_|──────────────────────────|___/──────────
##[/codeblock]Skip paths listed in this addon's [code].exportignore[/code] during export.
##
## Description.
##[br][br]
## More detail…

## Patterns are [method String.match] globs relative to the addon, or path
## prefixes when they end with [code]/[/code]. They never apply outside this
## addon. [code]*[/code] skips the whole addon. This script and its
## [code].uid[/code] are always skipped.
##
## Scripts under [code]hooks/[/code] are not referenced by the player
## scene. They are found by a directory scan. Each [code].gd[/code] and
## [code]require.cfg[/code] in that tree is copied into the pack here,
## without this script naming them.

# ██████  ██████   ██████  ██████  ███████ ██████  ████████ ██ ███████ ███████ #
# ██   ██ ██   ██ ██    ██ ██   ██ ██      ██   ██    ██    ██ ██      ██      #
# ██████  ██████  ██    ██ ██████  █████   ██████     ██    ██ █████   ███████ #
# ██      ██   ██ ██    ██ ██      ██      ██   ██    ██    ██ ██           ██ #
# ██      ██   ██  ██████  ██      ███████ ██   ██    ██    ██ ███████ ███████ #
func                        ________PROPERTIES_______              ()->void:pass

# Globs from [code].exportignore[/code]. Cleared and loaded at each export begin.
var _ignore_patterns:Array[String] = []


#      ██████  ██    ██ ███████ ██████  ██████  ██ ██████  ███████ ███████     #
#     ██    ██ ██    ██ ██      ██   ██ ██   ██ ██ ██   ██ ██      ██          #
#     ██    ██ ██    ██ █████   ██████  ██████  ██ ██   ██ █████   ███████     #
#     ██    ██  ██  ██  ██      ██   ██ ██   ██ ██ ██   ██ ██           ██     #
#      ██████    ████   ███████ ██   ██ ██   ██ ██ ██████  ███████ ███████     #
func                        ________OVERRIDES________              ()->void:pass

func _get_name() -> String:
	# Must sort before the built-in "GDScript" exporter. It remaps .gd
	# files and stops the plugin loop, so a later skip() never runs.
	return "EnetheruTestRunnerExport"


func _export_begin(
			_features:PackedStringArray,
			_is_debug:bool,
			_path:String,
			_flags:int ) -> void:
	# Clear so re-exports do not accumulate patterns.
	_ignore_patterns.clear()
	_load_ignore_file()
	_add_hook_scripts()


func _export_file(
			path:String,
			_type:String,
			_features:PackedStringArray ) -> void:
	var root := _addon_root()
	if root.is_empty() or not path.begins_with(root):
		return
	var relative := path.trim_prefix(root)
	if relative == "scripts/export_plugin.gd" or relative == "scripts/export_plugin.gd.uid":
		skip()
		return
	for raw:String in _ignore_patterns:
		var pattern := raw
		if pattern.begins_with("./"):
			pattern = pattern.trim_prefix("./")
		if pattern.is_empty():
			continue
		var dir := pattern.trim_suffix("/")
		if relative.match(pattern) or relative == dir \
				or (not dir.is_empty() and relative.begins_with(dir + "/")):
			skip()
			return


#       ██ ███    ██ ████████ ███████ ██████  ███    ██  █████  ██             #
#       ██ ████   ██    ██    ██      ██   ██ ████   ██ ██   ██ ██             #
#       ██ ██ ██  ██    ██    █████   ██████  ██ ██  ██ ███████ ██             #
#       ██ ██  ██ ██    ██    ██      ██   ██ ██  ██ ██ ██   ██ ██             #
#       ██ ██   ████    ██    ███████ ██   ██ ██   ████ ██   ██ ███████        #
func                        ________INTERNAL_________              ()->void:pass

func _add_hook_scripts() -> void:
	# The player scene does not name these scripts. The folder is scanned at run time.
	var root:String = _addon_root()
	if root.is_empty():
		return

	var hooks:String = root.path_join( "hooks" ).simplify_path()
	_add_hook_dir( hooks )


func _add_hook_dir( folder:String ) -> void:
	var dir:DirAccess = DirAccess.open( folder )
	if dir == null:
		return

	for file_name:String in dir.get_files():
		if not file_name.ends_with( ".gd" ) and file_name != "require.cfg":
			continue

		var path:String = folder.path_join( file_name )
		var bytes:PackedByteArray = FileAccess.get_file_as_bytes( path )
		if bytes.is_empty():
			continue

		add_file( path, bytes, false )

	for folder_name:String in dir.get_directories():
		if folder_name.is_empty() or folder_name.begins_with( "." ):
			continue
		_add_hook_dir( folder.path_join( folder_name ) )



func _addon_root() -> String:
	# resource_path is empty while this script's member initializers run.
	var script:Script = get_script()
	if script == null:
		return ""
	var base := script.resource_path.get_base_dir()
	if base.is_empty():
		return ""

	# This script sits in scripts/. The ignore file is on the addon.
	var addon:String = base.get_base_dir()
	if addon.is_empty() or addon == base:
		return ""
	return addon + "/"


func _load_ignore_file() -> void:
	var root := _addon_root()
	if root.is_empty():
		push_warning("TestRunnerExportPlugin._load_ignore_file:",
			" addon root is empty")
		return
	var path:String = root + ".exportignore"
	if not FileAccess.file_exists(path):
		return
	var file:FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("TestRunnerExportPlugin._load_ignore_file:",
			" failed to open %s" % path)
		return
	while not file.eof_reached():
		var line:String = file.get_line().strip_edges()
		if line and not line.begins_with("#"):
			_ignore_patterns.append(line)
