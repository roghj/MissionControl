@echo off
setlocal
rem Compila o Mission Control com suporte ao Xbox Series (BLE) usando o devkitPro instalado no PC.
rem Uso: duplo clique, ou  compilar.bat 23.5.0
cd /d "%~dp0"
title Compilar Mission Control BLE

set "DKP=%SystemDrive%\devkitPro"
if not exist "%DKP%\msys2\usr\bin\bash.exe" goto sem_devkitpro
if not exist "%DKP%\devkitA64\bin" goto sem_devkitpro

set "FW=%~1"
if not "%FW%"=="" goto compilar

echo.
echo  Para qual firmware do Switch?
echo.
echo    1 - 23.5.0  (Atmosphere 1.12.2)
echo    2 - 23.6.0  (Atmosphere 1.12.3)
echo.
choice /c 12 /n /m "Escolha 1 ou 2: "
if errorlevel 2 (set "FW=23.6.0") else (set "FW=23.5.0")

:compilar
echo.
echo Compilando para o firmware %FW%.
echo A primeira vez baixa as bibliotecas e demora. As proximas sao mais rapidas.
echo Arquivos temporarios: %SystemDrive%\mcble  (pode apagar quando quiser)
echo.
set "MSYSTEM=MSYS"
set "CHERE_INVOKING=1"
"%DKP%\msys2\usr\bin\bash.exe" -lc "tr -d '\r' < scripts/build.sh > /tmp/mcble.sh && bash /tmp/mcble.sh %FW%"
if errorlevel 1 goto falhou

echo.
echo OK! O zip esta na pasta "saida".
if "%~1"=="" explorer "saida"
if "%~1"=="" pause
exit /b 0

:sem_devkitpro
echo.
echo Nao encontrei o devkitPro com devkitA64 em %DKP%.
echo Instale por https://github.com/devkitPro/installer/releases marcando "Switch Development".
goto erro

:falhou
echo.
echo A compilacao falhou. Copie as ultimas linhas acima para ver o motivo.

:erro
if "%~1"=="" pause
exit /b 1
