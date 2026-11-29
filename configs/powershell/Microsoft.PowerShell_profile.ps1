# PowerShell 7 Profile (Omarchy-on-Windows)

if (-not [Console]::IsOutputRedirected -and (Get-Module -ListAvailable -Name PSReadLine)) {
    try { Set-PSReadLineOption -PredictionSource History -BellStyle None } catch {}
}

if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression (& starship init powershell)
}

if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (zoxide init powershell | Out-String) })
}
