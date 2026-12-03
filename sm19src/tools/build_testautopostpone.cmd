@echo off
rem testautopostpone build script (B3 reproducible build). ASCII only.
rem Console program; smcollection/smpriority/smfsrs/smautopostpone only (no LCL).
setlocal
set FPC=C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
set HERE=%~dp0
set OUTP=%~dp0fsrsapobj
if not exist "%OUTP%" mkdir "%OUTP%"
"%FPC%" -Mobjfpc -Sh -O1 -gl -vw -vn -Fu"%HERE%..\units" -FU"%OUTP%" -FE"%OUTP%" "%~dp0testautopostpone.pas"
if errorlevel 1 goto fail
echo BUILD OK: %OUTP%\testautopostpone.exe
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
