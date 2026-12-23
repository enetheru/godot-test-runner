# Test Runner

This panel runs the case scripts under each cases folder. That list is cases_dirs in the project settings.

## Play

The button reads Play while the list is idle. It starts every run checked in the launch menu, one run after another. That menu's button shows how many runs are checked. An empty selection uses every row still on screen. A selection uses those rows.

EditorScript runs those rows in this editor, one script at a time, and writes each result into the list. During that walk the button reads Cancel. The script already running finishes, and Cancel drops the later scripts. Once pressed, the button reads Cancelling and stays inactive until the walk ends, then it reads Play again.

Play and Headless share one executable across the cases in that run. A play launch of that executable is headless unless a case sets NEEDS_WINDOW. That case opens a window and stays out of a headless launch. Each case still runs its own hooks, then its setup, body, and cleanup. A case joins the launch already opened for the executable it can share, including when another case sits between them in the list. A case that sets OWN_PROCESS starts a fresh executable, and the next launch waits until that executable quits. A folder stays in the executable that opened it. Cancel stops the executable that is running and leaves later launches unstarted. Each of those runs adds a card on the right. The card names the run and the case title. An empty title uses the script path without its extension. The list keeps the file name. The header opens to the script path and the description. A hook may add a control under the log. A failed check is an error line, location then message, in the error color. Checked runs start one after another. Outside the editor, the same button starts the editor walk directly.

## Reload Tests

Scans the folders again and rebuilds the list.

## Hooks

Checked hooks run with each case. The menu stays open while the checks change. The button shows how many hooks are checked. Unchecked hooks stay off until they are checked again. A case can still name a hook of its own.

## Filter

Matches row names, and it ignores case. A word matches anywhere in the name. `*` matches any stretch of text, and `?` matches one character. A matching folder name shows that folder's rows. The launch menu also filters the list: a row stays when one checked run can start it. Test scripts stay while EditorScript is checked. Case scripts stay for EditorScript and for Play. A case that needs a scene tree, or a window, stays off the list when Headless is the only checked run. Run uses the rows still on screen.

## Level

Each run adds its own card, and earlier cards stay in the list. The status word is the card title, colored from the result theme, with the script name beside it. The log is the run report in the Inspector. Autoinspect, next to Autoscroll, opens that report when a run starts. ERROR and WARNING labels in that log take their colors from the result theme. A failure line is a link to that script. A failure's log is the reason that case failed. A pass includes its log when the level includes Info. The Status column and each run cell show the result word: OK, FAILED, WARNING, TIMEOUT, CANCELLED, or REFUSED. A failure in another phase leads with that phase, such as SETUP FAILED or CLEANUP FAILED. A run still in progress reads INPROGRESS on the row, and the cell keeps that kind's icon. Each checked run is an icon in the column title. An unchecked run leaves that column out. A green check or a red cross is that kind's result. Clicking a cell that has not run starts that run. Clicking a finished cell opens that run in the Inspector. Clicking a cell that is still running cancels it. The replay button beside a launch name shows a cross while that run is still going, and clicking it cancels the open job. The status beside that name is this launch's result. A strategy adds a button for each child, and that child's name is the heading above the button. A case shows that status alone. A kind the row cannot run shows a minus, and its tooltip says that run is not available for this test. A script without `@tool` shows that minus in the EditorScript column. Opening the editor shows the cases that were on the list, each launch at its latest run. A command-server run uses that same list.

## Clear Results

Clears the result boxes and the row status, and forgets them for the next time the editor opens. The json and log files stay.

## Options

Opens the options resource in the Inspector. The log menu on the test header sets the ceiling, from Silent through Trace, and this resource lists the same ceilings. Run logs and the live log go in `output`. That folder starts as `user://test_runner_results`. A run's json and log are named by `output_file_pattern`. The default `{dir}/{name}/{runner}/{time}` follows the script folders, then the runner, then the time. `{flat}` is that path with dashes instead of folders. Each hook under Hook Opts opens that hook's options.

## Rows

The button on a row runs that script. A click on a script name selects that file in the FileSystem dock. A double-click on a case or a strategy opens that script in the script editor.

A right-click on a script, or on a folder, opens the Run As menu. EditorScript runs the scripts under that row. Play and Headless still launch the case scripts. A right-click on a scene file in the FileSystem dock opens Play Scene In. Each play variant starts that scene with `--scene`. `(Current Editor) EditorScript`, `(Current Editor) Play`, and `(Current Editor) ScriptHost` stay at the front of the run list. Any other row can be removed, including `play_debug` and `play_release`. Those binaries accept the flag because they were built with path overrides.
