# ===============================================================
#  大肥鱼音色 · Windows 环境脚本 v3（不装 SSH，只下模型 + 摆好目录）
#  必须：开始菜单搜「终端」→ 右键「以管理员身份运行」
#  用法：powershell -ExecutionPolicy Bypass -File .\setup-voice.ps1
#  设计变更：按用户反馈砍掉 OpenSSH 那一步。手机只需走 HTTP 7801，
#            不需要开 22 端口、也不需要把 Windows 账号密码交给任何 App。
# ===============================================================
$ErrorActionPreference = "Stop"

# --- 0. 前置自查：C 盘空间 + 残留进程 ---
$free = (Get-PSDrive C).Free / 1GB
Write-Host ("C 盘可用: {0:N1} GB" -f $free)
if ($free -lt 12) { Write-Host "!! C 盘不足 12GB，先清一下再跑" -ForegroundColor Red }
Get-Process -Id 29404 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
if (Get-Process -Id 29404 -ErrorAction SilentlyContinue) {
    Write-Host "!! 旧脚本进程 29404 还在（权限不够），请用任务管理器结束它再继续" -ForegroundColor Red
    return
}

$root = "C:\Dafeiyu"
$base = "https://www.modelscope.cn/models/seed200/MYSIR_DFY_YU1/resolve/master"
New-Item -ItemType Directory -Force -Path $root | Out-Null

# --- 1. 模型 + 索引（带 SHA256 校验）---
Write-Host "`n== 下载模型 ==" -ForegroundColor Cyan
$files = @(
    @{ n = "yu01.pth"; sh = "736CF9B393E3BD98E1829D443DEBC678A23C527E18C87104964917E7D790B391" },
    @{ n = "yu01_added_IVF902_Flat_nprobe_4_yu01_v2.index"; sh = "BE36478D2E4E6F821F5E72AA4BAA4D09FAAE2378B7DFCEBF52B90F87407BF9E6" }
)
foreach ($f in $files) {
    $out = Join-Path $root $f.n
    if (-not (Test-Path $out)) { & curl.exe -L --retry 3 -C - -o "$out" "$base/$($f.n)" }
    $h = (Get-FileHash $out -Algorithm SHA256).Hash
    if ($h -ne $f.sh) { throw "SHA256 不匹配: $($f.n) 实际 $h" }
    Write-Host "校验通过: $($f.n)" -ForegroundColor Green
}

# --- 2. 工作台大包（3.95GB，支持续传）---
Write-Host "`n== 下载工作台 3.95GB（断了重跑本脚本即可续传）==" -ForegroundColor Cyan
& curl.exe -L --retry 3 -C - -o "$root\YuVoice-Studio-win64.zip" "$base/YuVoice-Studio-1.3.0-win64.zip"

# --- 3. 解压 + 摆模型 ---
Write-Host "`n== 解压与布局 ==" -ForegroundColor Cyan
$studio = Join-Path $root "studio"
if (-not (Test-Path $studio)) { Expand-Archive "$root\YuVoice-Studio-win64.zip" -DestinationPath $studio -Force }
$exe = Get-ChildItem $studio -Recurse -Filter YuVoiceStudio.exe | Select-Object -First 1
if (-not $exe) { throw "没找到 YuVoiceStudio.exe，去看解压结果: $studio" }
$app = $exe.DirectoryName
New-Item -ItemType Directory -Force -Path "$app\rvc\assets\weights", "$app\rvc\logs" | Out-Null
Copy-Item "$root\yu01.pth" "$app\rvc\assets\weights" -Force
Copy-Item "$root\yu01_added_IVF902_Flat_nprobe_4_yu01_v2.index" "$app\rvc\logs" -Force

# --- 4. 放行 7801 + 打印局域网地址 ---
New-NetFirewallRule -DisplayName "YuVoice 7801" -Direction Inbound -Protocol TCP -LocalPort 7801 -Action Allow -ErrorAction SilentlyContinue | Out-Null
Write-Host "`n== 网络 ==" -ForegroundColor Cyan
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" } |
    Format-Table IPAddress, InterfaceAlias -AutoSize | Out-String | Write-Host
Write-Host "工作台: $app" -ForegroundColor Green
Write-Host ""
Write-Host "下一步：" -ForegroundColor Yellow
Write-Host "  1) 双击 $app\YuVoiceStudio.exe，选模型 yu01，点「启动服务」"
Write-Host "  2) 确认监听地址（关键！只绑 127.0.0.1 的话手机连不上）："
Write-Host "     netstat -ano | findstr :7801"
Write-Host "  3) 把上面那个 192.168.x.x + 7801 转发给手机上的 Zafiro"
