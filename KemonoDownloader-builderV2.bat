@echo off
setlocal enabledelayedexpansion

REM Ensure consistent UTF-8 output
chcp 65001 >nul

title KemonoDownloader Builder

set "SCRIPT_DIR=%~dp0"
set "REPO_URL=https://github.com/VoxDroid/KemonoDownloader.git"
set "REPO_NAME=KemonoDownloader"
set "ENTRY_SCRIPT=src\kemonodownloader\app.py"

echo ========================================
echo  KemonoDownloader Builder
echo ========================================
echo  Script version: 2.0
echo ========================================
echo.

REM ============================================================
REM 1. Locate the project (or clone it)
REM ============================================================

REM Try 1: batch file sits alongside a "KemonoDownloader" folder
set "PROJECT_DIR="
if exist "%SCRIPT_DIR%%REPO_NAME%\pyproject.toml" if exist "%SCRIPT_DIR%%REPO_NAME%\%ENTRY_SCRIPT%" set "PROJECT_DIR=%SCRIPT_DIR%%REPO_NAME%"

REM Try 2: batch file sits inside the project itself
if not defined PROJECT_DIR if exist "%SCRIPT_DIR%pyproject.toml" if exist "%SCRIPT_DIR%%ENTRY_SCRIPT%" set "PROJECT_DIR=%SCRIPT_DIR%"

if defined PROJECT_DIR goto :project_ready

REM --- Folder exists but is not a usable checkout: never delete it automatically ---
if exist "%SCRIPT_DIR%%REPO_NAME%" goto :broken_tree

REM --- Folder is completely absent: clone it ---
echo Project folder not found. Cloning source...
echo   Repository: %REPO_URL%
echo   Target:     "%SCRIPT_DIR%%REPO_NAME%"
echo.

where git >nul 2>&1
if errorlevel 1 (
    echo ERROR: Git is not installed or not in PATH.
    echo Install Git from https://git-scm.com/download/win and run this script again.
    goto :fail
)

git clone "%REPO_URL%" "%SCRIPT_DIR%%REPO_NAME%"
if errorlevel 1 (
    echo.
    echo ERROR: Failed to clone the repository.
    echo Check your internet connection and Git configuration, then try again.
    goto :fail
)

if not exist "%SCRIPT_DIR%%REPO_NAME%\pyproject.toml" (
    echo ERROR: Clone finished but pyproject.toml is missing from:
    echo   "%SCRIPT_DIR%%REPO_NAME%"
    goto :fail
)
if not exist "%SCRIPT_DIR%%REPO_NAME%\%ENTRY_SCRIPT%" (
    echo ERROR: Clone finished but the entry script is missing from:
    echo   "%SCRIPT_DIR%%REPO_NAME%\%ENTRY_SCRIPT%"
    goto :fail
)

set "PROJECT_DIR=%SCRIPT_DIR%%REPO_NAME%"
echo.
echo Source cloned successfully.
echo.

:project_ready

REM Strip the trailing backslash "%~dp0" adds, so derived paths stay clean
if "!PROJECT_DIR:~-1!"=="\" set "PROJECT_DIR=!PROJECT_DIR:~0,-1!"

set "VENV_DIR=!PROJECT_DIR!\.venv"
set "BUILD_DIR=!PROJECT_DIR!\build"
set "BRIEFCASE_TREE=!BUILD_DIR!\kemonodownloader\windows\app"
set "PI_BUILD_DIR=!BUILD_DIR!\pyinstaller"
set "OUTPUT_DIR=!PROJECT_DIR!\dist"

echo Project directory verified:
echo   "!PROJECT_DIR!"
if /i "!PROJECT_DIR!"=="!SCRIPT_DIR:~0,-1!" echo   (batch file is inside the project)
echo.

REM ============================================================
REM 2. Python and virtual environment
REM ============================================================

echo Checking Python...
python --version >nul 2>&1
if errorlevel 1 (
    echo ERROR: Python is not installed or not in PATH.
    echo Install Python 3.9 or newer from https://www.python.org/downloads/
    echo and make sure "Add Python to PATH" is selected.
    goto :fail
)

python -c "import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Python 3.9 or newer is required.
    python --version
    goto :fail
)
for /f "delims=" %%v in ('python --version 2^>^&1') do echo   Found %%v
echo.

if not exist "!VENV_DIR!\Scripts\python.exe" (
    echo Creating virtual environment...
    echo   "!VENV_DIR!"
    python -m venv "!VENV_DIR!"
    if errorlevel 1 (
        echo ERROR: Failed to create the virtual environment.
        goto :fail
    )
) else (
    echo Virtual environment found:
    echo   "!VENV_DIR!"
)
echo.

