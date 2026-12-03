@echo off
rem testpostpone_extra build script (reproducible, regression 57 checks). ASCII only.
rem Console program; smcollection/smnumcodec/smpriority only (no LCL).
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set HERE=%~dp0
set OUTP=%~dp0postponeextraobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -gl -vw -vn -Fu"%HERE%..\units" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testpostpone_extra.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testpostpone_extra.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
