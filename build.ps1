# Builds build\earlyoom.exe and tests it. With -Install, puts it in ~\.local\bin and keeps it running from every logon.
#   build.ps1 -Install -Options '--only cargo,node,\target\ --avoid \my-agent\'
#   build.ps1 -Uninstall
# The compiler goes to ~\.cache\blood, pinned by version and checksum. Needs Visual C++ Build Tools and Clang 16 or newer.
param([switch]$Install, [string]$Options = '', [switch]$Uninstall)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$version = '0.0.30'
$sum = 'cd2afe5aeeb4a63d72cf7800b27bb349a99b069ddbae7592852778dbf9fddbec'
$task = 'earlyoom-windows'
$target = Join-Path $env:USERPROFILE '.local\bin\earlyoom.exe'
function Stop-Watch { if (Get-ScheduledTask -TaskName $task -ErrorAction Ignore) { Stop-ScheduledTask -TaskName $task }; Get-Process earlyoom -ErrorAction Ignore | Where-Object Path -EQ $target | Stop-Process -Force }
if ($Uninstall) {
    Stop-Watch
    if (Get-ScheduledTask -TaskName $task -ErrorAction Ignore) { Unregister-ScheduledTask -TaskName $task -Confirm:$false }
    if (Test-Path $target) { Start-Sleep 1; Remove-Item $target }
    'removed'
    return
}
if ($Install -and -not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')) { throw 'Run -Install as administrator: the watch must be able to end programs started that way.' }
$toolchain = Join-Path $env:USERPROFILE ".cache\blood\toolchain-$version"
if (-not (Test-Path "$toolchain\bin\blood.exe")) {
    $fresh = "$toolchain.$PID"
    New-Item -ItemType Directory -Force $fresh | Out-Null
    try {
        curl.exe -fsSL -o "$fresh\blood.zip" "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-windows-x86_64.zip"
        if ($LASTEXITCODE) { throw 'Could not download Blood.' }
        if ((Get-FileHash "$fresh\blood.zip" -Algorithm SHA256).Hash -ne $sum) { throw 'The Blood archive does not match its checksum.' }
        Expand-Archive "$fresh\blood.zip" "$fresh\out"
        Move-Item (Get-ChildItem "$fresh\out" -Recurse -Filter blood.exe | Select-Object -First 1).Directory.Parent.FullName $toolchain
    } finally { Remove-Item -Recurse -Force $fresh }
}
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual C++ Build Tools not found.' }
# The Clang of Visual Studio matches its C++ library; a separate one can be too old for it.
$clang = @("$vs\VC\Tools\Llvm\x64\bin", "$env:ProgramFiles\LLVM\bin") | Where-Object { Test-Path "$_\clang.exe" } | Select-Object -First 1
if (-not $clang) { throw 'Clang not found.' }
$exe = Join-Path $PSScriptRoot 'build\earlyoom.exe'
New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
$before = @{}
cmd /c "`"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul 2>nul && set" | ForEach-Object {
    if ($_ -match '^(INCLUDE|LIB|LIBPATH|PATH|VCINSTALLDIR|VCToolsInstallDir)=(.*)$') { $before[$Matches[1]] = [Environment]::GetEnvironmentVariable($Matches[1]); Set-Item "env:$($Matches[1])" $Matches[2] }
}
try {
    $env:PATH = "$toolchain\bin;$clang;$env:PATH"
    Push-Location "$PSScriptRoot\src"
    try {
        blood test
        if ($LASTEXITCODE) { throw 'The rules failed their tests.' }
        blood build oom.main -o $exe
        if ($LASTEXITCODE) { throw 'Blood could not build earlyoom.' }
    } finally { Pop-Location }
} finally { foreach ($k in $before.Keys) { if ($null -eq $before[$k]) { Remove-Item "env:$k" } else { Set-Item "env:$k" $before[$k] } } }
& "$PSScriptRoot\test\test.ps1" $exe
if (-not $Install) { return }
Stop-Watch
New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
Start-Sleep 1
Copy-Item $exe $target -Force
# conhost without a window keeps a console from showing. Priority 1 because a watch that waits its turn is late.
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$target`" $Options"
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -Priority 1
Register-ScheduledTask -TaskName $task -Action $action -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest) -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $task
for ($i = 0; $i -lt 20 -and -not (Get-Process earlyoom -ErrorAction Ignore | Where-Object Path -EQ $target); $i++) { Start-Sleep -Milliseconds 250 }
if (-not (Get-Process earlyoom -ErrorAction Ignore | Where-Object Path -EQ $target)) { throw 'Installed, but it is not running. Try the same options in a terminal to see why.' }
"running: $target $Options"
