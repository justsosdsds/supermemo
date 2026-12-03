@echo off
rem D-3 verification harness build script (ASCII only - cmd chokes on UTF-8 CJK).
rem Builds tools\testd3.exe with plain fpc against the prebuilt LCL + turbopower_ipro units.
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set LAZ=C:\lazarus
set HERE=%~dp0
set OUTP=%~dp0d3obj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -vw -vn -Fu"%HERE%..\units" -Fu"%HERE%.." -Fu"%LAZ%\components\turbopower_ipro\units\x86_64-win64\win32" -Fu"%LAZ%\lcl\units\x86_64-win64" -Fu"%LAZ%\lcl\units\x86_64-win64\win32" -Fu"%LAZ%\components\lazutils\lib\x86_64-win64" -FU"%OUTP%" -o"%HERE%testd3.exe" "%HERE%testd3.pas"
if errorlevel 1 goto fail
echo BUILD OK: %HERE%testd3.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
