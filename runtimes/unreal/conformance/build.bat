@echo off
rem Builds the stand-alone conformance runner with MSVC (Visual Studio 2022 Build Tools or Community).
rem   build.bat            -> runtimes\unreal\conformance\out\conformance.exe
setlocal
set "VCVARS=C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" set "VCVARS=C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
call "%VCVARS%" >nul || exit /b 1
set CORE=%~dp0..\QuipQuest\Source\QuipQuestCore
if not exist "%~dp0out" mkdir "%~dp0out"
cl /nologo /std:c++17 /O2 /W4 /WX /EHsc /utf-8 /I"%CORE%" /Fo"%~dp0out\\" /Fe"%~dp0out\conformance.exe" ^
  "%CORE%\Value.cpp" "%CORE%\Geo.cpp" "%CORE%\Txt.cpp" "%CORE%\Project.cpp" "%CORE%\Core.cpp" "%CORE%\CoreInput.cpp" ^
  "%CORE%\CoreRules.cpp" "%CORE%\CoreExec.cpp" "%CORE%\TextParser.cpp" "%~dp0Conformance.cpp" "%~dp0main.cpp"
