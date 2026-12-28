# Erzeugt in dist\ das Installationsprogramm und eine Fassung zum Entpacken (ohne Installation).
#   .\package.ps1 [-Version 6.0.0]     vorher .\build.ps1 ausführen
param([string]$Version = '6.0.0')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$dist = "$root\dist"
New-Item -ItemType Directory -Force $dist | Out-Null
foreach ($f in 'PCDimmer6.exe', 'PCDimmerMcp.exe', 'PC_DIMMER.mcpb') {
  if (-not (Test-Path "$root\bin\$f")) { Write-Output "$f fehlt, bitte zuerst .\build.ps1 ausführen"; exit 1 }
}
$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (-not (Test-Path $iscc)) { Write-Output 'Inno Setup 6 ist nicht installiert (https://jrsoftware.org)'; exit 1 }
$setup = Start-Process $iscc "/Q /DAppVersion=$Version `"$root\setup\PCDimmer6.iss`"" -NoNewWindow -PassThru
$null = $setup.Handle

# Dieselben Dateien als ZIP. Einstellungen liegen ohnehin in %APPDATA%\PC_DIMMER6.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zip = "$dist\PC_DIMMER_${Version}_ohne_Installation.zip"
if (Test-Path $zip) { Remove-Item $zip }
$archive = [IO.Compression.ZipFile]::Open($zip, 'Create')
try {
  function Add-Entry($File, $Name) {
    $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $File, "PC_DIMMER 6/$Name")
  }
  Add-Entry "$root\bin\PCDimmer6.exe" 'PCDimmer6.exe'
  Add-Entry "$root\bin\PCDimmerMcp.exe" 'PCDimmerMcp.exe'
  Add-Entry "$root\bin\PC_DIMMER.mcpb" 'PC_DIMMER.mcpb'
  Add-Entry "$root\LICENSE" 'Lizenz.txt'
  Get-ChildItem "$root\examples" -Filter *.pcd6 | Where-Object Extension -eq '.pcd6' | ForEach-Object { Add-Entry $_.FullName "Beispiele/$($_.Name)" }
  foreach ($d in 'Devices', 'Devicepictures') {
    Get-ChildItem "$root\$d" -Recurse -File | Where-Object Name -ne 'Thumbs.db' |
      ForEach-Object { Add-Entry $_.FullName ($_.FullName.Substring($root.Length + 1).Replace('\', '/')) }
  }
} finally { $archive.Dispose() }

$setup.WaitForExit()
if ($setup.ExitCode -ne 0) { Write-Output 'Installationsprogramm: FEHLER'; exit 1 }
Get-ChildItem $dist -File | ForEach-Object { '{0}  {1:N1} MB' -f $_.Name, ($_.Length / 1MB) }
