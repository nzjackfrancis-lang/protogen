@echo off
setlocal
set "GODOT=%~dp0.tools\Godot_v4.3-stable_win64.exe"
if not exist "%GODOT%" set "GODOT=%~dp0..\.tools\Godot_v4.3-stable_win64.exe"
if not exist "%GODOT%" set "GODOT=godot"
"%GODOT%" --path "%~dp0." -- --join 127.0.0.1 --port 9000
