# Übersetzt PC_DIMMER 6 mit Delphi 10.4 und führt die Tests aus.
#   .\build.ps1            alles bauen, Tests ausführen
#   .\build.ps1 -NoTests   nur bauen
param([switch]$NoTests, [string]$Version = '6.0.0')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$bds = (Get-ItemProperty 'HKLM:\Software\WOW6432Node\Embarcadero\BDS\21.0').RootDir.TrimEnd('\')
$ns = '-NSSystem;System.Win;Winapi;Vcl;Vcl.Imaging;Data;Xml'
New-Item -ItemType Directory -Force "$root\bin", "$root\build" | Out-Null

# Ressourcen des Hauptprogramms: Symbol, Manifest, dunkles Design
$res = "$root\build\PCDimmer6.res"
if (Test-Path "$root\src\app\PCDimmer6.rc") {
  Copy-Item "$bds\Redist\styles\vcl\Windows10Dark.vsf" "$root\build\Windows10Dark.vsf"
  Push-Location "$root\src\app"
  try { $out = & "$bds\bin\cgrc.exe" -c65001 PCDimmer6.rc "-fo$res"; $code = $LASTEXITCODE } finally { Pop-Location }
  if ($code -ne 0) { $out; Write-Output 'Ressourcen: FEHLER'; exit 1 }
  # Weboberfläche für Handy und Tablet
  Push-Location "$root\src\web"
  try { $out = & "$bds\bin\cgrc.exe" -c65001 WebPage.rc "-fo$root\build\WebPage.res"; $code = $LASTEXITCODE } finally { Pop-Location }
  if ($code -ne 0) { $out; Write-Output 'Webseite: FEHLER'; exit 1 }
}

# Alle Projekte gleichzeitig übersetzen
$projects = @(
  @('dcc64', 'src\app\PCDimmer6.dpr'),
  @('dcc64', 'src\mcp\PCDimmerMcp.dpr'),
  @('dcc64', 'tests\PCDTests.dpr'),
  @('dcc64', 'tests\UiTest\UiTest.dpr'),
  @('dcc64', 'tools\ArtNetTest\ArtNetTest.dpr'),
  @('dcc64', 'tools\CleanDevices\CleanDevices.dpr'),
  @('dcc64', 'tools\MakeDemo\MakeDemo.dpr')
) | Where-Object { Test-Path "$root\$($_[1])" }
$jobs = foreach ($p in $projects) {
  $name = [IO.Path]::GetFileNameWithoutExtension($p[1])
  $lib = if ($p[0] -eq 'dcc64') { 'win64' } else { 'win32' }
  $dcu = "$root\build\$name"
  New-Item -ItemType Directory -Force $dcu | Out-Null
  $log = "$root\build\$name.log"
  $arg = "-Q -B -`$O+ -`$D+ -`$L+ `"$ns`" `"-U$root\src\core;$root\src\app;$bds\lib\$lib\release`" `"-R$root\build`" `"-NU$dcu`" `"-E$root\bin`" $name.dpr"
  $proc = Start-Process "$bds\bin\$($p[0]).exe" $arg -WorkingDirectory (Split-Path "$root\$($p[1])") -NoNewWindow -PassThru -RedirectStandardOutput $log
  $null = $proc.Handle # sonst fehlt später der ExitCode
  [pscustomobject]@{ Name = $name; Process = $proc; Log = $log }
}
$failed = $false
foreach ($j in $jobs) {
  $j.Process.WaitForExit()
  [IO.File]::ReadAllLines($j.Log, [Text.Encoding]::GetEncoding(850)) | Where-Object { $_ -match '[EFWH]\d{4}' }
  if ($j.Process.ExitCode -ne 0) { $failed = $true; Write-Output "$($j.Name): FEHLER beim Übersetzen" }
  else { Write-Output "$($j.Name): übersetzt" }
}
if ($failed) { exit 1 }

# Erweiterung für Claude Desktop: ein ZIP aus Beschreibung, Symbol und PCDimmerMcp.exe
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$mcpb = "$root\bin\PC_DIMMER.mcpb"
$manifest = "$root\build\manifest.json"
$p = Start-Process "$root\bin\PCDimmerMcp.exe" "--manifest $Version" -NoNewWindow -Wait -PassThru -RedirectStandardOutput $manifest
if ($p.ExitCode -ne 0) { Write-Output 'PC_DIMMER.mcpb: FEHLER'; exit 1 }
if (Test-Path $mcpb) { Remove-Item $mcpb }
$archive = [IO.Compression.ZipFile]::Open($mcpb, 'Create')
try {
  $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $manifest, 'manifest.json')
  $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$root\setup\Erweiterung.png", 'icon.png')
  $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$root\bin\PCDimmerMcp.exe", 'server/PCDimmerMcp.exe')
} finally { $archive.Dispose() }

