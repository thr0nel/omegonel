@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    echo Сначала запустите install.bat
    pause
    exit /b 1
)

call ".venv\Scripts\activate.bat"
python -m pip install --disable-pip-version-check --quiet pyinstaller
if errorlevel 1 goto :fail

if not exist "assets\icon.ico" (
    echo [ВНИМАНИЕ] assets\icon.ico не найден, собираю без иконки.
    pyinstaller --noconfirm --clean --onefile --noconsole --name RuneCast ^
        --add-data "assets;assets" run.pyw
) else (
    pyinstaller --noconfirm --clean --onefile --noconsole --name RuneCast ^
        --icon "assets\icon.ico" --add-data "assets;assets" run.pyw
)
if errorlevel 1 goto :fail

echo.
echo Готово: dist\RuneCast.exe
echo Его можно перенести в другое место; конфиг хранится в %%APPDATA%%\RuneCast.
pause
exit /b 0

:fail
echo.
echo [ОШИБКА] Сборка не удалась.
pause
exit /b 1
