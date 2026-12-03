@echo off
rem testworkflow build script (reproducible). ASCII only - cmd chokes on UTF-8 CJK comments.
rem Builds tools\workflowobj\testworkflow.exe with plain fpc: console program, but it
rem links LCL + turbopower_ipro because the workflow units need Forms / uLearnForm.
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0workflowobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -gl -vw -vn -Fu"%HERE%.." -Fu"%HERE%..\units" -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testworkflow.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testworkflow.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1

