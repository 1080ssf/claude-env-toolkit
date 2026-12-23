@echo off
setlocal
set "CLAUDE_TOOLKIT_SELF=%~f0"
set "CLAUDE_TOOLKIT_HOME=%~dp0"
set "CLAUDE_TOOLKIT_ACTION=%~1"
if not defined CLAUDE_TOOLKIT_ACTION set "CLAUDE_TOOLKIT_ACTION=Run"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "try { $text=[IO.File]::ReadAllText($env:CLAUDE_TOOLKIT_SELF,[Text.Encoding]::UTF8); $marker=('#=='+'CLAUDE_TOOLKIT_POWERSHELL'+'=='); $offset=$text.IndexOf($marker); if($offset -lt 0){throw 'Missing payload'}; & ([ScriptBlock]::Create($text.Substring($offset+$marker.Length))) -Action $env:CLAUDE_TOOLKIT_ACTION } catch { Write-Host 'Toolkit could not start. Check the file and Windows PowerShell.'; exit 1 }"
set "CLAUDE_TOOLKIT_RESULT=%ERRORLEVEL%"
if not "%CLAUDE_TOOLKIT_RESULT%"=="0" pause
exit /b %CLAUDE_TOOLKIT_RESULT%
#==CLAUDE_TOOLKIT_POWERSHELL==
param(
    [ValidateSet('Run','Cleanup','Configure','Verify','Library')]
    [string]$Action = 'Run'
)
$script:EntryFile = if ($env:CLAUDE_TOOLKIT_SELF) { $env:CLAUDE_TOOLKIT_SELF } else { $PSCommandPath }

$script:StageSources = @{

1 = @'
param([switch]$Integrated)
function Read-CleanupAnswer([string]$Question) {
    while ($true) {
        $answer = Read-Host ($Question + '（Y/N）')
        if ($null -eq $answer) { return $false }
        if ($answer.Trim() -ieq 'Y') { return $true }
        if ($answer.Trim() -ieq 'N') { return $false }
        if ([Console]::IsInputRedirected -and $answer -eq '') { return $false }
        Write-Host '请输入 Y 或 N。' -ForegroundColor Yellow
    }
}

function Select-CleanupTargets($Items) {
    $codeTags = @('Dir_CLI_UserClaude','Dir_CLI_AppDataCode','Dir_CLI_LocalCode','Dir_IDE_VSCodeClaude','File_CLI_ConfigJson','File_CLI_History','File_CLI_Stats','File_CLI_Session')
    $desktopTags = @('Dir_AppData_Claude','Dir_Local_Claude','Dir_Desktop_Updater','Dir_CLI_AppDataClaude','Dir_CLI_LocalClaude')
    while ($true) {
        Write-Host ''
        Write-Host '选择需要清理的扫描项目：' -ForegroundColor Cyan
        Write-Host '  A：全部清理'
        Write-Host '  C：选择 Claude Code 项目；D：选择桌面版项目'
        Write-Host '  也可输入上方项目序号，例如 1,3,5；0：取消本阶段清理'
        $answer = Read-Host '请输入清理范围'
        if ($null -eq $answer -or ([Console]::IsInputRedirected -and $answer -eq '')) { return @() }
        $answer = $answer.Trim()
        if ($answer -eq '0') { return @() }
        if ($answer -ieq 'A' -or $answer -eq '全部') { $selected = @($Items) }
        elseif ($answer -ieq 'C') { $selected = @($Items | Where-Object {$_.DescTag -in $codeTags}) }
        elseif ($answer -ieq 'D') { $selected = @($Items | Where-Object {$_.DescTag -in $desktopTags}) }
        else {
            $numbers = @($answer -split '[,，\s]+' | Where-Object {$_ -ne ''})
            $indexes = @(); $valid = $numbers.Count -gt 0
            foreach ($number in $numbers) {
                $index = 0
                if (-not [int]::TryParse($number,[ref]$index) -or $index -lt 1 -or $index -gt $Items.Count) { $valid = $false; break }
                if ($index -notin $indexes) { $indexes += $index }
            }
            if (-not $valid) { Write-Host '序号无效，请从扫描清单中重新选择。' -ForegroundColor Yellow; continue }
            $selected = @($indexes | ForEach-Object {$Items[$_ - 1]})
        }
        if (-not $selected.Count) { Write-Host '当前扫描清单中没有这类项目，请重新选择或输入 0。' -ForegroundColor Yellow; continue }
        Write-Host ('本次已选择 ' + $selected.Count + ' 项：') -ForegroundColor Cyan
        foreach ($item in $selected) { Write-Host ('  ' + $item.Target) }
        Write-Host '此选择控制上方扫描清单中的项目；原脚本后续的 MachineGuid 重置和 DNS 刷新仍照常执行。' -ForegroundColor Yellow
        return $selected
    }
}

# 1. Elevate Process to Administrator
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[*] 正在请求管理员权限……" -ForegroundColor Yellow;
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs;
    exit;
}

Clear-Host;
Write-Host "==================================================" -ForegroundColor Cyan;
Write-Host "第一阶段：Claude 环境全盘检测和清理" -ForegroundColor Cyan;
Write-Host "==================================================";


Write-Host '本阶段先判断是否需要清理；选择 Y 后扫描原脚本列出的目录、配置文件、临时文件、凭据和注册表，再由你选择项目并确认清理。' -ForegroundColor Gray
if (-not (Read-CleanupAnswer '是否曾被封号，或者曾在不良环境下使用过 Claude？')) {
    Write-Host '已选择 N，跳过第一阶段的扫描和清理。' -ForegroundColor Yellow
    return
}
# 2. Comprehensive Scan Targets Matrix
$userHome = [string]$env:USERPROFILE;
$appData = [string]$env:APPDATA;
$localAppData = [string]$env:LOCALAPPDATA;
$tempDir = [System.IO.Path]::GetTempPath();

$dirsToScan = @(
    @([System.IO.Path]::Combine($appData, "Claude"), "Dir_AppData_Claude"),
    @([System.IO.Path]::Combine($localAppData, "Claude"), "Dir_Local_Claude"),
    @([System.IO.Path]::Combine($localAppData, "Anthropic"), "Dir_Local_Anthropic"),
    @([System.IO.Path]::Combine($appData, "Anthropic"), "Dir_Desktop_AnthropicRoam"),
    @([System.IO.Path]::Combine($localAppData, "Claude-Updater"), "Dir_Desktop_Updater"),
    @([System.IO.Path]::Combine($localAppData, "Crashpad"), "Dir_Electron_Crashpad"),
    @([System.IO.Path]::Combine($userHome, ".claude"), "Dir_CLI_UserClaude"),
    @([System.IO.Path]::Combine($appData, "claude-code"), "Dir_CLI_AppDataCode"),
    @([System.IO.Path]::Combine($localAppData, "claude-code"), "Dir_CLI_LocalCode"),
    @([System.IO.Path]::Combine($appData, "claude"), "Dir_CLI_AppDataClaude"),
    @([System.IO.Path]::Combine($localAppData, "claude"), "Dir_CLI_LocalClaude"),
    @([System.IO.Path]::Combine($appData, "Code\User\globalStorage\anthropic.claude-code"), "Dir_IDE_VSCodeClaude"),
    @([System.IO.Path]::Combine($userHome, ".cache\claude"), "Dir_CLI_Cache"),
    @([System.IO.Path]::Combine($localAppData, "claude-cli-nodejs"), "Dir_CLI_McpLogs"),
    @([System.IO.Path]::Combine($env:ProgramData, "Claude"), "Dir_Desktop_ProgramData"),
    @([System.IO.Path]::Combine($localAppData, "AnthropicClaude"), "Dir_Desktop_Squirrel"),
    @([System.IO.Path]::Combine($localAppData, "Claude-3p"), "Dir_Desktop_3p"),
    @([System.IO.Path]::Combine($appData, "Claude-3p"), "Dir_Desktop_3pRoam"),
    @([System.IO.Path]::Combine($localAppData, "Claude-Data"), "Dir_Desktop_Data"),
    @([System.IO.Path]::Combine($userHome, ".local\share\claude"), "Dir_CLI_NativeShare")
);
# MSIX 沙盒数据目录（通配扫描）
try {
    $pkgRoot = [System.IO.Path]::Combine($localAppData, "Packages");
    if ([System.IO.Directory]::Exists($pkgRoot)) {
        foreach ($pkg in [System.IO.Directory]::GetDirectories($pkgRoot, "Claude*")) {
            $dirsToScan += ,@($pkg, "Dir_Desktop_Msix");
        }
        foreach ($pkg in [System.IO.Directory]::GetDirectories($pkgRoot, "Anthropic*")) {
            $dirsToScan += ,@($pkg, "Dir_Desktop_Msix");
        }
    }
} catch {}

$filesToScan = @(
    @([System.IO.Path]::Combine($userHome, ".claude.json"), "File_CLI_ConfigJson"),
    @([System.IO.Path]::Combine($userHome, ".claude_history"), "File_CLI_History"),
    @([System.IO.Path]::Combine($userHome, ".claude_stats"), "File_CLI_Stats"),
    @([System.IO.Path]::Combine($userHome, ".anthropic_session"), "File_CLI_Session"),
    @([System.IO.Path]::Combine($userHome, ".claude.json.backup"), "File_CLI_ConfigBackup"),
    @([System.IO.Path]::Combine($userHome, ".local\bin\claude.exe"), "File_CLI_NativeBin"),
    @([System.IO.Path]::Combine($localAppData, "Microsoft\WindowsApps\Claude.exe"), "File_Desktop_Alias")
);

