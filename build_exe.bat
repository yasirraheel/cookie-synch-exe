@echo off
python -m pip install browser-cookie3 requests pyinstaller
python -m PyInstaller --onefile --windowed --name CookieSync main.py
echo.
echo EXE ban gayi hai: dist\CookieSync.exe
pause
