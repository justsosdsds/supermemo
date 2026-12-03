@echo off
rem testoutstanding build script (P8 reproducible build). ASCII only.
rem Console program; no LCL needed (smcollection/smpriority/smoutstanding only).
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set HERE=%~dp0
set OUTP=%~dp0outstandingobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -gl -vw -vn -Fu"%HERE%..\units" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testoutstanding.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testoutstanding.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
