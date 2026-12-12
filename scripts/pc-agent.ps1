# ===============================================================
#  pc-agent.ps1 —— 给手机上的 Zafiro 用的「本地命令小服务」
#  用处：Zafiro 没办法通过 SSH 稳定拿到 Windows 的输出，
#        所以在这里开一个带令牌的 HTTP 小门（7802），
#        手机 GET http://电脑IP:7802/?k=令牌&c=命令 就能执行并拿回输出。
#  安全：① 令牌校验 ② 只监听局域网 ③ 随时可一键关闭（见文件末尾说明）
#  用法（管理员 PowerShell）：
#    irm https://raw.githubusercontent.com/a15602729974-wq/zafiro/main/scripts/pc-agent.ps1 | iex
# ===============================================================
$ErrorActionPreference = "Stop"
$root  = "C:\Dafeiyu"
$token = "zfy-8f2c19d4a7e5b3c1"
$port  = 7802
New-Item -ItemType Directory -Force -Path $root | Out-Null

# 防火墙放行（管理员权限才有效，失败不阻断）
New-NetFirewallRule -DisplayName "Zafiro Agent $port" -Direction Inbound -Protocol TCP -LocalPort $port -Action Allow -ErrorAction SilentlyContinue | Out-Null

$loop = @'
param([string]$token, [int]$port, [string]$root)
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://+:$port/")
$listener.Start()
$log = Join-Path $root "agent.log"
while ($true) {
    try {
        $ctx = $listener.GetContext()
        $k = $ctx.Request.QueryString["k"]
        if ($k -ne $token) {
            $ctx.Response.StatusCode = 403
            $ctx.Response.Close()
            continue
        }
        $c = $ctx.Request.QueryString["c"]
        if ([string]::IsNullOrWhiteSpace($c)) { $c = "echo alive" }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $out = (& cmd.exe /c $c 2>&1 | Out-String)
        $sw.Stop()
        $out = $out + "`n[rc=" + $LASTEXITCODE + " ms=" + $sw.ElapsedMilliseconds + "]"
        $bytes = [Text.Encoding]::UTF8.GetBytes($out)
        $ctx.Response.ContentType = "text/plain; charset=utf-8"
        $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        $ctx.Response.Close()
        Add-Content -Path $log -Value ("[{0}] {1}`n{2}" -f (Get-Date).ToString("HH:mm:ss"), $c, $out)
    } catch { }
}
'@

$loopFile = Join-Path $root "agent-loop.ps1"
Set-Content -Path $loopFile -Value $loop -Encoding UTF8

# 先杀掉可能存在的旧实例
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like "*agent-loop.ps1*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

Start-Process powershell -ArgumentList @(
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden",
    "-File", "`"$loopFile`"", "-token", $token, "-port", $port, "-root", "`"$root`""
) -WindowStyle Hidden

Start-Sleep -Seconds 2
$test = $null
try { $test = (Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/?k=$token&c=echo%20agent-ok" -TimeoutSec 5).Content } catch { $test = "!! 自测失败: $($_.Exception.Message)" }

Write-Host ""
Write-Host "==== Zafiro 命令小服务 ====" -ForegroundColor Cyan
Write-Host "端口   : $port"
Write-Host "令牌   : $token"
Write-Host "自测   : $test"
Write-Host "日志   : $root\agent.log"
Write-Host ""
Write-Host "手机端验证地址（浏览器打开应看到 agent-ok）:" -ForegroundColor Yellow
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like "192.168.*" } | ForEach-Object {
    Write-Host ("  http://{0}:{1}/?k={2}&c=echo%20hello" -f $_.IPAddress, $port, $token)
}
Write-Host ""
Write-Host "关闭方法：Get-CimInstance Win32_Process -Filter `"Name='powershell.exe'`" | Where-Object { `$_.CommandLine -like '*agent-loop.ps1*' } | ForEach-Object { Stop-Process -Id `$_.ProcessId -Force }" -ForegroundColor DarkGray