if (-not $NoTests) {
  # Die Testgruppen sind unabhängig und laufen gleichzeitig
  $runs = foreach ($g in 'Files', 'Kernel', 'Flow', 'Output', 'App', 'Devices', 'Remote', 'Api', 'Aim', 'Timeline', 'Import', 'Serial', 'Usb', 'Lang') {
    $log = "$root\build\test_$g.log"
    $p = Start-Process "$root\bin\PCDTests.exe" "-exit:Continue -run:Tests.$g" -NoNewWindow -PassThru -RedirectStandardOutput $log
    $null = $p.Handle
    [pscustomobject]@{ Group = $g; Process = $p; Log = $log }
  }
  # Die Musiktests messen echte Zeiten und vertragen keine zusätzliche Last
  ($runs | Where-Object Group -eq 'Timeline').Process.WaitForExit()
  $uis = foreach ($part in 1, 2, 3, 4, 6, 7, 9, 10, 11) {
    $log = "$root\build\test_Ui$part.log"
    $p = Start-Process "$root\bin\UiTest.exe" "`"$root\examples\Kleine Bühne.pcd6`" `"$root\build\ui`" $part" -NoNewWindow -PassThru -RedirectStandardOutput $log
    $null = $p.Handle
    [pscustomobject]@{ Process = $p; Log = $log }
  }
  # Dieselben Fenster noch einmal auf Englisch und Französisch
  foreach ($lang in 'en', 'fr') {
    foreach ($u in $uis) { $u.Process.WaitForExit() }
    $uis += foreach ($part in 1, 2, 3, 4, 6, 7, 9, 10, 11) {
      $log = "$root\build\test_Ui$part$lang.log"
      $p = Start-Process "$root\bin\UiTest.exe" "`"$root\examples\Kleine Bühne.pcd6`" `"$root\build\ui`" $part $lang" -NoNewWindow -PassThru -RedirectStandardOutput $log
      $null = $p.Handle
      [pscustomobject]@{ Process = $p; Log = $log }
    }
  }
  foreach ($r in $runs) {
    $r.Process.WaitForExit()
    if ($r.Process.ExitCode -ne 0) { $failed = $true }
    $text = Get-Content $r.Log
    if ($text -match '^Tests Found\s*: 0$') { $failed = $true; Write-Output "$($r.Group): KEINE TESTS GEFUNDEN" }
    Write-Output "Tests $($r.Group): Exitcode $($r.Process.ExitCode)"
    $text | Where-Object { $_ -match '^Tests (Found|Passed|Failed|Errored|Leaked)|Takt:|gleichzeitig:|Pakete|Message:|^  Tests\.|leak' }
  }
  foreach ($u in $uis) {
    $u.Process.WaitForExit()
    if ($u.Process.ExitCode -ne 0) { $failed = $true }
    Get-Content $u.Log | Where-Object { $_ -match 'FEHLER|ABBRUCH|Bildrate:|Oberfl|leak' }
  }
  if ($failed) { exit 1 }
}
