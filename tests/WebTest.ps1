# Bedient die Weboberfläche mit nachgebildeten Berührungen in einem unsichtbaren Edge.
# Vorher build.ps1 ausführen.   Aufruf: .\tests\WebTest.ps1
$root = Split-Path $PSScriptRoot
$port = 9333
$temp = Join-Path $env:TEMP 'pcd6_webtest'
$server = Start-Process "$root\bin\UiTest.exe" "`"$root\examples\Kleine Bühne.pcd6`" `"$root\build\ui`" 5" -PassThru -WindowStyle Hidden
Start-Sleep 2
$edge = Start-Process "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" "--headless=new --disable-gpu --no-first-run --remote-debugging-port=$port --remote-allow-origins=* `"--user-data-dir=$temp`" --window-size=500,860 `"http://127.0.0.1:8099/#pin=482913&tab=keys`"" -PassThru
try {
$t=$null
for($i=0;$i -lt 40 -and -not $t;$i++){ try{ $t=(Invoke-RestMethod "http://127.0.0.1:$port/json") | ? {$_.type -eq 'page'} | select -First 1 }catch{}; Start-Sleep -m 250 }
$ws=New-Object Net.WebSockets.ClientWebSocket; $none=[Threading.CancellationToken]::None
$ws.ConnectAsync([Uri]$t.webSocketDebuggerUrl,$none).Wait()
$script:n=0
function Cdp($m,$p){ $script:n++; $j=@{id=$script:n;method=$m;params=$p}|ConvertTo-Json -Depth 8 -Compress
  $b=[Text.Encoding]::UTF8.GetBytes($j); $ws.SendAsync([ArraySegment[byte]]$b,'Text',$true,$none).Wait()
  while($true){ $s=''; do{ $buf=New-Object byte[] 65536; $r=$ws.ReceiveAsync([ArraySegment[byte]]$buf,$none).Result; $s+=[Text.Encoding]::UTF8.GetString($buf,0,$r.Count)}until($r.EndOfMessage)
    $o=$s|ConvertFrom-Json; if($o.id -eq $script:n){return $o.result} } }
function Js($e){ $r=Cdp 'Runtime.evaluate' @{expression=$e;returnByValue=$true;awaitPromise=$true}; if($r.exceptionDetails){'FEHLER '+$r.exceptionDetails.exception.description}else{$r.result.value} }
function Pos($e){ (Js "(()=>{const b=($e).getBoundingClientRect();return b.left+','+b.top+','+b.width+','+b.height})()").Split(',')|%{[double]::Parse($_,[Globalization.CultureInfo]::InvariantCulture)} }
function Touch($type,$x,$y){ $pts=@(); if($type -ne 'touchEnd'){$pts=@(@{x=$x;y=$y})}; [void](Cdp 'Input.dispatchTouchEvent' @{type=$type;touchPoints=$pts}) }
function Tap($e){ $p=Pos $e; Touch 'touchStart' ($p[0]+$p[2]/2) ($p[1]+$p[3]/2); Touch 'touchEnd' 0 0 }
function Check($text,$e){ Start-Sleep -m 450; $r=Js $e; "{0} {1} ({2})" -f $(if($r -eq $true){'ok    '}else{'FEHLER'}),$text,$r }
[void](Cdp 'Emulation.setTouchEmulationEnabled' @{enabled=$true})
[void](Cdp 'Emulation.setDeviceMetricsOverride' @{width=390;height=800;deviceScaleFactor=1;mobile=$true})
Start-Sleep -m 1200
Check 'angemeldet und Livedaten da' '!!live && !!show'
$k="[...document.querySelectorAll('.key')].find(k=>k.textContent.startsWith('{0}'))"
Tap ($k -f 'Regenbogen'); Check 'Antippen startet Szene' "($($k -f 'Regenbogen')).classList.contains('on')"
$p=Pos ($k -f 'Blitz'); Touch 'touchStart' ($p[0]+20) ($p[1]+20)
Check 'Halten: Blitz an' "($($k -f 'Blitz')).classList.contains('on')"
Touch 'touchEnd' 0 0; Check 'Loslassen: Blitz aus' "!($($k -f 'Blitz')).classList.contains('on')"
[void](Js "window.taps=0;window.realSend=send;send=(m,k)=>{if(m.do==='tap')taps++;return realSend(m,k)};1")
Tap "document.querySelector('.beat')"; Check 'Takt von Hand' 'taps===1'
$p=Pos "document.querySelector('#master')"; $y=$p[1]+20
Touch 'touchStart' ($p[0]+$p[2]*.9) $y; for($i=9;$i -ge 5;$i--){Touch 'touchMove' ($p[0]+$p[2]*$i/10) $y}; Touch 'touchEnd' 0 0
Check 'Gesamtregler ziehen' 'Math.abs(live.master-500)<30'
$p=Pos ($k -f 'Pixelbar'); $y=$p[1]+$p[3]/2
Touch 'touchStart' ($p[0]+10) $y; for($i=1;$i -le 5;$i++){Touch 'touchMove' ($p[0]+10+$p[2]*$i/10) $y}; Touch 'touchEnd' 0 0
Start-Sleep -m 600
Check 'Regler im Kontrollpanel' "/5\d %|6\d %/.test(($($k -f 'Pixelbar')).textContent)"
Tap "document.querySelector('#black')"; Check 'Blackout' 'live.blackout===true'
Tap "document.querySelector('#black')"; Check 'Blackout aus' 'live.blackout===false'
Tap "document.querySelector('[data-k=devices]')"
Tap "[...document.querySelectorAll('main .chips button')].find(b=>b.textContent==='Moving Head')"
Check 'Gruppe ausgewaehlt' 'sel.size===2'
[void](Js "document.querySelector('canvas').scrollIntoView({block:'center'})"); Start-Sleep -m 300
$p=Pos "document.querySelector('canvas')"; Touch 'touchStart' ($p[0]+$p[2]*.33) ($p[1]+3); Touch 'touchEnd' 0 0
Check 'Farbe gruen' "(()=>{const i=show.fixtures.findIndex(f=>sel.has(f.id));return live.colors[i]})()==='#006600'||live.colors.join()"
[void](Js "document.querySelector('.pad').scrollIntoView({block:'center'})"); Start-Sleep -m 900
$x0=[double](Js 'vals.pan/65535'); $p=Pos "document.querySelector('.pad')"; $y=$p[1]+$p[3]/2
Touch 'touchStart' ($p[0]+$p[2]*.3) $y; for($i=3;$i -le 6;$i++){Touch 'touchMove' ($p[0]+$p[2]*$i/10) $y}; Touch 'touchEnd' 0 0
Start-Sleep -m 1500; Check 'Schwenken' "Math.abs(vals.pan/65535-$($x0.ToString([Globalization.CultureInfo]::InvariantCulture))-.21)<.03"
Tap "document.querySelector('[data-k=cues]')"; Tap "document.querySelector('.go .big')"
Check 'GO schaltet weiter' "document.querySelectorAll('.cue')[1].classList.contains('on')"
Tap "document.querySelector('[data-k=items]')"
Check 'Zeitsteuerung in der Liste' "document.querySelector('main').textContent.includes('Zeitsteuerungen')"
try { [void](Cdp "Browser.close" @{}) } catch {}
} finally { $server, $edge | Where-Object { -not $_.HasExited } | Stop-Process -ErrorAction SilentlyContinue }
