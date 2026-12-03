@echo off
rem testpostpone build script (reproducible, regression 72 checks). ASCII only.
rem Console program linking LCL + turbopower_ipro (uPostponeDlg/uSpreadPrioritiesDlg).
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0postponeobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -gl -vw -vn -Fu"%HERE%.." -Fu"%HERE%..\units" -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testpostpone.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testpostpone.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
