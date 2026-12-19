@echo off
rem VRally3Recomp - doble clic para compilar (Windows / Linux / Android).
rem Tambien puedes arrastrar tu copia .gba encima de este archivo.
rem La pausa final evita que la ventana se cierre si algo falla,
rem para que puedas leer el error.
call "%~dp0scripts\build-all.cmd" %*
echo.
echo Proceso terminado. Revisa el resumen de arriba.
pause
