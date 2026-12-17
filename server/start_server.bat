@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo === FBANK: запуск сервера ===
where py >nul 2>nul && (set PY=py -3) || (set PY=python)
if not exist ".venv\Scripts\python.exe" (
    echo Первый запуск: создаём окружение Python, это займёт пару минут...
    %PY% -m venv .venv || goto :nopython
)
call ".venv\Scripts\activate.bat"
python -m pip install --upgrade pip -q
pip install -r requirements.txt -q || goto :fail
python run.py
goto :end
:nopython
echo.
echo НЕ НАЙДЕН Python. Установите его с https://www.python.org/downloads/
echo и при установке поставьте галочку "Add python.exe to PATH".
goto :end
:fail
echo Не удалось установить зависимости. Проверьте интернет и запустите ещё раз.
:end
pause
