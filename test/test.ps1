# Runs the built program against programs that take memory, all of them in a folder of its own. `--only` keeps every other program of the PC out of reach.
param([Parameter(Mandatory)][string]$Exe)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) "earlyoom-test-$PID"
New-Item -ItemType Directory $root | Out-Null
$hog = Join-Path $root 'hog-a.exe'
$source = @'
using System; using System.Runtime.InteropServices; using System.Threading;
static class Hog {
    [DllImport("kernel32")] static extern IntPtr VirtualAlloc(IntPtr at, UIntPtr size, uint kind, uint access);
    static void Main(string[] a) {
        if (VirtualAlloc(IntPtr.Zero, (UIntPtr)(ulong.Parse(a[0]) << 20), 0x3000, 4) == IntPtr.Zero) Environment.Exit(3);
        Thread.Sleep(60000);
    }
}
'@
$file = Join-Path $root 'hog.cs'
Set-Content $file $source
& "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /platform:x64 /out:$hog $file
if ($LASTEXITCODE) { throw 'The test program did not compile.' }
$other = Join-Path $root 'hog-b.exe'
Copy-Item $hog $other
$started = [Collections.Generic.List[Diagnostics.Process]]::new()
function Hog($path, $mb, $more = '') { $p = Start-Process $path -ArgumentList "$mb $more".Trim() -WindowStyle Hidden -PassThru; $started.Add($p); while (-not $p.HasExited -and $p.PrivateMemorySize64 -lt $mb * 1MB) { Start-Sleep -Milliseconds 50; $p.Refresh() }; if ($p.HasExited) { throw 'A test program ended by itself.' }; $p }
function Oom { $script:out = & $Exe --once --log "$root\log\log.txt" @args 2>&1 | Out-String; $script:rc = $LASTEXITCODE }
$wrong = 0; $checks = 0
function Check($ok, $what) { $script:checks++; if (-not $ok) { $script:wrong++; Write-Host "WRONG: $what`n$out" } }
$here = "$(Split-Path $root -Leaf)\"
try {
    $small = Hog $hog 400; $large = Hog $other 700
    Oom --min-free 0 --only $here; Check ($rc -eq 0 -and -not $out -and -not $large.HasExited) 'it acted with memory to spare'
    Oom --min-free 100 --only $here --dry-run; Check ($rc -eq 1 -and $out -match 'would end hog-b.exe' -and -not $large.HasExited) 'the dry run'
    Oom --min-free 100 --only $here --min-size 900; Check ($rc -eq 1 -and $out -match 'nothing the rules allow' -and -not $large.HasExited) '--min-size'
    Oom --min-free 100 --only hog; Check ($rc -eq 1 -and -not $large.HasExited) 'a piece of a name matched'
    Oom --min-free 100 --only $here --avoid hog-b; Check ($rc -eq 0 -and $small.WaitForExit(2000) -and -not $large.HasExited) '--avoid with a name'
    $marked = Hog $other 900 'C:/some/agent/x.js'
    Oom --min-free 100 --only hog-b --avoid '\agent\'; Check ($rc -eq 0 -and $large.WaitForExit(2000) -and -not $marked.HasExited) '--avoid with a piece of the command line'
    Check ((Get-Content "$root\log\log.txt" -Raw) -match "ended hog-b.exe $($large.Id) ") 'the log'
    Oom --only ','; Check ($rc -eq 2) 'an empty --only'
    Oom --min-fre 5; Check ($rc -eq 2) 'an unknown option'
} finally {
    foreach ($p in $started) { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit() } }
    Remove-Item -Recurse -Force $root
}
Write-Host "$checks checks, $wrong wrong"
if ($wrong) { throw 'The tests failed.' }
# The last check expects a refusal; its exit code must not pass for the result.
exit 0
