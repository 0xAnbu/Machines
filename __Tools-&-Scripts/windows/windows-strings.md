POWERSHELL
```powershell
$ex = @("package.json", "*.db")
Get-ChildItem ".\" -ErrorAction SilentlyContinue -Recurse -File -Include $ex
------
$ex = @("*.ini", "*.xml", "*.bat", "*.kdbx"); $w = "(password|root|admin)";
Get-ChildItem ".\" -ErrorAction SilentlyContinue -Recurse -File -Include $ex | Where-Object { $_.FullName -notmatch '\\(node_modules|\.git|Windows)\\' } | Select-String $w

Get-ChildItem -ErrorAction SilentlyContinue -Recurse -File -Include $ex | Select-String "password" | Select-Object -ExpandProperty Path -Unique

Get-ChildItem -ErrorAction SilentlyContinue -Recurse -File -Include $ex | Select-String $w
```

CMD
```sh
set "ex=package.json *.db"
for /r .\ %F in (%ex%) do @echo "%F"

set "ex=*.ini *.xml *.bat *.kdbx" && set "w=password"

for /r .\ %F in (*.ini *.xml *.bat) do @(
    echo "%~fF" | findstr /i /c:"\node_modules\" /c:"\Windows\" /c:"\.git\" >nul
    if errorlevel 1 findstr /i /n /c:"root" "%F" 2>nul
)

for /r %F in (*.ini *.xml *.bat) do @findstr /i /m "password" "%F" 2>nul

for /r %F in (%ex%) do @findstr /i /n /c:"%w%" "%F" 2>nul
```
