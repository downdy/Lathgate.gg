[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$tokenFile = Join-Path $PWD.Path "token.txt"
$BotToken = if (Test-Path $tokenFile) {
  ([IO.File]::ReadAllText($tokenFile, [Text.Encoding]::UTF8)).Trim()
} else {
  [IO.File]::WriteAllText($tokenFile, "PASTE_YOUR_DISCORD_BOT_TOKEN_HERE", [Text.Encoding]::UTF8)
  "PASTE_YOUR_DISCORD_BOT_TOKEN_HERE"
}

$alFile = Join-Path $PWD.Path "alerts.json"
$initCd = 60
$initCh = ""
if (Test-Path $alFile) {
  try {
    $alObj = [IO.File]::ReadAllText($alFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    if ($null -ne $alObj.cooldown) { $initCd = [int]$alObj.cooldown }
    if ($null -ne $alObj.channelId) { $initCh = $alObj.channelId.ToString().Trim() }
  } catch {}
} else {
  [IO.File]::WriteAllText($alFile, '{"cooldown":60,"channelId":""}', [Text.Encoding]::UTF8)
}

$sharedState = [hashtable]::Synchronized(@{
  id        = 0
  user      = ""
  type      = "hydrate"
  cooldown  = $initCd
  channelId = $initCh
  seen      = @{}
  running   = $true
})

$h = New-Object System.Net.HttpListener
$h.Prefixes.Add("http://+:8080/")
$h.Start()

$rs = [runspacefactory]::CreateRunspace()
$rs.Open()
$rs.SessionStateProxy.SetVariable("h", $h)
$rs.SessionStateProxy.SetVariable("dir", $PWD.Path)
$rs.SessionStateProxy.SetVariable("sharedState", $sharedState)

$ps = [powershell]::Create()
$ps.Runspace = $rs
[void]$ps.AddScript({
  $gbFile = Join-Path $dir "guestbook.json"
  $scFile = Join-Path $dir "scores.json"
  $tttFile = Join-Path $dir "ttt.json"
  $clipFile = Join-Path $dir "clip.json"
  $alFile = Join-Path $dir "alerts.json"
  $accFile = Join-Path $dir "access.json"
  $shDir = Join-Path $dir "shared"
  $errFile = Join-Path $dir "server-error.log"
  $tttInit = '{"board":["","","","","","","","",""],"turn":"X","pX":"","pO":"","winner":""}'
  if (-not (Test-Path $gbFile)) { [IO.File]::WriteAllText($gbFile, "[]", [Text.Encoding]::UTF8) }
  if (-not (Test-Path $scFile)) { [IO.File]::WriteAllText($scFile, '{"snake":{"name":"--","val":0},"react":{"name":"--","val":9999}}', [Text.Encoding]::UTF8) }
  if (-not (Test-Path $tttFile)) { [IO.File]::WriteAllText($tttFile, $tttInit, [Text.Encoding]::UTF8) }
  if (-not (Test-Path $clipFile)) { [IO.File]::WriteAllText($clipFile, '{"text":"","time":""}', [Text.Encoding]::UTF8) }
  if (-not (Test-Path $alFile)) { [IO.File]::WriteAllText($alFile, '{"cooldown":60,"channelId":""}', [Text.Encoding]::UTF8) }
  if (-not (Test-Path $accFile)) { [IO.File]::WriteAllText($accFile, '{"mode":"whitelist","allowed":[]}', [Text.Encoding]::UTF8) }
  if (-not (Test-Path $shDir)) { [void](New-Item -ItemType Directory -Path $shDir) }
  $hostIps = @("127.0.0.1", "::1") + @(Get-NetIPAddress -ErrorAction SilentlyContinue | ForEach-Object { ($_.IPAddress -split '%')[0] })

  while ($h.IsListening) {
    try {
      $c = $h.GetContext()
      $u = $c.Request.Url.LocalPath.TrimStart('/')
      $c.Response.Headers.Add("Access-Control-Allow-Origin", "*")
      $c.Response.KeepAlive = $false

      $clientIp = ($c.Request.RemoteEndPoint.Address.ToString() -split '%')[0]
      if ($clientIp.StartsWith("::ffff:")) { $clientIp = $clientIp.Substring(7) }
      $ua = [string]$c.Request.UserAgent
      $devLabel = if ($ua -match "iPhone") { "iPhone" } elseif ($ua -match "iPad") { "iPad" } elseif ($ua -match "Android") { "Android" } elseif ($ua -match "Mac") { "Mac" } elseif ($ua -match "Windows") { "Windows PC" } else { "Device" }
      $sharedState.seen[$clientIp] = @{ ip = $clientIp; label = $devLabel; last = (Get-Date -Format "h:mm tt") }

      if ($u -eq "api/water") {
        if ($c.Request.HttpMethod -eq "POST") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $inData = $null
          if ($body) {
            try { $inData = $body | ConvertFrom-Json } catch {}
          }
          if ($inData -and ($null -ne $inData.cooldown -or $null -ne $inData.channelId)) {
            if ($null -ne $inData.cooldown) { $sharedState.cooldown = [int]$inData.cooldown }
            if ($null -ne $inData.channelId) { $sharedState.channelId = $inData.channelId.ToString().Trim() }
            $alOut = @{ cooldown = $sharedState.cooldown; channelId = $sharedState.channelId } | ConvertTo-Json -Compress
            [IO.File]::WriteAllText($alFile, $alOut, [Text.Encoding]::UTF8)
          } else {
            $who = if ($inData -and $inData.user) { $inData.user.ToString().Trim() } else { "Stream Host" }
            $atype = if ($inData -and $inData.type) { $inData.type.ToString().Trim() } else { "hydrate" }
            $sharedState.user = $who
            $sharedState.type = $atype
            $sharedState.id++
          }
        }
        $waterJson = @{ id = $sharedState.id; user = $sharedState.user; type = $sharedState.type; cooldown = $sharedState.cooldown; channelId = $sharedState.channelId } | ConvertTo-Json -Compress
        $out = [Text.Encoding]::UTF8.GetBytes($waterJson)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/access") {
        $isHost = $hostIps -contains $clientIp
        $acc = [IO.File]::ReadAllText($accFile, [Text.Encoding]::UTF8) | ConvertFrom-Json

        if ($c.Request.HttpMethod -eq "POST" -and $isHost) {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $inAcc = $body | ConvertFrom-Json
          if ($inAcc.mode) { $acc.mode = $inAcc.mode.ToString() }
          if ($inAcc.addIp) {
            $ip = $inAcc.addIp.ToString().Trim()
            if ($ip -ne "" -and ($acc.allowed -notcontains $ip)) { $acc.allowed = @($acc.allowed) + $ip }
          }
          if ($inAcc.removeIp) {
            $ip = $inAcc.removeIp.ToString().Trim()
            $acc.allowed = @($acc.allowed | Where-Object { $_ -ne $ip })
          }
          $accOut = ConvertTo-Json -InputObject $acc -Depth 3 -Compress
          [IO.File]::WriteAllText($accFile, $accOut, [Text.Encoding]::UTF8)
        }

        $canDev = $isHost -or ($acc.mode -eq "all") -or ($acc.mode -eq "whitelist" -and ($acc.allowed -contains $clientIp))
        $recentList = @($sharedState.seen.Values | Where-Object { $hostIps -notcontains $_.ip })
        $respObj = @{
          yourIp  = $clientIp
          isHost  = $isHost
          canDev  = $canDev
          mode    = $acc.mode
          allowed = @($acc.allowed)
          recent  = @($recentList)
        }
        $out = [Text.Encoding]::UTF8.GetBytes(($respObj | ConvertTo-Json -Depth 4 -Compress))
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/guestbook") {
        $method = $c.Request.HttpMethod
        if ($method -eq "POST" -or $method -eq "PUT" -or $method -eq "DELETE") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $entry = $body | ConvertFrom-Json
          $raw = [IO.File]::ReadAllText($gbFile, [Text.Encoding]::UTF8)
          $list = @($raw | ConvertFrom-Json)

          if ($method -eq "POST") {
            $name = if ($entry.name) { $entry.name.ToString().Trim() } else { "Anonymous" }
            $msg = if ($entry.msg) { $entry.msg.ToString().Trim() } else { "" }
            if ($name.Length -gt 24) { $name = $name.Substring(0, 24) }
            if ($msg.Length -gt 280) { $msg = $msg.Substring(0, 280) }
            if ($msg -ne "") {
              $id = [guid]::NewGuid().ToString("N").Substring(0, 8)
              $newItem = [PSCustomObject]@{ id = $id; name = $name; msg = $msg; time = (Get-Date -Format "MMM d, h:mm tt") }
              $list = @($newItem) + $list
              if ($list.Count -gt 50) { $list = $list | Select-Object -First 50 }
            }
          } elseif ($method -eq "PUT") {
            $targetId = $entry.id
            $newMsg = if ($entry.msg) { $entry.msg.ToString().Trim() } else { "" }
            if ($newMsg.Length -gt 280) { $newMsg = $newMsg.Substring(0, 280) }
            if ($newMsg -ne "") {
              foreach ($item in $list) {
                if ($item.id -eq $targetId) {
                  $item.msg = $newMsg
                  $item.time = (Get-Date -Format "MMM d, h:mm tt") + " (edited)"
                }
              }
            }
          } elseif ($method -eq "DELETE") {
            $targetId = $entry.id
            $list = @($list | Where-Object { $_.id -ne $targetId })
          }

          $jsonOut = if ($list.Count -eq 0) { "[]" } else { ConvertTo-Json -InputObject @($list) -Depth 3 -Compress }
          [IO.File]::WriteAllText($gbFile, $jsonOut, [Text.Encoding]::UTF8)
        }
        $out = [IO.File]::ReadAllBytes($gbFile)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/scores") {
        if ($c.Request.HttpMethod -eq "POST") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $inData = $body | ConvertFrom-Json
          $scores = [IO.File]::ReadAllText($scFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
          $player = if ($inData.name) { $inData.name.ToString().Trim() } else { "Anonymous" }
          if ($player.Length -gt 24) { $player = $player.Substring(0, 24) }
          $val = [int]$inData.val
          if ($inData.game -eq "snake" -and $val -gt [int]$scores.snake.val) {
            $scores.snake.name = $player
            $scores.snake.val = $val
          } elseif ($inData.game -eq "react" -and $val -gt 0 -and $val -lt [int]$scores.react.val) {
            $scores.react.name = $player
            $scores.react.val = $val
          }
          $scOut = ConvertTo-Json -InputObject $scores -Depth 3 -Compress
          [IO.File]::WriteAllText($scFile, $scOut, [Text.Encoding]::UTF8)
        }
        $out = [IO.File]::ReadAllBytes($scFile)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/ttt") {
        if ($c.Request.HttpMethod -eq "POST") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $act = $body | ConvertFrom-Json
          $st = [IO.File]::ReadAllText($tttFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
          $pName = if ($act.name) { $act.name.ToString().Trim() } else { "Player" }
          if ($pName.Length -gt 20) { $pName = $pName.Substring(0, 20) }

          if ($act.action -eq "reset") {
            $st = $tttInit | ConvertFrom-Json
          } elseif ($act.action -eq "join") {
            if ($act.side -eq "X") { $st.pX = $pName }
            elseif ($act.side -eq "O") { $st.pO = $pName }
          } elseif ($act.action -eq "move" -and $st.winner -eq "") {
            $idx = [int]$act.idx
            $side = $act.side.ToString()
            if ($idx -ge 0 -and $idx -le 8 -and $st.turn -eq $side -and $st.board.GetValue($idx) -eq "") {
              $st.board.SetValue($side, $idx)
              $wins = @(@(0,1,2),@(3,4,5),@(6,7,8),@(0,3,6),@(1,4,7),@(2,5,8),@(0,4,8),@(2,4,6))
              foreach ($w in $wins) {
                $a = $st.board.GetValue($w.GetValue(0))
                $b = $st.board.GetValue($w.GetValue(1))
                $c2 = $st.board.GetValue($w.GetValue(2))
                if ($a -ne "" -and $a -eq $b -and $a -eq $c2) {
                  $st.winner = $a
                }
              }
              if ($st.winner -eq "" -and ($st.board -notcontains "")) { $st.winner = "Draw" }
              if ($st.winner -eq "") { $st.turn = if ($side -eq "X") { "O" } else { "X" } }
            }
          }
          $tttOut = ConvertTo-Json -InputObject $st -Depth 3 -Compress
          [IO.File]::WriteAllText($tttFile, $tttOut, [Text.Encoding]::UTF8)
        }
        $out = [IO.File]::ReadAllBytes($tttFile)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/clip") {
        if ($c.Request.HttpMethod -eq "POST") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $inClip = $body | ConvertFrom-Json
          $txt = if ($inClip.text) { $inClip.text.ToString() } else { "" }
          if ($txt.Length -gt 4000) { $txt = $txt.Substring(0, 4000) }
          $obj = [PSCustomObject]@{ text = $txt; time = (Get-Date -Format "MMM d, h:mm tt") }
          $clipOut = ConvertTo-Json -InputObject $obj -Depth 2 -Compress
          [IO.File]::WriteAllText($clipFile, $clipOut, [Text.Encoding]::UTF8)
        }
        $out = [IO.File]::ReadAllBytes($clipFile)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } elseif ($u -eq "api/files") {
        $method = $c.Request.HttpMethod
        if ($method -eq "POST") {
          $rawName = $c.Request.Headers.Get("X-File-Name")
          if ($rawName) {
            $safeName = [IO.Path]::GetFileName([Uri]::UnescapeDataString($rawName))
            if ($safeName -ne "") {
              $fs = [IO.File]::Create((Join-Path $shDir $safeName))
              $buf = New-Object byte[] 65536
              while (($read = $c.Request.InputStream.Read($buf, 0, $buf.Length)) -gt 0) {
                $fs.Write($buf, 0, $read)
              }
              $fs.Close()
            }
          }
        } elseif ($method -eq "DELETE") {
          $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
          $body = $sr.ReadToEnd()
          $sr.Close()
          $inDel = $body | ConvertFrom-Json
          $safeName = [IO.Path]::GetFileName($inDel.name.ToString())
          $target = Join-Path $shDir $safeName
          if ($safeName -ne "" -and (Test-Path $target -PathType Leaf)) {
            Remove-Item $target -Force
          }
        }
        $items = @(Get-ChildItem -Path $shDir -File | Sort-Object LastWriteTime -Descending | ForEach-Object {
          [PSCustomObject]@{ name = $_.Name; size = [Math]::Round($_.Length / 1KB, 1) }
        })
        $filesJson = if ($items.Count -eq 0) { "[]" } else { ConvertTo-Json -InputObject @($items) -Depth 2 -Compress }
        $out = [Text.Encoding]::UTF8.GetBytes($filesJson)
        $c.Response.ContentType = "application/json; charset=utf-8"
        $c.Response.ContentLength64 = $out.Length
        $c.Response.OutputStream.Write($out, 0, $out.Length)
      } else {
        if ($u -eq '' -or $u -eq '/') { $u = 'lathgategg.htm' }
        if ($u -eq 'overlay') { $u = 'overlay.html' }
        if ($u -eq 'favicon.ico') { $u = 'fox.png' }
        $decoded = [Uri]::UnescapeDataString($u)
        $p = Join-Path $dir $decoded
        if (Test-Path $p -PathType Leaf) {
          if ($decoded -like 'shared/*' -or $decoded -like 'shared\*') {
            $c.Response.ContentType = 'application/octet-stream'
            $fn = [IO.Path]::GetFileName($p)
            $c.Response.AddHeader('Content-Disposition', "attachment; filename=`"$fn`"")
          } else {
            $c.Response.ContentType = if ($p -like '*.png') { 'image/png' } elseif ($p -like '*.jpg') { 'image/jpeg' } else { 'text/html; charset=utf-8' }
          }
          $b = [IO.File]::ReadAllBytes($p)
          $c.Response.ContentLength64 = $b.Length
          $c.Response.OutputStream.Write($b, 0, $b.Length)
        } else { $c.Response.StatusCode = 404 }
      }
      $c.Response.Close()
    } catch {
      try {
        [IO.File]::AppendAllText($errFile, "$(Get-Date): $($_.Exception.Message)`r`n", [Text.Encoding]::UTF8)
        $c.Response.StatusCode = 500
        $c.Response.Close()
      } catch {}
    }
  }
})
$handle = $ps.BeginInvoke()

$botRs = [runspacefactory]::CreateRunspace()
$botRs.Open()
$botRs.SessionStateProxy.SetVariable("BotToken", $BotToken)
$botRs.SessionStateProxy.SetVariable("sharedState", $sharedState)
$botRs.SessionStateProxy.SetVariable("dir", $PWD.Path)

$botPs = [powershell]::Create()
$botPs.Runspace = $botRs
[void]$botPs.AddScript({
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $errFile = Join-Path $dir "server-error.log"
  $lastTrigger = @{ hydrate = [DateTime]::MinValue; stretch = [DateTime]::MinValue }

  function Send-WsJson($WS, $CTS, $Obj) {
    $Json = $Obj | ConvertTo-Json -Depth 10 -Compress
    $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Json)
    $OutSeg = New-Object System.ArraySegment[byte] -ArgumentList (, $Bytes)
    $WS.SendAsync($OutSeg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $CTS.Token).Wait()
  }

  while ($sharedState.running) {
    if ([string]::IsNullOrWhiteSpace($BotToken) -or $BotToken.Trim() -eq "PASTE_YOUR_DISCORD_BOT_TOKEN_HERE") {
      Start-Sleep -Seconds 5
      continue
    }

    $WS = $null
    $CTS = $null
    try {
      $WS = New-Object System.Net.WebSockets.ClientWebSocket
      $CTS = New-Object System.Threading.CancellationTokenSource
      $Uri = [Uri]"wss://gateway.discord.gg/?v=10&encoding=json"
      $WS.ConnectAsync($Uri, $CTS.Token).Wait()

      $Buffer = New-Object byte[] 16384
      $Segment = New-Object System.ArraySegment[byte] -ArgumentList (, $Buffer)
      $ReceiveTask = $WS.ReceiveAsync($Segment, $CTS.Token)

      $HeartbeatInterval = 41250
      $LastHeartbeat = [DateTime]::UtcNow

      while ($WS.State -eq 'Open' -and $sharedState.running) {
        if (([DateTime]::UtcNow - $LastHeartbeat).TotalMilliseconds -ge $HeartbeatInterval) {
          Send-WsJson $WS $CTS @{ op = 1; d = $null }
          $LastHeartbeat = [DateTime]::UtcNow
        }

        if ($ReceiveTask.IsCompleted) {
          $Result = $ReceiveTask.Result
          if ($Result.MessageType -eq 'Close') { break }
          if ($Result.Count -gt 0) {
            $RawMsg = [System.Text.Encoding]::UTF8.GetString($Buffer, 0, $Result.Count)
            $Payload = $RawMsg | ConvertFrom-Json

            if ($Payload.op -eq 10) {
              $HeartbeatInterval = $Payload.d.heartbeat_interval
              Send-WsJson $WS $CTS @{
                op = 2
                d = @{
                  token = $BotToken.Trim()
                  intents = 33280
                  properties = @{ os = "windows"; browser = "powershell"; device = "powershell" }
                }
              }
            } elseif ($Payload.op -eq 0 -and $Payload.t -eq "MESSAGE_CREATE") {
              $Content = $Payload.d.content.Trim().ToLower()
              $IsBot = $Payload.d.author.bot
              $MsgCh = [string]$Payload.d.channel_id
              $AllowedCh = [string]$sharedState.channelId

              if (-not $IsBot -and ($AllowedCh -eq "" -or $MsgCh -eq $AllowedCh) -and ($Content -eq "!hydrate" -or $Content -eq "!stretch")) {
                $cmd = $Content.TrimStart('!')
                $now = [DateTime]::UtcNow
                if (($now - $lastTrigger[$cmd]).TotalSeconds -ge [int]$sharedState.cooldown) {
                  $lastTrigger[$cmd] = $now
                  $sharedState.user = $Payload.d.author.username
                  $sharedState.type = $cmd
                  $sharedState.id++
                }
              }
            }
          }
          $ReceiveTask = $WS.ReceiveAsync($Segment, $CTS.Token)
        }

        Start-Sleep -Milliseconds 50
      }
    } catch {
      try {
        [IO.File]::AppendAllText($errFile, "$(Get-Date) [DiscordBot]: $($_.Exception.Message)`r`n", [Text.Encoding]::UTF8)
      } catch {}
    } finally {
      if ($CTS) { try { $CTS.Cancel(); $CTS.Dispose() } catch {} }
      if ($WS) { try { $WS.Dispose() } catch {} }
    }

    if ($sharedState.running) {
      Start-Sleep -Seconds 5
    }
  }
})
$botHandle = $botPs.BeginInvoke()

$lanIp = (Get-NetIPConfiguration -ErrorAction SilentlyContinue |
  Where-Object { $_.IPv4DefaultGateway -ne $null -and $_.NetAdapter.Status -eq "Up" } |
  ForEach-Object { $_.IPv4Address.IPAddress } |
  Select-Object -First 1)
if (-not $lanIp) { $lanIp = "127.0.0.1" }
$ipUrl = "http://$($lanIp):8080/"
$localUrl = "http://lathgate.local:8080"
$overlayUrl = "http://lathgate.local"

$tray = New-Object System.Windows.Forms.NotifyIcon
$icoPath = Join-Path $PWD.Path "fox.ico"
$tray.Icon = if (Test-Path $icoPath) { New-Object System.Drawing.Icon($icoPath) } else { [System.Drawing.SystemIcons]::Application }
$tipText = "Lathgate.gg + Alerts`n$localUrl`n$ipUrl"
$tray.Text = if ($tipText.Length -gt 63) { $tipText.Substring(0, 63) } else { $tipText }
$tray.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add("Open $localUrl", $null, { Start-Process $localUrl })
[void]$menu.Items.Add("Open $ipUrl", $null, { Start-Process $ipUrl })
[void]$menu.Items.Add("Copy $ipUrl", $null, { [System.Windows.Forms.Clipboard]::SetText($ipUrl) })
[void]$menu.Items.Add("-")
[void]$menu.Items.Add("Open OBS Overlay ($overlayUrl)", $null, { Start-Process $overlayUrl })
[void]$menu.Items.Add("Copy OBS Overlay URL", $null, { [System.Windows.Forms.Clipboard]::SetText($overlayUrl) })
[void]$menu.Items.Add("Trigger Test !hydrate Alert", $null, {
  $sharedState.user = "Tray Test"
  $sharedState.type = "hydrate"
  $sharedState.id++
})
[void]$menu.Items.Add("Trigger Test !stretch Alert", $null, {
  $sharedState.user = "Tray Test"
  $sharedState.type = "stretch"
  $sharedState.id++
})
[void]$menu.Items.Add("-")
[void]$menu.Items.Add("Stop Server", $null, {
  $sharedState.running = $false
  $h.Stop()
  $tray.Visible = $false
  $tray.Dispose()
  [System.Windows.Forms.Application]::Exit()
})
$tray.ContextMenuStrip = $menu
$tray.add_DoubleClick({ Start-Process $localUrl })

[System.Windows.Forms.Application]::Run()
