# Transit CI - Script de développement PowerShell
# Usage: .\run_dev.ps1 [-Device "SM A155F"]

param(
    [string]$Device = ""
)

$ErrorActionPreference = "Stop"

$ProjectDir = $PSScriptRoot
$EnvFile = Join-Path $ProjectDir ".env.dev"

$SupabaseUrl = $env:SUPABASE_URL
$SupabaseAnonKey = $env:SUPABASE_PUBLISHABLE_KEY
if (-not $SupabaseAnonKey) { $SupabaseAnonKey = $env:SUPABASE_ANON_KEY }
$MapTilerApiKey = $env:MAPTILER_API_KEY
$OpenWeatherApiKey = $env:OPENWEATHER_API_KEY

if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        if ($_ -match '^\s*#') { return }
        if ($_ -match '^\s*$') { return }
        if ($_ -match '^\s*([^=]+)\s*=\s*(.+)\s*$') {
            $name = $matches[1].Trim()
            $value = $matches[2].Trim()
            switch ($name) {
                "SUPABASE_URL" { $SupabaseUrl = $value }
                "SUPABASE_PUBLISHABLE_KEY" { $SupabaseAnonKey = $value }
                "SUPABASE_ANON_KEY" { $SupabaseAnonKey = $value }
                "MAPTILER_API_KEY" { $MapTilerApiKey = $value }
                "OPENWEATHER_API_KEY" { $OpenWeatherApiKey = $value }
                "OPENWEATHERMAP_API_KEY" { $OpenWeatherApiKey = $value }
            }
        }
    }
}

Write-Host "🚀 Lancement de Transit CI..." -ForegroundColor Cyan
Write-Host "Supabase URL: $SupabaseUrl" -ForegroundColor Gray
if ($MapTilerApiKey) {
    Write-Host "MapTiler Key: $($MapTilerApiKey.Substring(0, [Math]::Min(20, $MapTilerApiKey.Length)))..." -ForegroundColor Gray
}
Write-Host "OpenWeather Key: $(if ($OpenWeatherApiKey) { 'définie' } else { 'MANQUANTE' })" -ForegroundColor Gray

Set-Location $ProjectDir

$argsList = @("run")
if ($Device) {
    $argsList += @("-d", $Device)
}
$argsList += @(
    "--dart-define=SUPABASE_URL=$SupabaseUrl",
    "--dart-define=SUPABASE_PUBLISHABLE_KEY=$SupabaseAnonKey",
    "--dart-define=MAPTILER_API_KEY=$MapTilerApiKey",
    "--dart-define=OPENWEATHER_API_KEY=$OpenWeatherApiKey"
)

& flutter $argsList
