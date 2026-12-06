@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

echo.
echo   RuneCast - установка
echo   ====================
echo.

set "PYTHON="
py -3 --version >nul 2>nul && set "PYTHON=py -3"
if not defined PYTHON (
    python --version >nul 2>nul && set "PYTHON=python"
)
if not defined PYTHON (
    echo [ОШИБКА] Python не найден.
    echo.
    echo Установите Python 3.11 или новее с https://www.python.org/downloads/
    echo При установке отметьте "Add python.exe to PATH".
    echo.
    pause
    exit /b 1
)

if not exist ".venv\Scripts\python.exe" (
    echo Создаю виртуальное окружение...
    %PYTHON% -m venv .venv
    if errorlevel 1 goto :fail
)

echo Обновляю pip...
".venv\Scripts\python.exe" -m pip install --disable-pip-version-check --quiet --upgrade pip
if errorlevel 1 goto :fail

echo Устанавливаю зависимости (PySide6)...
".venv\Scripts\python.exe" -m pip install --disable-pip-version-check -r requirements.txt
if errorlevel 1 goto :fail

echo.
echo Готово. Запускаю RuneCast...
start "" "%~dp0.venv\Scripts\pythonw.exe" "%~dp0run.pyw"
echo.
echo Приложение свёрнуто в трей. Настройки: Win+R+D или меню трея.
echo Для автозапуска включите галочку в настройках.
echo.
timeout /t 4 >nul
exit /b 0

:fail
echo.
echo [ОШИБКА] Установка не удалась. Проверьте интернет и попробуйте снова.
pause
exit /b 1
