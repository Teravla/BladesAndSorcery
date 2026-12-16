@echo off
setlocal
set "EDITOR=%~dp0.tools\Godot_v4.5.1-stable_win64.exe"
if exist "%EDITOR%" (
    start "" "%EDITOR%" --editor --path "%~dp0."
    exit /b 0
)
where godot.exe >nul 2>nul
if errorlevel 1 (
    echo Ouvrez project.godot dans Godot 4.5.1 ou installez Godot dans le PATH.
    pause
    exit /b 1
)
start "" godot.exe --editor --path "%~dp0."