$regToScan = @(
    "HKCU:\Software\Anthropic",
    "HKCU:\Software\Claude",
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Claude",
    "HKCU:\Software\Classes\claude"
);

$foundItems = @();

# Scan Directories
for ($i = 0; $i -lt $dirsToScan.Count; $i++) {
    $p =$dirsToScan[$i][0];$tag = $dirsToScan[$i][1];
    if ([System.IO.Directory]::Exists($p)) {$obj = New-Object PSObject;
        $obj | Add-Member -MemberType NoteProperty -Name "CatTag" -Value "Cat_Dir";
        $obj | Add-Member -MemberType NoteProperty -Name "Target" -Value $p;
        $obj | Add-Member -MemberType NoteProperty -Name "Action" -Value "Remove-Dir";
        $obj | Add-Member -MemberType NoteProperty -Name "DescTag" -Value $tag;
        $foundItems +=$obj;
    }
}

# Scan Files
for ($f = 0; $f -lt $filesToScan.Count; $f++) {
    $fp =$filesToScan[$f][0];$ftag = $filesToScan[$f][1];
    if ([System.IO.File]::Exists($fp)) {$obj = New-Object PSObject;
        $obj | Add-Member -MemberType NoteProperty -Name "CatTag" -Value "Cat_File";
        $obj | Add-Member -MemberType NoteProperty -Name "Target" -Value $fp;
        $obj | Add-Member -MemberType NoteProperty -Name "Action" -Value "Remove-File";
        $obj | Add-Member -MemberType NoteProperty -Name "DescTag" -Value $ftag;
        $foundItems +=$obj;
    }
}

# Scan Temp Directory
try {
    $tMatches = @([System.IO.Directory]::GetFileSystemEntries($tempDir, "*claude*"));
    for ($t = 0; $t -lt $tMatches.Count; $t++) {
        $entry =$tMatches[$t];$isD = [System.IO.Directory]::Exists($entry);$obj = New-Object PSObject;
        $obj | Add-Member -MemberType NoteProperty -Name "CatTag" -Value $(if ($isD) { "Cat_TempDir" } else { "Cat_TempFile" });
        $obj | Add-Member -MemberType NoteProperty -Name "Target" -Value $entry;
        $obj | Add-Member -MemberType NoteProperty -Name "Action" -Value $(if ($isD) { "Remove-Dir" } else { "Remove-File" });
        $obj | Add-Member -MemberType NoteProperty -Name "DescTag" -Value "Desc_TempRuntime";
        $foundItems +=$obj;
    }
} catch {}

