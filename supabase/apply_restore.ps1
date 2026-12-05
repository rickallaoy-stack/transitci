param(
    [Parameter(Mandatory = $true)]
    [string]$DatabaseUrl
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$migration = Join-Path $PSScriptRoot 'migrations\20260820000000_initial_schema.sql'
$seed = Join-Path $PSScriptRoot 'seed.sql'
$verify = Join-Path $PSScriptRoot 'verify.sql'

$psql = (Get-Command psql -ErrorAction SilentlyContinue)?.Source
if (-not $psql) {
    $psql = 'C:\Program Files\PostgreSQL\18\bin\psql.exe'
}
if (-not (Test-Path $psql)) {
    throw "psql introuvable. Installe PostgreSQL ou ajoute psql au PATH."
}

Write-Host '→ Application du schéma...' -ForegroundColor Cyan
& $psql $DatabaseUrl -v ON_ERROR_STOP=1 -f $migration
if ($LASTEXITCODE -ne 0) { throw 'Échec de la migration.' }

Write-Host '→ Insertion des données...' -ForegroundColor Cyan
& $psql $DatabaseUrl -v ON_ERROR_STOP=1 -f $seed
if ($LASTEXITCODE -ne 0) { throw 'Échec du seed.' }

Write-Host '→ Vérification...' -ForegroundColor Cyan
& $psql $DatabaseUrl -v ON_ERROR_STOP=1 -f $verify

Write-Host '✅ Restauration terminée.' -ForegroundColor Green
