# Erzeugt tests\data\klick.mp3: Stille mit einem Ton zwischen 1,0 und 1,5 Sekunden.
# Windows selbst wandelt die WAV-Datei in MP3 um.
param([string]$Target = (Join-Path $PSScriptRoot '..\tests\data\klick.mp3'))
$ErrorActionPreference = 'Stop'
$folder = Join-Path $env:TEMP ('pcdmp3' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $folder | Out-Null
$wav = Join-Path $folder 'klick.wav'
$rate = 44100; $n = 3 * $rate
$s = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $s
$w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $n * 4))
$w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]2)
$w.Write([int]$rate); $w.Write([int]($rate * 4)); $w.Write([int16]4); $w.Write([int16]16)
$w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]($n * 4))
for ($i = 0; $i -lt $n; $i++) {
  $v = 0
  if ($i -ge $rate -and $i -lt 1.5 * $rate) { $v = 16000 * [Math]::Sin(2 * [Math]::PI * 440 * $i / $rate) }
  $w.Write([int16]$v); $w.Write([int16]$v)
}
[IO.File]::WriteAllBytes($wav, $s.ToArray())

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType = WindowsRuntime]
$null = [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType = WindowsRuntime]
$ext = [System.WindowsRuntimeSystemExtensions].GetMethods()
function Wait-Operation($op, $type) {
  $m = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
  $t = $m.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(); $t.Result
}
$in = Wait-Operation ([Windows.Storage.StorageFile]::GetFileFromPathAsync($wav)) ([Windows.Storage.StorageFile])
$dir = Wait-Operation ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($folder)) ([Windows.Storage.StorageFolder])
$out = Wait-Operation ($dir.CreateFileAsync('klick.mp3')) ([Windows.Storage.StorageFile])
$profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp3([Windows.Media.MediaProperties.AudioEncodingQuality]::Low)
$tc = New-Object Windows.Media.Transcoding.MediaTranscoder
$prep = Wait-Operation ($tc.PrepareFileTranscodeAsync($in, $out, $profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $prep.CanTranscode) { throw "Umwandlung nicht möglich: $($prep.FailureReason)" }
$m = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' } | Select-Object -First 1
$m.MakeGenericMethod([double]).Invoke($null, @($prep.TranscodeAsync())).Wait()
Copy-Item (Join-Path $folder 'klick.mp3') $Target -Force
Remove-Item -Recurse -Force $folder