# Scan Windows Credential Manager
try {
    $credOut = @(cmdkey.exe /list);
    for ($c = 0; $c -lt$credOut.Count; $c++) {$line = [string]$credOut[$c];
        if ($line.IndexOf("claude", [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or 
            $line.IndexOf("anthropic", [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $parts =$line.Split("=");
            $targetVal = if ($parts.Count -gt 1) {$parts[1].Trim() } else { "Claude_Credential" };
            $obj = New-Object PSObject;
            $obj | Add-Member -MemberType NoteProperty -Name "CatTag" -Value "Cat_Cred";
            $obj | Add-Member -MemberType NoteProperty -Name "Target" -Value $targetVal;
            $obj | Add-Member -MemberType NoteProperty -Name "Action" -Value "Delete-Cred";
            $obj | Add-Member -MemberType NoteProperty -Name "DescTag" -Value "Desc_Credential";
            $foundItems +=$obj;
        }
    }
} catch {}

# Scan Registry
for ($r = 0; $r -lt$regToScan.Count; $r++) {$rk = $regToScan[$r];
    if (Test-Path -LiteralPath $rk) {$obj = New-Object PSObject;
        $obj | Add-Member -MemberType NoteProperty -Name "CatTag" -Value "Cat_Reg";
        $obj | Add-Member -MemberType NoteProperty -Name "Target" -Value $rk;
        $obj | Add-Member -MemberType NoteProperty -Name "Action" -Value "Remove-Reg";
        $obj | Add-Member -MemberType NoteProperty -Name "DescTag" -Value "Desc_Registry";
        $foundItems +=$obj;
    }
}

# 3. Dynamic Text Mapping
function Get-TextFromTag($tag) {
    if ($tag -eq "Dir_CLI_Cache") { return "Claude Code 更新下载暂存区"; }
    if ($tag -eq "Dir_CLI_McpLogs") { return "MCP 服务器日志（按项目存放）"; }
    if ($tag -eq "Dir_Desktop_ProgramData") { return "桌面版 Cowork 服务日志"; }
    if ($tag -eq "Dir_Desktop_Squirrel") { return "桌面版 Squirrel 安装目录"; }
    if ($tag -eq "Dir_Desktop_3p" -or $tag -eq "Dir_Desktop_3pRoam") { return "桌面版 Claude-3p 数据（含 ant-did 设备标识）"; }
    if ($tag -eq "Dir_Desktop_Data") { return "桌面版 Claude-Data 数据目录"; }
    if ($tag -eq "Dir_Desktop_Msix") { return "桌面版 MSIX 沙盒数据"; }
    if ($tag -eq "Dir_CLI_NativeShare") { return "Claude Code 原生安装程序本体"; }
    if ($tag -eq "File_CLI_ConfigBackup") { return "claude.json 旧备份（含 deviceId）"; }
    if ($tag -eq "File_CLI_NativeBin") { return "Claude Code 原生启动程序"; }
    if ($tag -eq "File_Desktop_Alias") { return "WindowsApps 命令别名"; }
    if ($tag -eq "Cat_Dir") { return '持久化目录'; }
    if ($tag -eq "Cat_File") { return '配置文件'; }
    if ($tag -eq "Cat_TempDir") { return '临时目录'; }
    if ($tag -eq "Cat_TempFile") { return '临时文件'; }
    if ($tag -eq "Cat_Cred") { return '系统凭据'; }
    if ($tag -eq "Cat_Reg") { return '注册表项'; }

    if ($tag -eq "Dir_AppData_Claude") { return '【连坐元凶】 machine-id 硬件指纹、Local State 加密种子 与 Cookies'; }
    if ($tag -eq "Dir_Local_Claude") { return '桌面端安装包、本地 Cache 与 GPU 渲染缓存'; }
    if ($tag -eq "Dir_Local_Anthropic" -or $tag -eq "Dir_Desktop_AnthropicRoam") { return 'Anthropic 环境标识与遥测目录'; }
    if ($tag -eq "Dir_Desktop_Updater") { return '桌面端后台静默更新下载缓存'; }
    if ($tag -eq "Dir_Electron_Crashpad") { return 'Electron 崩溃转储 Dump 日志'; }
    if ($tag -eq "Dir_CLI_UserClaude") { return '【CLI 连坐元凶】 Claude Code 本地认证、会话与项目上下文'; }
    if ($tag -eq "Dir_CLI_AppDataCode" -or $tag -eq "Dir_CLI_LocalCode") { return 'Claude Code 配置与本地执行状态'; }
    if ($tag -eq "Dir_CLI_AppDataClaude" -or $tag -eq "Dir_CLI_LocalClaude") { return 'Claude CLI 漫游缓存'; }
    if ($tag -eq "Dir_IDE_VSCodeClaude") { return 'VS Code 插件中的 Claude 持久化状态'; }
    if ($tag -eq "File_CLI_ConfigJson") { return '【CLI 连坐元凶】 deviceId 匿名设备指纹与 userId'; }
    if ($tag -eq "File_CLI_History" -or $tag -eq "File_CLI_Stats" -or $tag -eq "File_CLI_Session") { return 'Claude CLI 命令行输全历史与统计'; }
    if ($tag -eq "Desc_TempRuntime") { return '运行时生成的 IPC 管道、锁文件或安装日志'; }
    if ($tag -eq "Desc_Credential") { return 'Windows 凭据管理器中的 Auth Token'; }
    if ($tag -eq "Desc_Registry") { return '系统注册表中的安装元数据'; }

    return "Claude 相关资源";
}

# 4. Display Scan Result
Write-Host "";
# "正在全盘扫描 machine-id 硬件指纹、deviceId 以及所有残留痕迹..."
Write-Host ("[+] " + '正在全盘扫描 machine-id 硬件指纹、deviceId 以及所有残留痕迹...') -ForegroundColor Yellow;
Start-Sleep -Milliseconds 600;

if ($foundItems.Count -eq 0) {
    Write-Host "`n--------------------------------------------------" -ForegroundColor Green;
    Write-Host '检测完成：未发现任何 Claude 的残留文件，环境非常纯净！' -ForegroundColor Green;
    Write-Host "--------------------------------------------------" -ForegroundColor Green;
    Write-Host "";
    if (-not $Integrated) { Read-Host '按回车键退出...'; }
    exit;
}

Write-Host "";
Write-Host ('共检测到 ' + $foundItems.Count + ' 项相关残留痕迹（含 machine-id 连坐物）：') -ForegroundColor Magenta;
Write-Host "--------------------------------------------------" -ForegroundColor DarkGray;

for ($idx = 0; $idx -lt $foundItems.Count; $idx++) {
    $it = $foundItems[$idx];
    $cName = Get-TextFromTag $it.CatTag;
    $dText = Get-TextFromTag $it.DescTag;
    Write-Host ("[" + ($idx + 1) + "] [" + $cName + "] " + $it.Target) -ForegroundColor White;
    Write-Host ("    " + '用途说明：' + " " + $dText) -ForegroundColor $(if ($dText -like "*连坐*") { "Yellow" } else { "Gray" });
}
Write-Host "--------------------------------------------------" -ForegroundColor DarkGray;

$foundItems = @(Select-CleanupTargets $foundItems)
if ($foundItems.Count -eq 0) {
    Write-Host '已取消本阶段清理。' -ForegroundColor Yellow
    return
}
# 5. Risk Warnings & Browser Notice (Fixed Typos & Expanded Domains)
Write-Host "";
# "================== [ 重要风险与清理后果警告 ] =================="
Write-Host ("================== [ " + '重要风险与清理后果警告' + " ] ==================") -ForegroundColor Red;
# "[!] 全量删除后的直接影响："
Write-Host ("[!] " + '全量删除后的直接影响：') -ForegroundColor Yellow;

# " 1. 终端与 CLI：所有 Claude Code 本地项目会话上下文、历史记录将丢失，且须重新授权登录。"
Write-Host (" 1. " + '终端与 CLI：所有 Claude Code 本地项目会话上下文、历史记录将丢失，且须重新授权登录。') -ForegroundColor White;
# " 2. 自定义配置：~/.claude.json 中的全局 MCP 服务器配置将被抹除。"
Write-Host (" 2. " + '自定义配置：~/.claude.json 中的全局 MCP 服务器配置将被抹除。') -ForegroundColor White;
# " 3. 桌面端软件：清除本地 machine-id 与离线草稿，下次开启须重新登录（云端历史对话不受影响）。"
Write-Host (" 3. " + '桌面端软件：清除本地 machine-id 与离线草稿，下次开启须重新登录（云端历史对话不受影响）。') -ForegroundColor White;
# " 4. 物理指纹重置：自动重置底层 MachineGuid 为新随机值，斩断历史设备连坐。"
Write-Host (" 4. " + '物理指纹重置：自动重置底层 MachineGuid 为新随机值，斩断历史设备连坐。') -ForegroundColor White;

Write-Host "";
# "[!] 安全备份建议："
Write-Host ("[!] " + '安全备份建议：') -ForegroundColor Yellow;
# " - 若有重要 MCP 配置，请手动备份 ~/.claude.json 中的 mcpServers 字典（切勿备份 deviceId / userId 等指纹）。"
Write-Host (" - " + '若有重要 MCP 配置，请手动备份 ~/.claude.json 中的 mcpServers 字典（切勿备份 deviceId / userId 等指纹）。') -ForegroundColor Cyan;

Write-Host "";
# "[!] 浏览器端与全域清理必读提醒："
Write-Host ("[!] " + '浏览器端与全域清理必读提醒：') -ForegroundColor Yellow;
# " - 本工具仅清理本地客户端与系统底层。若曾使用浏览器访问，请进入设置 -> 权限与网站数据，分别搜索并全量清理："
Write-Host (" - " + '本工具仅清理本地客户端与系统底层。若曾使用浏览器访问，请进入设置 -> 权限与网站数据，分别搜索并全量清理：') -ForegroundColor Cyan;
# "   1. 官方全前缀主域名：claude.ai (*.claude.ai) 以及 anthropic.com (*.anthropic.com)"
Write-Host ("   1. " + '官方全前缀主域名：claude.ai (*.claude.ai) 以及 anthropic.com (*.anthropic.com)') -ForegroundColor White;
# "   2. 关键第三方风控遥测：statsig (*.statsig.com)、sentry.io 以及 datadoghq"
Write-Host ("   2. " + '关键第三方风控遥测：statsig (*.statsig.com)、sentry.io 以及 datadoghq') -ForegroundColor White;
Write-Host "==================================================================" -ForegroundColor Red;

# 6. Interactive Prompt
Write-Host "";
# "是否已知晓以上后果并立即执行全量深度清理？(y/n)"
$promptText = "是否已知晓以上后果，并确认清理所选项目？（Y/N）";
$userChoice = Read-Host $promptText;

if ($userChoice -ne "y" -and $userChoice -ne "Y") {
    Write-Host "";
    Write-Host ("[!] " + '用自取消操作，未对上述项目进行任何修改。') -ForegroundColor Yellow;
    Write-Host "";
    if (-not $Integrated) { Read-Host '按回车键退出...'; }
    exit;
}

# 7. Execute Deep Purge & Machine ID Spoofing
Write-Host "";
Write-Host ("[*] " + '正在强制终止执行中的 Claude 进程...') -ForegroundColor Yellow;
Stop-Process -Name "Claude" -Force -ErrorAction SilentlyContinue;
Stop-Process -Name "claude" -Force -ErrorAction SilentlyContinue;
# 停止 Cowork 服务，避免文件占用导致删除失败
try {
    $coworkSvc = Get-Service -Name "CoworkVMService" -ErrorAction SilentlyContinue;
    if ($coworkSvc -and $coworkSvc.Status -eq "Running") {
        Stop-Service -Name "CoworkVMService" -Force -ErrorAction SilentlyContinue;
        Write-Host " [OK] 已停止 CoworkVMService 服务" -ForegroundColor Green;
    }
} catch {}
# VS Code 扩展提醒：扩展还在会重新创建 ~/.claude
try {
    $extRoot = [System.IO.Path]::Combine($userHome, ".vscode\extensions");
    if ([System.IO.Directory]::Exists($extRoot)) {
        $exts = @([System.IO.Directory]::GetDirectories($extRoot, "anthropic.claude-code*"));
        if ($exts.Count -gt 0) {
            Write-Host " [!] 检测到 VS Code Claude Code 扩展仍安装中，清理后它可能重新创建 ~/.claude，建议在 VS Code 中卸载该扩展" -ForegroundColor Yellow;
        }
    }
} catch {}
Start-Sleep -Seconds 1;

Write-Host ("[*] " + '正在执行全量深度清除...') -ForegroundColor Yellow;

for ($delIdx = 0; $delIdx -lt $foundItems.Count; $delIdx++) {
    $actionItem = $foundItems[$delIdx];
    $tgt = $actionItem.Target;

    try {
        if ($actionItem.Action -eq "Remove-Dir") {
            Remove-Item -LiteralPath $tgt -Recurse -Force -ErrorAction Stop;
            Write-Host (" [OK] " + '已删除目录：' + " " + $tgt) -ForegroundColor Green;
        } elseif ($actionItem.Action -eq "Remove-File") {
            Remove-Item -LiteralPath $tgt -Force -ErrorAction Stop;
            Write-Host (" [OK] " + '已删除文件：' + " " + $tgt) -ForegroundColor Green;
        } elseif ($actionItem.Action -eq "Delete-Cred") {
            cmdkey.exe /delete:$tgt | Out-Null;
            Write-Host (" [OK] " + '已清除Windows凭据：' + " " + $tgt) -ForegroundColor Green;
        } elseif ($actionItem.Action -eq "Remove-Reg") {
            Remove-Item -LiteralPath $tgt -Recurse -Force -ErrorAction Stop;
            Write-Host (" [OK] " + '已清理注册表项：' + " " + $tgt) -ForegroundColor Green;
        }
    } catch {
        Write-Host (" [!] 处理失败：" + $tgt + "（原因：" + $_.Exception.Message + "）") -ForegroundColor Red;
    }
}

# 8. Hardware GUID Spoofing (Reset Windows MachineGuid to new random UUID)
try {
    $cryptoPath = "HKLM:\SOFTWARE\Microsoft\Cryptography";
    $oldGuid = (Get-ItemProperty -Path $cryptoPath -Name "MachineGuid" -ErrorAction SilentlyContinue).MachineGuid;
    $newGuid = [System.Guid]::NewGuid().ToString();
    Set-ItemProperty -Path $cryptoPath -Name "MachineGuid" -Value $newGuid -Force -ErrorAction Stop;
    Write-Host (" [OK] " + '已重置Windows底层 MachineGuid：' + " " + $newGuid) -ForegroundColor Green;
} catch {
    Write-Host " [!] 重置 MachineGuid 失败：$_" -ForegroundColor Yellow;
}

# Flush Local DNS Resolver Cache
Clear-DnsClientCache;
Write-Host (" [OK] " + '已刷新本地 DNS 解析缓存') -ForegroundColor Green;

Write-Host "`n==================================================" -ForegroundColor Cyan;
Write-Host '全量清理与新机伪装完成！机器物理 MachineGuid 已变更，历史连坐凭据彻底断绝。' -ForegroundColor Green;
Write-Host "==================================================";
if (-not $Integrated) { Read-Host '按回车键退出...'; }
'@

2 = @'
param([switch]$Integrated)

# 1. 检查并请求管理员权限
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[*] 正在请求管理员权限..." -ForegroundColor Yellow;
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs;
    exit;
}

Clear-Host;
Write-Host "==================================================" -ForegroundColor Cyan;
Write-Host "第二阶段：当前环境配置" -ForegroundColor Cyan;
Write-Host "本阶段按原有顺序完成时区、地区、语言、网络与浏览器策略，以及 Claude 快捷方式的整组配置。" -ForegroundColor Gray;
Write-Host "==================================================";

# 2. 查询公网出口信息（延长超时并重试）
$ipInfo =$null;
$maxRetries = 2;
$retryDelaySec = 2;
$timeoutSec = 15;

for ($attempt = 1; $attempt -le $maxRetries; $attempt++) {
    try {
        Write-Host ("[+] 正在查询代理出口 IP（第 " + $attempt + "/" + $maxRetries + " 次）...") -ForegroundColor Gray;
        $ipInfo = Invoke-RestMethod -Uri "http://ip-api.com/json/?fields=status,message,country,countryCode,city,timezone,offset,query,isp" -TimeoutSec ($timeoutSec) -ErrorAction Stop;
        if ($ipInfo.status -eq "success") { break; }
    } catch {
        if ($attempt -lt$maxRetries) {
            Write-Host "[!] 网络连接尚未就绪，2 秒后重试..." -ForegroundColor Yellow;
            Start-Sleep -Seconds ($retryDelaySec);
        } else {
            Write-Host "[失败] 无法获取出口 IP。请确认 TUN 模式或 VPN 已启用。" -ForegroundColor Red;
            Write-Host "错误详情：$_" -ForegroundColor DarkGray;
            if (-not $Integrated) { Read-Host "按回车键退出..."; }
            exit;
        }
    }
}

Write-Host "[+] 出口 IP      ：$($ipInfo.query)" -ForegroundColor Green;
Write-Host "[+] 出口地区     ：$($ipInfo.country) ($($ipInfo.countryCode)) - $($ipInfo.city)" -ForegroundColor Green;
Write-Host "[+] 网络运营商   ：$($ipInfo.isp)" -ForegroundColor Green;
Write-Host "[+] 出口时区     ：$($ipInfo.timezone)" -ForegroundColor Green;
Write-Host "--------------------------------------------------";

# 3. 根据出口信息自动同步系统时区
$ianaMap = @{
    "America/Vancouver"    = "Pacific Standard Time";
    "America/Los_Angeles"  = "Pacific Standard Time";
    "America/Tijuana"      = "Pacific Standard Time";
    "America/Edmonton"     = "Mountain Standard Time";
    "America/Denver"       = "Mountain Standard Time";
    "America/Phoenix"      = "US Mountain Standard Time";
    "America/Chicago"      = "Central Standard Time";
    "America/Winnipeg"     = "Central Standard Time";
    "America/New_York"     = "Eastern Standard Time";
    "America/Toronto"      = "Eastern Standard Time";
    "America/Montreal"     = "Eastern Standard Time";
    "America/Halifax"      = "Atlantic Standard Time";
    "Asia/Singapore"       = "Singapore Standard Time";
    "Asia/Taipei"          = "Taipei Standard Time";
    "Asia/Tokyo"           = "Tokyo Standard Time";
    "Asia/Seoul"           = "Korea Standard Time";
    "Australia/Sydney"     = "AUS Eastern Standard Time";
    "Australia/Melbourne"  = "AUS Eastern Standard Time";
    "Australia/Perth"      = "W. Australia Standard Time";
    "Europe/London"        = "GMT Standard Time";
    "Europe/Dublin"        = "GMT Standard Time";
    "Europe/Berlin"        = "W. Europe Standard Time";
    "Europe/Paris"         = "Romance Standard Time";
    "Europe/Amsterdam"     = "W. Europe Standard Time";
    "Europe/Frankfurt"     = "W. Europe Standard Time";
    "Europe/Rome"          = "W. Europe Standard Time";
    "Europe/Madrid"        = "Romance Standard Time";
    "Europe/Warsaw"        = "Central European Standard Time";
    "Europe/Prague"        = "Central Europe Standard Time";
    "Europe/Stockholm"     = "W. Europe Standard Time";
};

$targetTzId = $ianaMap[$ipInfo.timezone];

if (-not $targetTzId) {$nowUtc = [DateTime]::UtcNow;
    $allTz = @([System.TimeZoneInfo]::GetSystemTimeZones());
    $matched =$null;

    for ($i = 0; $i -lt$allTz.Count; $i++) {$tz = $allTz[$i];
        if ($tz.GetUtcOffset($nowUtc).TotalSeconds -eq$ipInfo.offset) {
            if ($tz.DisplayName.IndexOf($ipInfo.country, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or $tz.DisplayName.IndexOf($ipInfo.city, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $matched =$tz;
                break;
            }
            if ($null -eq$matched) {
                $matched =$tz;
            }
        }
    }

    if ($matched) {
        $targetTzId =$matched.Id;
    }
}

if ($targetTzId) {
    Set-TimeZone -Id ($targetTzId) -ErrorAction SilentlyContinue;
    Write-Host "[成功] 系统时区已同步 -> $targetTzId" -ForegroundColor Green;
} else {
    Write-Host "[提示] 未计算出匹配的系统时区" -ForegroundColor Yellow;
}

# 3.5 校准系统时钟（时区对齐不等于时钟对齐，偏差会原样保留）
try {
    Write-Host "[+] 正在校准系统时钟（NTP）..." -ForegroundColor Gray;
    # 确保 Windows Time 服务可用并设为自动启动
    Set-Service -Name W32Time -StartupType Automatic -ErrorAction SilentlyContinue;
    Start-Service -Name W32Time -ErrorAction SilentlyContinue;
    # 配置 NTP 源（多源冗余，代理环境下任一可达即可）
    & w32tm.exe /config /manualpeerlist:"time.windows.com,0x9 pool.ntp.org,0x9 time.nist.gov,0x9" /syncfromflags:manual /reliable:no /update | Out-Null;
    Restart-Service -Name W32Time -Force -ErrorAction SilentlyContinue;
    Start-Sleep -Seconds 2;
    # 强制立即同步，最多重试 3 次
    $synced = $false;
    for ($i = 1; $i -le 3; $i++) {
        & w32tm.exe /resync /force 2>$null | Out-Null;
        Start-Sleep -Seconds 3;
        $status = (& w32tm.exe /query /status 2>$null) -join "`n";
        if ($status -match '(?:Last Successful Sync Time|上次成功同步时间):\s*(.+)') {
            $lastSync = $Matches[1].Trim();
            if ($lastSync -notmatch 'unspecified|未指定') {
                $parsedSync = [DateTime]::MinValue;
                if ([DateTime]::TryParse($lastSync, [ref]$parsedSync)) {
                    if (([DateTime]::Now - $parsedSync).TotalMinutes -lt 10) { $synced = $true; break; }
                } else { $synced = $true; break; }
            }
        }
        Write-Host "[!] 第 $i 次同步未确认，3 秒后重试..." -ForegroundColor Yellow;
        Start-Sleep -Seconds 3;
    }
    if ($synced) {
        Write-Host "[成功] 系统时钟已与 NTP 同步（最近同步：$lastSync）" -ForegroundColor Green;
    } else {
        Write-Host "[警告] NTP 同步未确认：请检查 UDP 123 是否被代理/防火墙拦截，时钟可能仍有偏差" -ForegroundColor Yellow;
    }
    # 校验偏差：与 timeapi 对比（走 HTTPS，可经代理）
    try {
        $ref = Invoke-RestMethod -Uri "https://timeapi.io/api/time/current/zone?timeZone=UTC" -TimeoutSec 10 -ErrorAction Stop;
        $refUtc = [DateTime]::SpecifyKind([DateTime]::Parse($ref.dateTime), [DateTimeKind]::Utc);
        $drift = ([DateTime]::UtcNow - $refUtc).TotalSeconds;
        if ([Math]::Abs($drift) -le 5) {
            Write-Host ("[成功] 时钟偏差校验通过：{0:N1} 秒" -f $drift) -ForegroundColor Green;
        } else {
            Write-Host ("[警告] 时钟偏差仍有 {0:N1} 秒，正在用 HTTPS 参考时间强制校准..." -f $drift) -ForegroundColor Yellow;
            try {
                Set-Date -Date $refUtc.ToLocalTime() -ErrorAction Stop | Out-Null;
                $driftAfter = ([DateTime]::UtcNow - $refUtc).TotalSeconds;
                if ([Math]::Abs($driftAfter) -le 5) {
                    Write-Host ("[成功] 已用 HTTPS 参考时间校准时钟，偏差 {0:N1} 秒" -f $driftAfter) -ForegroundColor Green;
                } else {
                    Write-Host ("[警告] 强制校准后偏差仍有 {0:N1} 秒，建议手动在 设置>时间和语言 中点一次「立即同步」" -f $driftAfter) -ForegroundColor Yellow;
                }
            } catch {
                Write-Host "[警告] 强制校准失败，建议手动在 设置>时间和语言 中点一次「立即同步」" -ForegroundColor Yellow;
            }
        }
    } catch {
        Write-Host "[提示] 时钟偏差在线校验跳过（参考源不可达）" -ForegroundColor Gray;
    }
} catch {
    Write-Host "[警告] 时钟校准失败：$_" -ForegroundColor Yellow;
}

# 4. 根据出口国家代码设置 Windows 国家或地区
try {
    $region = New-Object System.Globalization.RegionInfo(($ipInfo.countryCode));
    if ($region.GeoId) {
        Set-WinHomeLocation -GeoId ($region.GeoId) -ErrorAction Stop;
        Write-Host "[成功] Windows 地区 GeoID 已同步 -> $($region.GeoId) ($($ipInfo.countryCode))" -ForegroundColor Green;
    }
} catch {
    Write-Host "[提示] 地区 GeoID 更新失败：$_" -ForegroundColor Yellow;
}

# 5. 国际化与字体度量设置：将系统首选语言设为 en-US
try {
    $userLangs = @(Get-WinUserLanguageList);$firstTag = if ($userLangs.Count -gt 0) { [string]($userLangs[0].LanguageTag) } else { "" };

    if (-not $firstTag.ToLower().StartsWith("en")) {
        $langs = New-WinUserLanguageList "en-US";
        $langs.Add("zh-Hans-CN");
        Set-WinUserLanguageList -LanguageList $langs -Force;
        Write-Host "[成功] 首选语言已设为 en-US（保留中文输入法）" -ForegroundColor Green;
    } else {
        Write-Host "[成功] 首选语言已位于列表首位：en-US" -ForegroundColor Green;
    }
    Set-Culture -CultureInfo "en-US" -ErrorAction SilentlyContinue;
} catch {
    Write-Host "[提示] 已跳过语言配置更新：$_" -ForegroundColor Yellow;
}

# 6. 全局浏览器策略：英语界面并禁止本地字体枚举（Chrome 与 Edge）
try {
    $chromePolicies = "HKLM:\SOFTWARE\Policies\Google\Chrome";
    if (-not (Test-Path $chromePolicies)) {
        New-Item -Path $chromePolicies -Force | Out-Null;
    }
    Set-ItemProperty -Path $chromePolicies -Name "ApplicationLocaleValue" -Value "en-US" -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $chromePolicies -Name "SpellcheckLanguage" -Value ([string[]]@("en-US")) -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $chromePolicies -Name "SpellcheckEnabled" -Value 1 -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $chromePolicies -Name "DefaultLocalFontsSetting" -Value 2 -ErrorAction SilentlyContinue;

    $edgePolicies = "HKLM:\SOFTWARE\Policies\Microsoft\Edge";
    if (-not (Test-Path $edgePolicies)) {
        New-Item -Path $edgePolicies -Force | Out-Null;
    }
    Set-ItemProperty -Path $edgePolicies -Name "ApplicationLocaleValue" -Value "en-US" -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $edgePolicies -Name "SpellcheckLanguage" -Value ([string[]]@("en-US")) -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $edgePolicies -Name "SpellcheckEnabled" -Value 1 -ErrorAction SilentlyContinue;
    Set-ItemProperty -Path $edgePolicies -Name "DefaultLocalFontsSetting" -Value 2 -ErrorAction SilentlyContinue;

    Write-Host "[成功] 浏览器策略已启用：Chrome/Edge 使用 en-US，并禁止本地字体枚举" -ForegroundColor Green;
} catch {
    Write-Host "[提示] 浏览器策略更新失败：$_" -ForegroundColor Yellow;
}

# 7. 防火墙设置：阻止 WebRTC STUN 的 UDP 出站通信
try {
    $ruleName = "Block_WebRTC_STUN_Outbound";
    Remove-NetFirewallRule -DisplayName ($ruleName) -ErrorAction SilentlyContinue;
    New-NetFirewallRule -DisplayName ($ruleName) -Direction Outbound -Action Block -Protocol UDP -RemotePort @(3478, 5349, 19302, 19303, 19304, 19305, 19306, 19307, 19308, 19309) -ErrorAction Stop | Out-Null;
    Write-Host "[成功] 防火墙规则已启用：已阻止 WebRTC STUN 端口的出站通信" -ForegroundColor Green;
} catch {
    Write-Host "[提示] 防火墙规则创建失败：$_" -ForegroundColor Yellow;
}

# 8. 系统 DNS 与定位信息相关策略
try {
    [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient", "DisableSmartNameResolution", 1, [Microsoft.Win32.RegistryValueKind]::DWord);
    Write-Host "[成功] 已禁用智能多宿主 DNS 解析" -ForegroundColor Green;
} catch {
    Write-Host "[提示] DNS 客户端策略设置失败：$_" -ForegroundColor Yellow;
}

try {
    [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors", "DisableLocation", 1, [Microsoft.Win32.RegistryValueKind]::DWord);
    Write-Host "[成功] 已禁用定位传感器（阻止通过 Wi-Fi BSSID 跟踪位置）" -ForegroundColor Green;
} catch {
    Write-Host "[提示] 定位策略设置失败：$_" -ForegroundColor Yellow;
}

# 9. 设置活动物理网卡的 DNS，并禁用 IPv6
$primaryDNS   = "1.1.1.1";
$secondaryDNS = "8.8.8.8";
$adapters = @(Get-NetAdapter);

for ($i = 0; $i -lt$adapters.Count; $i++) {$nic = $adapters[$i];
    if ($nic.Status -eq "Up" -and $nic.Virtual -ne$true) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex ($nic.InterfaceIndex) -ServerAddresses ($primaryDNS,$secondaryDNS) -ErrorAction Stop;
            Write-Host "[成功] 网卡 [$($nic.Name)] 的 DNS 已固定 -> $primaryDNS / $secondaryDNS" -ForegroundColor Green;
        } catch {
            Write-Host "[提示] 网卡 [$($nic.Name)] 的 DNS 更新失败：$_" -ForegroundColor Yellow;
        }

        try {
            Disable-NetAdapterBinding -Name ($nic.Name) -ComponentId ms_tcpip6 -ErrorAction SilentlyContinue;
            Write-Host "[成功] 网卡 [$($nic.Name)] 的 IPv6 已禁用" -ForegroundColor Green;
        } catch {
            Write-Host "[提示] 网卡 [$($nic.Name)] 的 IPv6 配置失败：$_" -ForegroundColor Yellow;
        }
    }
}

# 10. 先查找实际 Claude.exe，再核对快捷方式并补充启动参数
function Update-ClaudeDesktopShortcuts {
    param(
        [string[]]$ShortcutDirectories,
        [string[]]$InstallDirectories,
        [string]$DesktopDirectory,
        [hashtable]$PackageTargets = @{},
        [scriptblock]$ReadAppIdentity
    )

    # 这里只检查文件路径，不运行程序，也不修改 EXE 文件。
    function Resolve-ClaudeExecutable([string]$Path) {
        if ([string]::IsNullOrWhiteSpace($Path)) { return }
        try {
            $fullPath = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($Path))
            if ([IO.Path]::GetFileName($fullPath) -ieq 'Claude.exe' -and [IO.File]::Exists($fullPath)) {
                # Claude Code 的命令也可能叫 claude.exe，不能给它添加桌面程序参数。
                if ($fullPath -match '[\\/]\.local[\\/]bin[\\/]' -or $fullPath -match '[\\/]\.claude[\\/]') { return }
                $product = [Diagnostics.FileVersionInfo]::GetVersionInfo($fullPath).ProductName
                if ($product -match 'Claude[\s_-]*Code') { return }
                return $fullPath
            }
        } catch {}
    }

    function Add-MissingClaudeArguments([string]$Existing) {
        # 按参数分词，避免把备注或 URL 中的 --lang= 误认成启动参数。
        $tokens = @([regex]::Matches($Existing, '(?:[^\s"]+|"[^"]*")+') | ForEach-Object { $_.Value.Trim('"') })
        $missing = @()
        if (-not @($tokens | Where-Object { $_ -match '^--lang(?:=|$)' }).Count) { $missing += '--lang=en-US' }
        if (-not @($tokens | Where-Object { $_ -match '^--force-webrtc-ip-handling-policy(?:=|$)' }).Count) {
            $missing += '--force-webrtc-ip-handling-policy=disable_non_proxied_udp'
        }
        if ($missing.Count -eq 0) { return $Existing }
        return (($missing -join ' ') + ' ' + $Existing).Trim()
    }

    # 应用包快捷方式可能没有 EXE 目标路径，而是指向 Windows 应用标识。
    if (-not $ReadAppIdentity) {
        $shellApplication = New-Object -ComObject Shell.Application
        $ReadAppIdentity = {
            param([string]$LinkPath)
            $folder = $shellApplication.NameSpace([IO.Path]::GetDirectoryName($LinkPath))
            if ($folder) {
                $item = $folder.ParseName([IO.Path]::GetFileName($LinkPath))
                if ($item) {
                    foreach ($property in @('System.Link.TargetParsingPath', 'System.AppUserModel.ID')) {
                        $identity = [string]$item.ExtendedProperty($property)
                        if ($identity) { $identity }
                    }
                }
            }
        }
    }

    Write-Host '[查找] 正在查找本机 Claude 程序和启动快捷方式...' -ForegroundColor Cyan
    $wshShell = New-Object -ComObject WScript.Shell
    $shortcuts = New-Object 'Collections.Generic.List[object]'
    $exePaths = New-Object 'Collections.Generic.List[string]'
    $searchDirs = New-Object 'Collections.Generic.List[string]'
    $seenLinks = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $seenDirs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($directory in $InstallDirectories) { if ($directory) { $searchDirs.Add($directory) } }
    foreach ($path in $PackageTargets.Values) {
        $exe = Resolve-ClaudeExecutable $path
        if ($exe -and -not $exePaths.Contains($exe)) { $exePaths.Add($exe) }
    }

    # 先收集目标，全部查找完成后再写快捷方式。
    foreach ($directory in $ShortcutDirectories) {
        if (-not $directory -or -not [IO.Directory]::Exists($directory)) { continue }
        try { $links = @([IO.Directory]::GetFiles($directory, '*.lnk', [IO.SearchOption]::AllDirectories)) }
        catch { Write-Host "[提示] 无法读取快捷方式目录：$directory" -ForegroundColor Yellow; continue }
        foreach ($link in $links) {
            if (-not $seenLinks.Add($link)) { continue }
            # 本步骤只处理桌面版，不把明确标为 Claude Code 的快捷方式当作桌面版。
            if ([IO.Path]::GetFileNameWithoutExtension($link) -match 'Claude[\s_-]*Code') { continue }
            try {
                $shortcut = $wshShell.CreateShortcut($link)
                $exe = Resolve-ClaudeExecutable $shortcut.TargetPath
                $targetName = [IO.Path]::GetFileName($shortcut.TargetPath)
                $kind = 'Direct'
                if (-not $shortcut.TargetPath) {
                    foreach ($identity in @(& $ReadAppIdentity $link)) {
                        $appId = ([string]$identity) -replace '^shell:AppsFolder[\\/]', ''
                        if ($PackageTargets.ContainsKey($appId)) {
                            $exe = Resolve-ClaudeExecutable $PackageTargets[$appId]
                            $kind = 'Package'
                            break
                        }
                    }
                }
                $isUpdater = $targetName -ieq 'Update.exe' -and $shortcut.Arguments -match '(?:^|\s)--processStart(?:AndWait)?(?:=|\s+)"?Claude\.exe"?(?:\s|$)'
                if ($isUpdater) { $kind = 'Updater' }
                if (-not $exe -and -not $isUpdater -and $targetName -ine 'Claude.exe') {
                    if ([IO.Path]::GetFileName($link) -match 'Claude') {
                        Write-Host "[提示] 尚未识别此快捷方式的 Claude 启动目标：$link" -ForegroundColor Yellow
                    }
                    continue
                }
                $shortcuts.Add([pscustomobject]@{ Path = $link; Shortcut = $shortcut; Exe = $exe; Kind = $kind })
                if ($exe -and -not $exePaths.Contains($exe)) { $exePaths.Add($exe) }
                if ($targetName -ieq 'Claude.exe' -or $isUpdater) {
                    $searchDirs.Add([IO.Path]::GetDirectoryName($shortcut.TargetPath))
                }
            } catch { Write-Host "[提示] 无法读取快捷方式：$link" -ForegroundColor Yellow }
        }
    }

    foreach ($directory in $searchDirs) {
        if (-not $directory -or -not $seenDirs.Add($directory) -or -not [IO.Directory]::Exists($directory)) { continue }
        # 检查常规目录、应用包的 app 目录，以及带版本号的 app-* 目录。
        $candidates = @((Join-Path $directory 'Claude.exe'), (Join-Path $directory 'app\Claude.exe'))
        try {
            $versions = @(Get-ChildItem -LiteralPath $directory -Directory -Filter 'app-*' -ErrorAction Stop | Sort-Object {
                try { [version]($_.Name.Substring(4)) } catch { [version]'0.0' }
            } -Descending)
            foreach ($version in $versions) { $candidates += Join-Path $version.FullName 'Claude.exe' }
        } catch { Write-Host "[提示] 无法读取版本目录：$directory" -ForegroundColor Yellow }
        foreach ($candidate in $candidates) {
            $exe = Resolve-ClaudeExecutable $candidate
            if ($exe -and -not $exePaths.Contains($exe)) { $exePaths.Add($exe) }
        }
    }

    if ($exePaths.Count -eq 0) {
        Write-Host '[提示] 未找到实际存在的 Claude.exe，已跳过快捷方式配置。' -ForegroundColor Yellow
        return
    }
    foreach ($exe in $exePaths) { Write-Host "[找到] Claude 程序：$exe" -ForegroundColor Gray }

    $patchedAny = $false
    foreach ($entry in $shortcuts) {
        $shortcut = $entry.Shortcut
        $exe = $entry.Exe
        if ($entry.Kind -eq 'Updater' -and [IO.File]::Exists($shortcut.TargetPath)) {
            $updaterDirectory = [IO.Path]::GetDirectoryName($shortcut.TargetPath)
            $exe = $exePaths | Where-Object {
                $parent = [IO.Path]::GetDirectoryName($_)
                $parent -ieq $updaterDirectory -or
                ([IO.Path]::GetDirectoryName($parent) -ieq $updaterDirectory -and [IO.Path]::GetFileName($parent) -like 'app-*')
            } | Select-Object -First 1
        }
        if (-not $exe -or -not $exePaths.Contains($exe)) {
            Write-Host ("[提示] 此快捷方式对应的 Claude 程序未找到，未写入参数：" + $entry.Path) -ForegroundColor Yellow
            continue
        }
        try {
            if ($entry.Kind -eq 'Updater') {
                # 更新器通过专用字段向 Claude 转发参数，不能把 Claude 参数直接加到更新器顶层。
                $forwarded = [regex]::Match($shortcut.Arguments, '(?i)(?<!\S)--process-start-args(?:=|\s+)(?:"(?<value>(?:\\.|[^"\\])*)"|(?<value>\S+))')
                if ($forwarded.Success) {
                    $rawValue = $forwarded.Groups['value'].Value
                    $existing = $rawValue.Replace('\"', '"')
                    $updated = Add-MissingClaudeArguments $existing
                    $arguments = $shortcut.Arguments
                    if ($updated -cne $existing) {
                        # 已有引号和反斜杠原样保留，只在转发值开头补参数。
                        $valueGroup = $forwarded.Groups['value']
                        $prefix = $updated.Substring(0, $updated.Length - $existing.Trim().Length).TrimEnd() + ' '
                        if ($valueGroup.Index -gt 0 -and $arguments[$valueGroup.Index - 1] -eq '"') {
                            $arguments = $arguments.Insert($valueGroup.Index, $prefix)
                        } else {
                            $quotedValue = [regex]::Replace($prefix + $rawValue, '(\\+)$', '$1$1')
                            $arguments = $arguments.Substring(0, $valueGroup.Index) + '"' + $quotedValue + '"' + $arguments.Substring($valueGroup.Index + $valueGroup.Length)
                        }
                    }
                } else {
                    $arguments = ($shortcut.Arguments + ' --process-start-args "' + (Add-MissingClaudeArguments '') + '"').Trim()
                }
            } else {
                $arguments = Add-MissingClaudeArguments $shortcut.Arguments
            }
            if ($arguments -cne $shortcut.Arguments) {
                $shortcut.Arguments = $arguments
                $shortcut.Save()
                Write-Host ("[完成] Claude 快捷方式参数已写入：" + $entry.Path) -ForegroundColor Green
            } else {
                Write-Host ("[完成] Claude 快捷方式参数已完整：" + $entry.Path) -ForegroundColor Green
            }
            $patchedAny = $true
        } catch { Write-Host ("[提示] 快捷方式保存失败：" + $entry.Path + "；" + $_) -ForegroundColor Yellow }
    }

    if (-not $patchedAny) {
        if (-not $DesktopDirectory -or -not [IO.Directory]::Exists($DesktopDirectory)) {
            Write-Host '[提示] 桌面目录不可用，未创建快捷方式。' -ForegroundColor Yellow
            return
        }
        # 不覆盖同名的无关或间接启动快捷方式。
        $newLink = Join-Path $DesktopDirectory 'Claude.lnk'
        $suffix = 0
        while (Test-Path -LiteralPath $newLink) {
            $suffix++
            $name = if ($suffix -eq 1) { 'Claude (环境配置).lnk' } else { "Claude (环境配置 $suffix).lnk" }
            $newLink = Join-Path $DesktopDirectory $name
        }
        $shortcut = $wshShell.CreateShortcut($newLink)
        $shortcut.TargetPath = $exePaths[0]
        $shortcut.Arguments = Add-MissingClaudeArguments ''
        $shortcut.WorkingDirectory = [IO.Path]::GetDirectoryName($exePaths[0])
        $shortcut.Save()
        Write-Host "[成功] 已创建指向实际 Claude.exe 并包含启动参数的快捷方式：$newLink" -ForegroundColor Green
    }
}

try {
    $candidateDirs = @(
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('CommonDesktopDirectory'),
        ([IO.Path]::Combine($env:USERPROFILE, 'Desktop')),
        ([IO.Path]::Combine($env:USERPROFILE, 'OneDrive', 'Desktop')),
        [Environment]::GetFolderPath('Programs'),
        [Environment]::GetFolderPath('CommonPrograms'),
        [Environment]::GetFolderPath('Startup'),
        [Environment]::GetFolderPath('CommonStartup'),
        ([IO.Path]::Combine($env:APPDATA, 'Microsoft\Internet Explorer\Quick Launch\User Pinned'))
    )
    $installDirs = @(
        ([IO.Path]::Combine($env:LOCALAPPDATA, 'Programs\claude')),
        ([IO.Path]::Combine($env:LOCALAPPDATA, 'AnthropicClaude')),
        ([IO.Path]::Combine($env:LOCALAPPDATA, 'Claude')),
        ([IO.Path]::Combine($env:ProgramFiles, 'Claude'))
    )
    if (${env:ProgramFiles(x86)}) { $installDirs += [IO.Path]::Combine(${env:ProgramFiles(x86)}, 'Claude') }
    # 已注册的自定义安装路径也纳入查找，不固定盘符、用户名或安装版本。
    foreach ($keyPath in @(
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\Claude.exe',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\Claude.exe',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\Claude.exe'
    )) {
        if (Test-Path -LiteralPath $keyPath) {
            try {
                $registeredExe = [string](Get-Item -LiteralPath $keyPath -ErrorAction Stop).GetValue('')
                if ($registeredExe) { $installDirs += [IO.Path]::GetDirectoryName([Environment]::ExpandEnvironmentVariables($registeredExe.Trim('"'))) }
            } catch { Write-Host '[提示] 无法读取一项安装路径记录，继续查找。' -ForegroundColor Yellow }
        }
    }
    $packageTargets = @{}
    # 查询当前用户的应用包安装位置，不启动应用。
    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        try {
            foreach ($package in @(Get-AppxPackage -Name '*Claude*' -ErrorAction Stop)) {
                if ($package.InstallLocation) { $installDirs += $package.InstallLocation }
                $manifest = $package | Get-AppxPackageManifest -ErrorAction Stop
                foreach ($application in @($manifest.Package.Applications.Application)) {
                    if ([IO.Path]::GetFileName([string]$application.Executable) -ieq 'Claude.exe') {
                        $appId = $package.PackageFamilyName + '!' + $application.Id
                        $packageTargets[$appId] = Join-Path $package.InstallLocation ([string]$application.Executable)
                    }
                }
            }
        } catch { Write-Host '[提示] 无法读取应用包安装位置，继续检查其他安装目录。' -ForegroundColor Yellow }
    }
    Update-ClaudeDesktopShortcuts -ShortcutDirectories $candidateDirs -InstallDirectories $installDirs -DesktopDirectory ([Environment]::GetFolderPath('Desktop')) -PackageTargets $packageTargets
} catch {
    Write-Host "[提示] 快捷方式更新失败：$_" -ForegroundColor Yellow;
}

# 11. 清空本地 DNS 解析缓存
Clear-DnsClientCache;
Write-Host "[成功] 本地 DNS 缓存已清空" -ForegroundColor Green;

Write-Host "==================================================" -ForegroundColor Cyan;
Write-Host "全部环境指纹加固已完成！本地时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan;
Write-Host "==================================================";
if (-not $Integrated) { Read-Host "按回车键退出..."; }
'@

3 = @'
param([switch]$Integrated)

Clear-Host;
Write-Host "==================================================" -ForegroundColor Cyan;
Write-Host "第三阶段：当前环境检测" -ForegroundColor Cyan;
Write-Host "本阶段逐项检查出口、时区、地区、语言、网络与浏览器策略和快捷方式，并汇总检测结果。" -ForegroundColor Gray;
Write-Host "==================================================";

$passCount = 0;
$warnCount = 0;

function Report-Status($item, $status, $detail) {
    if ($status -eq "PASS") {
        Write-Host " [通过] $item : $detail" -ForegroundColor Green;
        $script:passCount++;
    } else {
        Write-Host " [警告] $item : $detail" -ForegroundColor Red;
        $script:warnCount++;
    }
}

# 1. 检查公网 IP 与网络出口
Write-Host "`n--- 1. 出口 IP 与地理位置 ---" -ForegroundColor Yellow;
$ipInfo =$null;
try {
    $ipInfo = Invoke-RestMethod -Uri "http://ip-api.com/json/?fields=status,country,countryCode,city,timezone,offset,query,isp" -TimeoutSec 10 -ErrorAction Stop;
    if ($ipInfo.status -eq "success") {
        Report-Status "出口 IP" "PASS" "$($ipInfo.query) ($($ipInfo.isp))";
        Report-Status "出口地区" "PASS" "$($ipInfo.city), $($ipInfo.country) ($($ipInfo.countryCode))";
    } else {
        Report-Status "出口 IP" "WARN" "无法获取公网 IP 详情";
    }
} catch {
    Report-Status "出口 IP" "WARN" "网络超时或无法连接代理：$_";
}

# 2. 检查系统时区是否匹配
Write-Host "`n--- 2. 系统时区匹配检查 ---" -ForegroundColor Yellow;
$currentTz = [System.TimeZoneInfo]::Local;
if ($ipInfo -and $ipInfo.timezone) {
    Write-Host " 出口 IP 对应时区     ：$($ipInfo.timezone)" -ForegroundColor Gray;
    Write-Host " 当前系统时区         ：$($currentTz.Id) ($($currentTz.DisplayName))" -ForegroundColor Gray;
    $sysOffset = $currentTz.GetUtcOffset([DateTime]::UtcNow).TotalSeconds;
    if ($ipInfo.PSObject.Properties.Name -contains "offset" -and $null -ne $ipInfo.offset) {
        if ([Math]::Abs($sysOffset - [double]$ipInfo.offset) -le 60) {
            Report-Status "时区匹配" "PASS" "$($currentTz.Id)（UTC 偏移一致）";
        } else {
            Report-Status "时区匹配" "WARN" "当前时区 $($currentTz.Id) 偏移与代理出口 $($ipInfo.timezone) 不一致";
        }
    } elseif ($currentTz.Id -match "Pacific|Eastern|Central|Mountain") {
        Report-Status "时区匹配" "PASS" "$($currentTz.Id)";
    } else {
        Report-Status "时区匹配" "WARN" "当前时区 $($currentTz.Id) 可能与代理出口时区 $($ipInfo.timezone) 不匹配";
    }
} else {
    Report-Status "时区匹配" "WARN" "因出口 IP 检测失败，已跳过";
}

# 2.5 检查系统时钟偏差（与在线参考时间对比）
Write-Host "`n--- 2.5 系统时钟偏差检查 ---" -ForegroundColor Yellow;
try {
    $ref = Invoke-RestMethod -Uri "https://timeapi.io/api/time/current/zone?timeZone=UTC" -TimeoutSec 10 -ErrorAction Stop;
    $refUtc = [DateTime]::SpecifyKind([DateTime]::Parse($ref.dateTime), [DateTimeKind]::Utc);
    $drift = ([DateTime]::UtcNow - $refUtc).TotalSeconds;
    if ([Math]::Abs($drift) -le 5) {
        Report-Status "时钟偏差" "PASS" ("{0:N1} 秒" -f $drift);
    } elseif ([Math]::Abs($drift) -le 60) {
        Report-Status "时钟偏差" "WARN" ("{0:N1} 秒（建议重新同步 NTP）" -f $drift);
    } else {
        Report-Status "时钟偏差" "WARN" ("{0:N1} 秒（偏差过大，TLS/OAuth 与遥测时间戳都会受影响）" -f $drift);
    }
} catch {
    Report-Status "时钟偏差" "WARN" "参考时间源不可达，已跳过";
}

# 3. 检查系统语言与 Windows 地区 GeoID
Write-Host "`n--- 3. 系统语言与 Windows 地区 GeoID ---" -ForegroundColor Yellow;
$userLangs = @(Get-WinUserLanguageList);$firstTag = if ($userLangs.Count -gt 0) { [string]($userLangs[0].LanguageTag) } else { "None" };
if ($firstTag.ToLower().StartsWith("en")) {
    Report-Status "首选语言" "PASS" "$firstTag";
} else {
    Report-Status "首选语言" "WARN" "$firstTag （当前首选语言不是英语）";
}

$homeGeo = (Get-WinHomeLocation).GeoId;
if ($homeGeo -gt 0) {
    Report-Status "Windows 地区 GeoID" "PASS" "已配置（GeoID：$homeGeo）";
} else {
    Report-Status "Windows 地区 GeoID" "WARN" "未正确同步地区";
}

# 4. 检查 Windows 定位与 DNS 策略
Write-Host "`n--- 4. 系统 DNS 与定位传感器策略 ---" -ForegroundColor Yellow;
$dnsPolicy = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -Name "DisableSmartNameResolution" -ErrorAction SilentlyContinue;
if ($dnsPolicy -and $dnsPolicy.DisableSmartNameResolution -eq 1) {
    Report-Status "智能多宿主 DNS 解析" "PASS" "已禁用";
} else {
    Report-Status "智能多宿主 DNS 解析" "WARN" "尚未禁用（可能存在多网卡 DNS 泄漏）";
}

$sensorPolicy = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors" -Name "DisableLocation" -ErrorAction SilentlyContinue;
if ($sensorPolicy -and $sensorPolicy.DisableLocation -eq 1) {
    Report-Status "定位传感器" "PASS" "已禁用（已阻止 Wi-Fi BSSID 信息泄漏）";
} else {
    Report-Status "定位传感器" "WARN" "已启用（可能暴露 Wi-Fi 定位信息）";
}

# 5. 检查物理网卡配置（使用不带参数的查询命令）
Write-Host "`n--- 5. 网络适配器（DNS 与 IPv6）---" -ForegroundColor Yellow;
$allBindings = @(Get-NetAdapterBinding -ErrorAction SilentlyContinue);$allDns = @(Get-DnsClientServerAddress -ErrorAction SilentlyContinue);
$allAdapters = @(Get-NetAdapter);$checkedCount = 0;

for ($idx = 0; $idx -lt$allAdapters.Count; $idx++) {$nic = $allAdapters[$idx];
    if ($nic.Status -eq "Up" -and $nic.Virtual -ne $true) {$checkedCount++;
        $nicName = [string]$nic.Name;
        $nicIndex = [int]$nic.InterfaceIndex;

        # 检查 IPv6 绑定状态
        $isIpv6Disabled =$true;
        for ($b = 0; $b -lt$allBindings.Count; $b++) {$item = $allBindings[$b];
            if ($item.Name -eq $nicName -and$item.ComponentId -eq "ms_tcpip6") {
                if ($item.Enabled -eq$true) {
                    $isIpv6Disabled =$false;
                }
                break;
            }
        }

        if ($isIpv6Disabled) {
            Report-Status "[$nicName] IPv6" "PASS" "已禁用";
        } else {
            Report-Status "[$nicName] IPv6" "WARN" "已启用（可能存在 IPv6 直连泄漏）";
        }

        # 检查 DNS 服务器配置
        $dnsServers = @();
        for ($d = 0; $d -lt$allDns.Count; $d++) {$dnsItem = $allDns[$d];
            if ($dnsItem.InterfaceIndex -eq $nicIndex -and$dnsItem.AddressFamily -eq 2) {
                if ($dnsItem.ServerAddresses) {
                    $dnsServers +=$dnsItem.ServerAddresses;
                }
            }
        }

        if ($dnsServers -contains "1.1.1.1" -or $dnsServers -contains "8.8.8.8") {
            Report-Status "[$nicName] DNS" "PASS" "已固定（$($dnsServers -join ', ')）";
        } else {
            Report-Status "[$nicName] DNS" "WARN" "未配置保护（$($dnsServers -join ', ')）";
        }
    }
}

if ($checkedCount -eq 0) {
    Report-Status "活动物理网卡" "WARN" "未检测到活动的非虚拟网络适配器";
}

# 6. 检查防火墙 STUN 阻止规则
Write-Host "`n--- 6. 防火墙 WebRTC STUN 规则 ---" -ForegroundColor Yellow;
$fwRule = Get-NetFirewallRule -DisplayName "Block_WebRTC_STUN_Outbound" -ErrorAction SilentlyContinue;
if ($fwRule -and $fwRule.Enabled -eq "True" -and $fwRule.Action -eq "Block") {
    Report-Status "防火墙 WebRTC 规则" "PASS" "已启用并阻止 UDP STUN 端口";
} else {
    Report-Status "防火墙 WebRTC 规则" "WARN" "规则不存在或尚未启用";
}

# 7. 检查浏览器策略（Chrome 与 Edge）
Write-Host "`n--- 7. 浏览器组策略（Chrome / Edge）---" -ForegroundColor Yellow;
$chromePol = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Google\Chrome" -ErrorAction SilentlyContinue;
if ($chromePol -and $chromePol.ApplicationLocaleValue -eq "en-US" -and $chromePol.DefaultLocalFontsSetting -eq 2) {
    Report-Status "Chrome 策略" "PASS" "已强制使用 en-US 并禁止本地字体枚举";
} else {
    Report-Status "Chrome 策略" "WARN" "配置尚未完整";
}

$edgePol = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -ErrorAction SilentlyContinue;
if ($edgePol -and $edgePol.ApplicationLocaleValue -eq "en-US" -and $edgePol.DefaultLocalFontsSetting -eq 2) {
    Report-Status "Edge 策略" "PASS" "已强制使用 en-US 并禁止本地字体枚举";
} else {
    Report-Status "Edge 策略" "WARN" "配置尚未完整";
}

# 8. 检查 Claude 桌面快捷方式
Write-Host "`n--- 8. Claude 桌面快捷方式参数检查 ---" -ForegroundColor Yellow;
$wsh = New-Object -ComObject WScript.Shell;
$desktopLnk = [System.IO.Path]::Combine([Environment]::GetFolderPath("Desktop"), "Claude.lnk");
if (Test-Path -LiteralPath $desktopLnk) {
    $sc = $wsh.CreateShortcut($desktopLnk);
    if ($sc.Arguments -like "*disable_non_proxied_udp*" -and $sc.Arguments -like "*--lang=en-US*") {
        Report-Status "Claude.lnk" "PASS" "快捷方式中的配置参数已验证";
    } else {
        Report-Status "Claude.lnk" "WARN" "快捷方式存在，但缺少配置参数";
    }
} else {
    Report-Status "Claude.lnk" "WARN" "桌面上没有找到 Claude.lnk";
}

# 检测结果汇总
Write-Host "`n==================================================" -ForegroundColor Cyan;
Write-Host "检测完成：$passCount 项通过，$warnCount 项警告" -ForegroundColor $(if ($warnCount -eq 0) { "Green" } else { "Yellow" });
Write-Host "==================================================";
if (-not $Integrated) { Read-Host "按回车键退出..."; }
'@

}

function Read-StageAnswer([string]$Question) {
    while ($true) {
        $answer = Read-Host ($Question + '（Y/N）')
        if ($null -eq $answer) { return $false }
        if ($answer.Trim() -ieq 'Y') { return $true }
        if ($answer.Trim() -ieq 'N') { return $false }
        if ([Console]::IsInputRedirected -and $answer -eq '') { return $false }
        Write-Host '请输入 Y 或 N。' -ForegroundColor Yellow
    }
}

function Initialize-ToolkitConsole {
    # Disable the legacy overlay before module loading can display progress.
    # Original Write-Host status messages remain visible.
    $global:ProgressPreference = 'SilentlyContinue'
    # Keep the interactive console's code page: changing it before starting PS 5.1
    # can change its font and break CJK screen-buffer redraws. Pipes use UTF-8.
    if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) }
    if ([Console]::IsInputRedirected) { [Console]::InputEncoding = New-Object Text.UTF8Encoding($false) }
    $global:OutputEncoding = [Console]::OutputEncoding
}

