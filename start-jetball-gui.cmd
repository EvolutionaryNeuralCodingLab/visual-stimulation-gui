@echo off
setlocal
set "JETBALL_PROJECT_DIR=%~dp0"
set "JETBALL_MATLAB_EXE=%ProgramFiles%\MATLAB\R2022a\bin\matlab.exe"
if not exist "%JETBALL_MATLAB_EXE%" (
    echo MATLAB R2022a was not found at "%JETBALL_MATLAB_EXE%".
    echo Open MATLAB R2022a, select this project folder, and run startjetballgui.
    pause
    exit /b 1
)
start "" "%JETBALL_MATLAB_EXE%" -sd "%JETBALL_PROJECT_DIR%." -r "startjetballgui"
