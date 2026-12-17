@echo off
chcp 65001 >nul
echo Создание правил брандмауэра Windows для FBANK (только частная сеть)...
netsh advfirewall firewall delete rule name="FBANK API TCP 8000" >nul 2>nul
netsh advfirewall firewall delete rule name="FBANK LAN discovery UDP 37020" >nul 2>nul
netsh advfirewall firewall add rule name="FBANK API TCP 8000" dir=in action=allow protocol=TCP localport=8000 profile=private
if errorlevel 1 goto :fail
netsh advfirewall firewall add rule name="FBANK LAN discovery UDP 37020" dir=in action=allow protocol=UDP localport=37020 profile=private
if errorlevel 1 goto :fail
echo.
echo Готово. Правила добавлены только для частных сетей.
echo Убедитесь, что текущая Wi-Fi сеть Windows отмечена как Частная.
pause
exit /b 0
:fail
echo.
echo Не удалось добавить правила. Запустите этот файл правой кнопкой - Запуск от имени администратора.
pause
exit /b 1
