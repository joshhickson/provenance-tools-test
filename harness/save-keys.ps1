# Saves the two API keys for the Subconscious test into harness\.env, which git ignores.
# Run it from any folder:  & 'D:\dev\provenance-tools-test\harness\save-keys.ps1'
# Paste each key when asked (Ctrl+V or right-click). What you paste stays hidden.
# Press Enter on an empty prompt to keep the key already saved. Other lines in .env are kept.

$envFile = Join-Path $PSScriptRoot '.env'
$names = @('DEEPSEEK_API_KEY', 'SUBCONSCIOUS_API_KEY')

$lines = @()
if (Test-Path $envFile) { $lines = @(Get-Content $envFile | Where-Object { $_.Trim() -ne '' }) }

foreach ($name in $names) {
    $had = [bool]($lines | Where-Object { $_ -like "$name=*" })
    $hint = if ($had) { 'Enter keeps the saved one' } else { 'none saved yet' }
    $secure = Read-Host "Paste $name ($hint)" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $value = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    $value = $value.Trim().Trim('"').Trim("'")
    if ($value -eq '') {
        if ($had) { Write-Host "  $name kept" } else { Write-Host "  $name skipped (still missing)" -ForegroundColor Yellow }
        continue
    }
    if ($value -match '\s') { Write-Host "  That key has a space in it, so it wasn't saved. Run the script again." -ForegroundColor Red; continue }
    $lines = @($lines | Where-Object { $_ -notlike "$name=*" }) + "$name=$value"
    Write-Host "  $name saved ($($value.Length) characters)" -ForegroundColor Green
}

# Docker reads this file: plain UTF-8 without a byte-order mark, one KEY=value per line.
[IO.File]::WriteAllText($envFile, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
Write-Host "Saved to $envFile"
foreach ($name in $names) {
    $ok = [bool]($lines | Where-Object { $_ -like "$name=?*" })
    Write-Host ("  {0}: {1}" -f $name, $(if ($ok) { 'present' } else { 'MISSING' }))
}
