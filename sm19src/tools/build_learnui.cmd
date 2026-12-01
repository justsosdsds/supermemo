@echo off
rem learnui build script (reproducible). ASCII only.
rem Builds tools\learnobj\learnui.exe: the Learn form as a standalone window.
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0learnobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -vw -vn -Fu"%HERE%..\units" -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -FE"%OUTP%" "%HERE%learnui.lpr"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\learnui.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
