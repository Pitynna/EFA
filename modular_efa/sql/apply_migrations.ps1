param(
	[Parameter(Mandatory = $true)]
	[string]$Database,
	[string]$MysqlExe = "Z:\ATMTA\EFA_DB\mysql\bin\mysql.exe",
	[string]$DefaultsExtraFile = "Z:\ATMTA\EFA_DB\client_efa.cnf",
	[string]$MigrationsDir = ""
)

$ErrorActionPreference = "Stop"

if (-not $MigrationsDir) {
	$MigrationsDir = Join-Path $PSScriptRoot "migrations"
}

if (-not (Test-Path $MysqlExe)) {
	throw "mysql.exe not found at $MysqlExe"
}
if (-not (Test-Path $DefaultsExtraFile)) {
	throw "MySQL client defaults file not found at $DefaultsExtraFile"
}

$files = Get-ChildItem -Path $MigrationsDir -Filter "*.sql" | Sort-Object Name
if (-not $files) {
	throw "No SQL migration files found in $MigrationsDir"
}

& $MysqlExe --defaults-extra-file=$DefaultsExtraFile $Database -e "CREATE TABLE IF NOT EXISTS efa_schema_migrations (version INT UNSIGNED NOT NULL PRIMARY KEY, name VARCHAR(128) NOT NULL, checksum CHAR(64) NULL, applied_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

foreach ($file in $files) {
	if ($file.Name -notmatch '^(\d+)_(.+)\.sql$') {
		Write-Warning "Skipping non-numbered file: $($file.Name)"
		continue
	}
	$version = [int]$Matches[1]
	$migName = $file.Name
	$hash = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()

	$existing = (& $MysqlExe --defaults-extra-file=$DefaultsExtraFile -N -B $Database -e "SELECT COALESCE(checksum, '') FROM efa_schema_migrations WHERE version = $version;")
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

	if ($existing) {
		if ($existing.Trim() -ne "" -and $existing.Trim() -ne $hash) {
			throw "Migration $migName (version $version) checksum mismatch! Applied=$($existing.Trim()) Local=$hash"
		}
		Write-Host "SKIP migration $version ($migName) - already applied."
		continue
	}

	Write-Host "APPLY migration $version ($migName) to '$Database'..."
	Get-Content -Path $file.FullName -Raw -Encoding UTF8 | & $MysqlExe --defaults-extra-file=$DefaultsExtraFile $Database
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

	& $MysqlExe --defaults-extra-file=$DefaultsExtraFile $Database -e "INSERT INTO efa_schema_migrations (version, name, checksum) VALUES ($version, '$migName', '$hash');"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
	Write-Host "OK migration $version ($migName)."
}

& $MysqlExe --defaults-extra-file=$DefaultsExtraFile $Database -e "SELECT version, name, applied_at FROM efa_schema_migrations ORDER BY version;"