function Invoke-IntegratedStage([int]$Number) {
    $path = Join-Path $script:StageFolder ('stage-' + $Number + '.ps1')
    $source = $script:StageSources[$Number]
    [IO.File]::WriteAllText($path,$source,(New-Object Text.UTF8Encoding($true)))
    # Initialize the child without changing any of the original stage source.
    $launcherPath = Join-Path $script:StageFolder 'stage-launcher.ps1'
    $launcher = "param([string]`$StagePath)`r`n& {" + ${function:Initialize-ToolkitConsole}.ToString() + "`r`n}`r`n. `$StagePath -Integrated`r`n"
    [IO.File]::WriteAllText($launcherPath,$launcher,(New-Object Text.UTF8Encoding($true)))
    # Each original script runs in its own process, so its existing exit statements remain unchanged.
    # Share the console directly: piping native output can delay it behind Read-Host prompts.
    $stageArguments = @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $launcherPath + '"'),'-StagePath',('"' + $path + '"'))
    $stageProcess = Start-Process -FilePath (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $stageArguments -NoNewWindow -Wait -PassThru
    try {
        if ($stageProcess.ExitCode -ne 0) { Write-Host ('本阶段进程已结束，退出码：' + $stageProcess.ExitCode + '。请查看上方输出。') -ForegroundColor Yellow }
    } finally { $stageProcess.Dispose() }
}

