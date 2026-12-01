@echo off
rem testtopicrepeat build script (reproducible). ASCII only - cmd chokes on UTF-8 CJK comments.
rem Builds tools\topicrepeatobj\testtopicrepeat.exe with plain fpc: console program, but it
rem links LCL + turbopower_ipro because smelwindlearn needs Forms / uLearnForm / uElParamDlg.
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0topicrepeatobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -vw -vn -Fu"%HERE%..\units" -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testtopicrepeat.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testtopicrepeat.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
