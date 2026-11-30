@echo off
rem Headless end-to-end test of the editor (build, extrude, paint, save, reload, export).
if "%GODOT%"=="" set GODOT=godot
%GODOT% --headless --path "%~dp0." --script res://tests/run_tests.gd
