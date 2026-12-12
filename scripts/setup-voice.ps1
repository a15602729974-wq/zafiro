# ===============================================================
#  大肥鱼音色 · Windows 一键环境脚本（Zafiro / 大肥鱼 生成）
#  用法：右键「使用 PowerShell 运行」，或在 PowerShell 里：
#     powershell -ExecutionPolicy Bypass -File .\setup-voice.ps1
#  作用：1) 开启 OpenSSH Server（让手机上的 Zafiro 能直接接管）
#        2) 下载 yu01 模型 + YuVoice Studio 工作台
#        3) 校验 SHA256、解压、摆好目录
#        4) 打印本机 IP 和下一步命令
# ===============================================================
$ErrorActionPreference = "Stop"
$root = "C:\Dafeiyu"
New-Item -ItemType Directory -Force -Path $root | Out-Null
Set-Location $root

Write-Host "`n== [1/4] 开启 OpenSSH Server ==" -ForegroundColor Cyan
$cap = Get-WindowsCapability -Online -Name "OpenSSH.Server*"
if ($cap.State -ne "Installed") {
    Write-Host "正在安装 OpenSSH Server ..."
    Add-WindowsCapability -Online -Name "OpenSSH.Server~~~~0.0.1.0" | Out-Null
}
Start-Service sshd
Set-Service -Name sshd -StartupType Automatic
if (-not (Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -DisplayName "OpenSSH Server (sshd)" `
        -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
}
Write-Host "sshd 状态: $((Get-Service sshd).Status)" -ForegroundColor Green

Write-Host "`n== [2/4] 下载模型与工作台（约 4.1 GB，走 ModelScope）==" -ForegroundColor Cyan
$base = "https://www.modelscope.cn/models/seed200/MYSIR_DFY_YU1/resolve/master"
$files = @(
    @{ n = "yu01.pth";                              sha = "736CF9B393E3BD98E1829D443DEBC678A23C527E18C87104964917E7D790B391" },
    @{ n = "yu01_added_IVF902_Flat_nprobe_4_yu01_v2.index"; sha = "BE36478D2E4E6F821F5E72AA4BAA4D09FAAE2378B7DFCEBF52B90F87407BF9E6" }
)
foreach ($f in $files) {
    $out = Join-Path $root $f.n
    if (Test-Path $out) { Write-Host "已存在: $($f.n)" } else {
        Write-Host "下载 $($f.n) ..."
        curl.exe -L --retry 3 --retry-delay 2 -o "$out" "$base/$($f.n)"
    }
    $h = (Get-FileHash $out -Algorithm SHA256).Hash
    if ($h -ne $f.sha) { Write-Host "!! SHA256 不匹配: $($f.n) 实际=$h" -ForegroundColor Red }
    else { Write-Host "校验通过: $($f.n)" -ForegroundColor Green }
}

$studioZip = Join-Path $root "YuVoice-Studio-win64.zip"
if (-not (Test-Path $studioZip)) {
    Write-Host "下载工作台 3.95GB，请耐心等（可中断，重跑会续传/跳过）..."
    curl.exe -L --retry 3 --retry-delay 3 -C - -o "$studioZip" "$base/YuVoice-Studio-1.3.0-win64.zip"
} else { Write-Host "已存在: YuVoice-Studio-win64.zip" }

Write-Host "`n== [3/4] 解压工作台 ==" -ForegroundColor Cyan
$studio = Join-Path $root "studio"
if (-not (Test-Path $studio)) {
    Expand-Archive -Path $studioZip -DestinationPath $studio -Force
} else { Write-Host "已解压过: $studio" }

$exe = Get-ChildItem -Path $studio -Recurse -Filter "YuVoiceStudio.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exe) { $exe = Get-ChildItem -Path $studio -Recurse -Filter "*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 }
if ($exe) {
    $appDir = $exe.DirectoryName
    Write-Host "工作台位置: $appDir"
    $w = Join-Path $appDir "rvc\assets\weights"
    $i = Join-Path $appDir "rvc\logs"
    New-Item -ItemType Directory -Force -Path $w, $i | Out-Null
    Copy-Item (Join-Path $root "yu01.pth") $w -Force
    Copy-Item (Join-Path $root "yu01_added_IVF902_Flat_nprobe_4_yu01_v2.index") $i -Force
    Write-Host "模型已放进: $w" -ForegroundColor Green
    Write-Host "索引已放进: $i" -ForegroundColor Green
} else {
    Write-Host "!! 没找到工作台 exe，请手动看一眼 $studio 解压结果" -ForegroundColor Yellow
}

Write-Host "`n== [4/4] 本机网络信息 ==" -ForegroundColor Cyan
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" } |
    Select-Object IPAddress, InterfaceAlias | Format-Table -AutoSize | Out-String | Write-Host
Write-Host "把上面那个 192.168.x.x 和你的 Windows 用户名/密码发给手机上的大肥鱼。" -ForegroundColor Yellow
Write-Host "sshd 已经在跑，端口 22，手机可以直接连。" -ForegroundColor Green
Write-Host "`n完成后手动双击工作台 exe，点『启动服务』（HTTP 端口 7801）。" -ForegroundColor Yellow
Write-Host "脚本结束。日志: $root\setup-voice.log" -ForegroundColor Cyan
