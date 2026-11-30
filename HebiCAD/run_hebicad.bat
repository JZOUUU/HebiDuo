@echo off
rem Launch HebiCAD. Optional argument: a model file (.glb .gltf .obj .fbx) to open.
if "%GODOT%"=="" set GODOT=godot
start "" %GODOT% --path "%~dp0." -- %*
