@echo off
rem testlearn build script (reproducible). ASCII only - cmd chokes on UTF-8 CJK comments.
rem Builds tools\testlearn.exe with plain fpc: console program, but it links LCL +
rem turbopower_ipro because uLearnForm (the unit under test) needs Forms / IpHtml.
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0learnobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -vw -vn -Fu"%HERE%..\units" -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -FE"%OUTP%" "%HERE%testlearn.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testlearn.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
