# Starts the paid Test 2 batch unattended. Windows Task Scheduler runs this file at the time Josh approved (Fri
# 2026-12-11 02:00 PT, his "Yes, run it Friday"). It keeps the PC from sleeping while the batch runs, starts Docker
# Desktop if it isn't running, and logs to out\scheduled-<stamp>-launcher.log; batch.sh's own output goes to
# out\scheduled-<stamp>-batch.log. The batch's settings are the card's (prereg/test2-card.md): batch.sh's defaults.
# Free check of this file: powershell -File harness\scheduled-run.ps1 -Mode dry -Runs 1
param([string]$Mode = 'paid', [int]$Runs = 20)
$ErrorActionPreference = 'Continue'
$repo = 'D:\dev\provenance-tools-test'
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
New-Item -ItemType Directory -Force (Join-Path $repo 'out') | Out-Null
$log = Join-Path $repo "out\scheduled-$stamp-launcher.log"
function Write-Launch($m) { Add-Content -Encoding UTF8 -Path $log -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" }
function Test-Docker { & docker info *> $null; return ($LASTEXITCODE -eq 0) }

Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[Win32.Power]::SetThreadExecutionState([uint32]'0x80000001') | Out-Null  # continuous + system required: no idle sleep
try {
    if (-not (Test-Docker)) {
        Write-Launch 'Docker is not running: starting Docker Desktop'
        Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
        $deadline = (Get-Date).AddMinutes(10)
        do { Start-Sleep -Seconds 15 } until ((Test-Docker) -or ((Get-Date) -gt $deadline))
        if (-not (Test-Docker)) { Write-Launch 'Docker did not start within 10 minutes: no run'; exit 2 }
    }
    Write-Launch "Starting TEST=2 N=$Runs PARALLEL=1 RUN_MODE=$Mode"
    $env:TEST = '2'; $env:N = "$Runs"; $env:PARALLEL = '1'; $env:RUN_MODE = $Mode
    & 'C:\Program Files\Git\bin\bash.exe' -lc "bash /d/dev/provenance-tools-test/harness/batch.sh > /d/dev/provenance-tools-test/out/scheduled-$stamp-batch.log 2>&1"
    Write-Launch "batch.sh exited $LASTEXITCODE"
} finally {
    [Win32.Power]::SetThreadExecutionState([uint32]'0x80000000') | Out-Null  # sleep allowed again
}
