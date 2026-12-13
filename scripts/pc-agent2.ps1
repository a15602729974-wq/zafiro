# pc-agent2.ps1 —— 不堵门的命令通道（7806）
# 用法（管理员 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File .\pc-agent2.ps1
$ErrorActionPreference = "Stop"
$root  = "C:\GPTSoVITS\agent2"
$token = "zfy-8f2c19d4a7e5b3c1"
$port  = 7806
New-Item -ItemType Directory -Force -Path $root, "$root\jobs" | Out-Null
New-NetFirewallRule -DisplayName "Zafiro Agent2 $port" -Direction Inbound -Protocol TCP -LocalPort $port -Action Allow -ErrorAction SilentlyContinue | Out-Null

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://+:$port/")
$listener.Start()
Write-Host "agent2 listening on $port" -ForegroundColor Green

function Send($ctx, $text) {
    $b = [Text.Encoding]::UTF8.GetBytes($text)
    $ctx.Response.ContentType = "text/plain; charset=utf-8"
    $ctx.Response.OutputStream.Write($b, 0, $b.Length)
    $ctx.Response.Close()
}

while ($true) {
    try {
        $ctx = $listener.GetContext()
        if ($ctx.Request.QueryString["k"] -ne $token) { $ctx.Response.StatusCode = 403; $ctx.Response.Close(); continue }
        $path = $ctx.Request.Url.AbsolutePath
        if ($path -eq "/run") {
            $cmd = $ctx.Request.QueryString["c"]
            $id  = [guid]::NewGuid().ToString("N").Substring(0,10)
            $out = "$root\jobs\$id.out"; $err = "$root\jobs\$id.err"
            Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", $cmd) `
                -RedirectStandardOutput $out -RedirectStandardError $err -WindowStyle Hidden
            Send $ctx "id=$id"
        } elseif ($path -eq "/log") {
            $id = $ctx.Request.QueryString["j"]
            $o = "$root\jobs\$id.out"; $e = "$root\jobs\$id.err"
            $t = ""
            if (Test-Path $o) { $t += (Get-Content $o -Raw -ErrorAction SilentlyContinue) }
            if (Test-Path $e) { $t += "`n[ERR]`n" + (Get-Content $e -Raw -ErrorAction SilentlyContinue) }
            if (-not $t) { $t = "(empty)" }
            if ($t.Length -gt 6000) { $t = $t.Substring($t.Length-6000) }
            Send $ctx $t
        } elseif ($path -eq "/health") {
            Send $ctx "ok"
        } else {
            Send $ctx "usage: /run?c=... | /log?j=..."
        }
    } catch { try { $ctx.Response.StatusCode = 500; $ctx.Response.Close() } catch {} }
}
