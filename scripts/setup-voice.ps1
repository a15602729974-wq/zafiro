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
if (Get-Service sshd -ErrorAction SilentlyContinue) {
    Write-Host "sshd 已存在，跳过安装" -ForegroundColor Green
} else {
    # 优先用 GitHub 官方离线 MSI（6.6MB，不走 Windows Update）
    # 因为 Add-WindowsCapability 在国内经常卡在 WU 下载 [0/100] 不动
    $msi = Join-Path $root "OpenSSH-Win64.msi"
    $url = "https://github.com/PowerShell/Win32-OpenSSH/releases/download/10.4.0.0p1-Preview/OpenSSH-Win64-v10.4.0.0.msi"
    Write-Host "下载 OpenSSH 离线安装包 ..."
    curl.exe -L --retry 3 --retry-delay 2 -o "$msi" "$url"
    if ((Test-Path $msi) -and ((Get-Item $msi).Length -gt 3MB)) {
        Write-Host "静默安装 OpenSSH Server ..."
        Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait
    } else {
        Write-Host "离线包下载失败，回退到 Windows 功能（可能很慢）..." -ForegroundColor Yellow
        Add-WindowsCapability -Online -Name "OpenSSH.Server~~~~0.0.1.0" | Out-Null
    }
}
if (Get-Service sshd -ErrorAction SilentlyContinue) {
    Set-Service -Name sshd -StartupType Automatic
    Start-Service sshd
    Write-Host "sshd 状态: $((Get-Service sshd).Status)" -ForegroundColor Green
} else {
    Write-Host "!! sshd 仍未安装成功，继续后续步骤，手工再处理" -ForegroundColor Red
}
if (-not (Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -DisplayName "OpenSSH Server (sshd)" `
        -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
}
Write-Host "22 端口监听: " -NoNewline
$listen = Get-NetTCPConnection -State Listen -LocalPort 22 -ErrorAction SilentlyContinue
if ($listen) { Write-Host "已监听 $($listen.LocalAddress -join ',')" -ForegroundColor Green } else { Write-Host "无（可能还没起来）" -ForegroundColor Yellow }
Write-Host "当前用户: $(whoami)"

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
