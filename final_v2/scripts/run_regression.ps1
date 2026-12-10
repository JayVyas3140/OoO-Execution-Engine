# Windows PowerShell regression for final_v2 (Icarus Verilog on PATH). NOT executed in the authoring sandbox (no pwsh):
# treat as unverified. Runs the integrated reference-model testbench on base / v1 / v2 / v2age0 and the v2 unit benches.
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\run_regression.ps1 [-TimeoutSec 300]
param([int]$TimeoutSec = 300)
$ErrorActionPreference = "Stop"
$F = Split-Path -Parent $PSScriptRoot; $P = Split-Path -Parent $F
$BL = if ($env:OOO_BASELINE) { $env:OOO_BASELINE } else { Join-Path $P "optimization_baseline" }  # exact optimization baseline
$Run = Join-Path $F ("results\run_" + (Get-Date -Format "yyyyMMddTHHmmss")); New-Item -ItemType Directory -Force "$Run\logs","$Run\build" | Out-Null
(iverilog -V 2>&1 | Select-Object -First 1) | Out-File "$Run\tool_versions.txt"
$fails = 0; $rows = @()
function Run-One($impl, $test, $top, [string[]]$defs, [string[]]$files) {
  $vvp = "$Run\build\${impl}_$test.vvp"; $log = "$Run\logs\${impl}_$test.log"; $st = "PASS"
  & iverilog -g2012 @defs -s $top -o $vvp @files 2> "$Run\logs\${impl}_$test.compile.log"
  if ($LASTEXITCODE -ne 0) { $st = "FAIL(compile)"; "" | Out-File $log }
  else {
    $p = Start-Process vvp -ArgumentList "-n", $vvp -RedirectStandardOutput $log -NoNewWindow -PassThru
    if (-not $p.WaitForExit($TimeoutSec * 1000)) { $p.Kill(); $st = "FAIL(timeout)" }
    elseif ($p.ExitCode -ne 0) { $st = "FAIL(rc=$($p.ExitCode))" }
    $txt = Get-Content $log -Raw
    if ($txt -notmatch '\$finish called') { if ($st -eq "PASS") { $st = "FAIL(no-finish)" } }
    if ($txt -match '(?m)(^|[^A-Za-z])(ERROR|FAIL|TIMEOUT|MISMATCH)') { if ($st -eq "PASS") { $st = "FAIL(assert)" } }
    if ($txt -match 'TB_RESULT: FAIL') { $st = "FAIL(TB_RESULT)" }
  }
  if ($st -ne "PASS") { $script:fails++ }
  $script:rows += "$impl`t$test`t$st"
}
$sets = @{
  base   = @{ files = @((Get-ChildItem "$BL\rtl\*.sv").FullName); defs = @("-DIMPL_BASE") }
  v1     = @{ files = @((Get-ChildItem "$P\optimized_v1\rtl\*.sv").FullName); defs = @("-DIMPL_V1") }
  v2     = @{ files = @((Get-ChildItem "$F\rtl\*.sv").FullName); defs = @("-DIMPL_V2") }
  v2age0 = @{ files = @((Get-ChildItem "$F\rtl\*.sv").FullName); defs = @("-DIMPL_V2", "-DAGE0") }
}
foreach ($k in "base","v1","v2","v2age0") { Run-One $k "integrated" "tb_final_core" $sets[$k].defs ($sets[$k].files + "$F\tb\tb_final_core.sv") }
Run-One "v2" "rf_unit" "tb_register_file_v2" @() ($sets.v2.files + "$F\tb\tb_register_file_v2.sv")
Run-One "v2" "rs_age" "tb_rs_age_v2" @() ($sets.v2.files + "$F\tb\tb_rs_age_v2.sv")
$rows | Out-File "$Run\summary.tsv"; $rows
"failures: $fails"; exit $fails