function Invoke-ThreeStages([int]$StartStage=1) {
    if ($StartStage -eq 1) {
        Invoke-IntegratedStage 1
        if (-not (Read-StageAnswer '是否进入第二阶段：当前环境配置？')) { return }
        $StartStage = 2
    }
    if ($StartStage -eq 2) {
        Invoke-IntegratedStage 2
        if (-not (Read-StageAnswer '是否进入第三阶段：当前环境检测？')) { return }
        $StartStage = 3
    }
    if ($StartStage -eq 3) { Invoke-IntegratedStage 3 }
}

function Start-ThreeStageEntry([string]$Action) {
    $ErrorActionPreference = 'Stop'
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $self = $script:EntryFile.Replace("'","''")
        $command = if ($script:EntryFile -like '*.cmd') {
            "`$env:CLAUDE_TOOLKIT_SELF='$self'; `$t=[IO.File]::ReadAllText('$self',[Text.Encoding]::UTF8); `$m='#=='+'CLAUDE_TOOLKIT_POWERSHELL'+'=='; & ([scriptblock]::Create(`$t.Substring(`$t.IndexOf(`$m)+`$m.Length))) -Action '$Action'"
        } else { "& '$self' -Action '$Action'" }
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $process = Start-Process -FilePath (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-EncodedCommand',$encoded) -Verb RunAs -Wait -PassThru
        return $process.ExitCode
    }
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    # The folder name deliberately avoids the original cleanup script's *claude* temp pattern.
    $script:StageFolder = Join-Path $tempRoot ('env-stage-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $script:StageFolder
    $exitCode = 0
    try {
        $startStage = switch ($Action) { 'Configure' {2} 'Verify' {3} default {1} }
        Invoke-ThreeStages $startStage
        Write-Host '本次流程已结束。' -ForegroundColor Cyan
    } catch {
        Write-Host ('整合入口未能完成：' + $_.Exception.Message) -ForegroundColor Red
        $exitCode = 1
    } finally {
        $resolved = [IO.Path]::GetFullPath($script:StageFolder)
        if ([IO.Path]::GetDirectoryName($resolved).TrimEnd('\') -ieq $tempRoot -and [IO.Path]::GetFileName($resolved) -match '^env-stage-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
    $null = Read-Host '按回车关闭窗口'
    return $exitCode
}


if ($Action -eq 'Library') { return }
Initialize-ToolkitConsole
exit (Start-ThreeStageEntry $Action)