echo Activating virtual environment...
call "!VENV_DIR!\Scripts\activate.bat"
if errorlevel 1 (
    echo ERROR: Failed to activate the virtual environment.
    goto :fail
)
echo.

REM ============================================================
REM 3. Dependencies (requirements.txt brings briefcase) + PyInstaller
REM ============================================================

if not exist "!PROJECT_DIR!\requirements.txt" (
    echo ERROR: requirements.txt was not found in:
    echo   "!PROJECT_DIR!"
    goto :fail
)

echo Installing dependencies from requirements.txt...
echo.
python -m pip install --upgrade pip
if errorlevel 1 echo WARNING: Could not upgrade pip; continuing with the installed version.
echo.

python -m pip install -r "!PROJECT_DIR!\requirements.txt"
if errorlevel 1 (
    echo.
    echo ERROR: Failed to install requirements.txt
    goto :fail
)
echo.
echo Dependencies installed.
echo.

python -m PyInstaller --version >nul 2>&1
if errorlevel 1 (
    echo Installing PyInstaller...
    python -m pip install pyinstaller
    if errorlevel 1 (
        echo ERROR: Failed to install PyInstaller
        goto :fail
    )
)
echo PyInstaller ready.
echo.

REM ============================================================
REM 4. Briefcase build (required: generates the "build" tree)
REM ============================================================

echo Running "briefcase build"...
echo   Output tree: "!BRIEFCASE_TREE!"
echo.
pushd "!PROJECT_DIR!"
python -m briefcase build
set "BRIEFCASE_RESULT=!errorlevel!"
popd

if not "!BRIEFCASE_RESULT!"=="0" (
    echo.
    echo ERROR: "briefcase build" failed.
    echo The build directory it generates is required before PyInstaller runs.
    echo Fix the error above and run this script again.
    goto :fail
)

if not exist "!BRIEFCASE_TREE!\briefcase.toml" (
    echo.
    echo ERROR: "briefcase build" reported success but the build tree is missing:
    echo   "!BRIEFCASE_TREE!"
    goto :fail
)
echo.
echo Briefcase build complete.
echo.

REM ============================================================
REM 5. PyInstaller: portable single-file executable, no console
REM ============================================================

echo Building .exe with PyInstaller...
echo   Entry:  "!PROJECT_DIR!\!ENTRY_SCRIPT!"
echo   Icon:   "!PROJECT_DIR!\assets\icons\KemonoDownloader.ico"
echo   Output: "!OUTPUT_DIR!"
echo.
pushd "!PROJECT_DIR!"
python -m PyInstaller --onefile --windowed --noconfirm --clean ^
    --name KemonoDownloader ^
    --icon "!PROJECT_DIR!\assets\icons\KemonoDownloader.ico" ^
    --paths "!PROJECT_DIR!\src" ^
    --add-data "!PROJECT_DIR!\src\kemonodownloader\resources;resources" ^
    --collect-data qtawesome ^
    --collect-data fake_useragent ^
    --distpath "!OUTPUT_DIR!" ^
    --workpath "!PI_BUILD_DIR!" ^
    --specpath "!PI_BUILD_DIR!" ^
    "!PROJECT_DIR!\!ENTRY_SCRIPT!"
set "BUILD_RESULT=!errorlevel!"
popd

if not "!BUILD_RESULT!"=="0" (
    echo.
    echo ERROR: PyInstaller build failed.
    echo See the output above for details.
    goto :fail
)

if not exist "!OUTPUT_DIR!\KemonoDownloader.exe" (
    echo.
    echo ERROR: PyInstaller reported success but the executable was not found:
    echo   "!OUTPUT_DIR!\KemonoDownloader.exe"
    goto :fail
)

REM ============================================================
REM 6. Done
REM ============================================================

if defined VIRTUAL_ENV call "!VENV_DIR!\Scripts\deactivate.bat" >nul 2>&1

echo.
echo ========================================
echo  Build Complete!
echo ========================================
echo.
echo Executable:
echo   "!OUTPUT_DIR!\KemonoDownloader.exe"
for %%F in ("!OUTPUT_DIR!\KemonoDownloader.exe") do echo   Size: %%~zF bytes
echo.
pause
exit /b 0

REM ============================================================
REM Error labels
REM ============================================================

:broken_tree
echo ERROR: A folder exists here, but it is not a valid KemonoDownloader checkout:
echo   "%SCRIPT_DIR%%REPO_NAME%"
echo.
echo Delete that folder and run this script again to clone a fresh copy.
goto :fail

:fail
echo.
echo ========================================
echo  Build failed
echo ========================================
echo.
pause
exit /b 1
