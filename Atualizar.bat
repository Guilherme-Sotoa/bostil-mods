@echo off
setlocal
title Atualizador do Bostil
set "URL=https://raw.githubusercontent.com/Guilherme-Sotoa/bostil-mods/main/atualizar.ps1"
set "TMPPS=%TEMP%\bostil-atualizar.ps1"
set "USAR=%TMPPS%"

if exist "%TMPPS%" del "%TMPPS%" >nul 2>&1
echo Baixando a versao mais nova do atualizador...
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $ProgressPreference='SilentlyContinue'; Invoke-WebRequest -UseBasicParsing -Uri '%URL%' -OutFile '%TMPPS%' -ErrorAction Stop; exit 0 } catch { exit 1 }"
if errorlevel 1 goto local
if not exist "%TMPPS%" goto local
goto rodar

:local
set "USAR=%~dp0atualizar.ps1"
if exist "%USAR%" (
  echo Nao deu para baixar. Usando a copia que esta ao lado deste arquivo.
) else (
  echo Nao consegui baixar o atualizador e nao ha copia local. Veja a internet e tente de novo.
  goto fim
)

:rodar
powershell -NoProfile -ExecutionPolicy Bypass -File "%USAR%" %*

:fim
echo.
pause
