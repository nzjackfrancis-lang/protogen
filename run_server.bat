@echo off
setlocal
set "GODOT=%~dp0.tools\Godot_v4.3-stable_win64.exe"
if not exist "%GODOT%" set "GODOT=%~dp0..\.tools\Godot_v4.3-stable_win64.exe"
if not exist "%GODOT%" set "GODOT=godot"
"%GODOT%" --headless --path "%~dp0." -- --server --port 9000
