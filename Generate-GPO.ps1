<#
.SYNOPSIS
    使用 LGPO.exe 备份当前本地组策略到指定目录。

.DESCRIPTION
    备份前检查管理员权限、LGPO.exe 和目标目录，并把 LGPO 输出写入 Logs。
    默认不会覆盖已有 GUID 备份。使用 -Force 才会覆盖，使用 -NonInteractive
    会创建带时间戳的新目录，便于自动化任务安全运行。

.PARAMETER BackupPath
    备份目标根目录，默认是脚本目录下的 GPO_Backup。

.PARAMETER LGPOExePath
    LGPO.exe 路径，默认是脚本目录下的 LGPO.exe。

.PARAMETER GpoName
    可选的 GPO 显示名称，对应 LGPO.exe 的 /n 参数。

.PARAMETER NonInteractive
    不显示确认提示，适合计划任务和 BAT 启动。

.PARAMETER Force
    删除 BackupPath 下已有的 GUID 备份后重新生成。

.EXAMPLE
    .\Generate-GPO.ps1
    .\Generate-GPO.ps1 -NonInteractive
    .\Generate-GPO.ps1 -BackupPath 'C:\Backups' -GpoName 'WorkstationPolicy' -Force
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$BackupPath = (Join-Path -Path $PSScriptRoot -ChildPath 'GPO_Backup'),
    [Parameter()]
    [string]$LGPOExePath = (Join-Path -Path $PSScriptRoot -ChildPath 'LGPO.exe'),
    [Parameter()]
    [string]$GpoName = '',
    [switch]$NonInteractive,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Wait-ForExit {
    if (-not $NonInteractive) {
        [void](Read-Host '按 Enter 键退出')
    }
}

function Stop-WithError {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [int]$ExitCode = 1
    )
    Write-Host "`n❌ $Message" -ForegroundColor Red
    Wait-ForExit
    exit $ExitCode
}

function Test-IsAdministrator {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        return $false
    }
}

function ConvertTo-FullPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return [IO.Path]::GetFullPath($Path)
}

function Invoke-Lgpo {
    param(
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$LogFile
    )

    $output = @(& $Executable @Arguments 2>&1)
    $exitCode = if ($null -eq $LASTEXITCODE) { 1 } else { [int]$LASTEXITCODE }
    $output | ForEach-Object { Write-Host $_ }
    $output | Out-File -LiteralPath $LogFile -Encoding utf8
    return $exitCode
}

try {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8

    Write-Host '========================================' -ForegroundColor Cyan
    Write-Host '   本地组策略备份工具 (GPO Generate)   ' -ForegroundColor Cyan
    Write-Host '========================================' -ForegroundColor Cyan

    if ($env:OS -ne 'Windows_NT') {
        Stop-WithError '此工具只能在 Windows 上运行。'
    }
    if (-not (Test-IsAdministrator)) {
        Stop-WithError '此脚本必须以管理员身份运行。请双击 Run-Generate-GPO.bat，或使用管理员 PowerShell。'
    }

    $exePath = ConvertTo-FullPath $LGPOExePath
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        Stop-WithError "找不到 LGPO.exe：$exePath"
    }

    $backupDir = ConvertTo-FullPath $BackupPath
    if (-not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    elseif (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
        Stop-WithError "备份路径不是文件夹：$backupDir"
    }

    $guidPattern = '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
    $existingBackups = @(Get-ChildItem -LiteralPath $backupDir -Directory -ErrorAction Stop |
        Where-Object { $_.Name -match $guidPattern })
    $finalBackupPath = $backupDir

    if ($existingBackups.Count -gt 0) {
        Write-Host "⚠️ 检测到 $($existingBackups.Count) 个现有 GPO 备份。" -ForegroundColor Yellow
        $action = 'new'
        if ($Force) {
            $action = 'overwrite'
        }
        elseif (-not $NonInteractive) {
            do {
                $choice = (Read-Host '(O) 覆盖，(N) 创建新备份，(C) 取消').Trim().ToUpperInvariant()
            } while ($choice -notmatch '^[ONC]$')
            if ($choice -eq 'O') { $action = 'overwrite' }
            if ($choice -eq 'C') { Write-Host '已取消备份操作。'; exit 0 }
        }

        if ($action -eq 'overwrite') {
            foreach ($backup in $existingBackups) {
                Remove-Item -LiteralPath $backup.FullName -Recurse -Force
            }
        }
        else {
            $suffix = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
            $finalBackupPath = Join-Path -Path $backupDir -ChildPath "GPO_Backup_$suffix"
            New-Item -ItemType Directory -Path $finalBackupPath -Force | Out-Null
        }
    }

    $logDir = Join-Path -Path $PSScriptRoot -ChildPath 'Logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
    $logFile = Join-Path -Path $logDir -ChildPath "generate_$timestamp.log"

    $lgpoArgs = @('/b', $finalBackupPath)
    if (-not [string]::IsNullOrWhiteSpace($GpoName)) {
        $lgpoArgs += @('/n', $GpoName)
    }

    Write-Host "`n🔄 正在执行 LGPO 备份，目标：$finalBackupPath" -ForegroundColor Cyan
    $lgpoExitCode = Invoke-Lgpo -Executable $exePath -Arguments $lgpoArgs -LogFile $logFile
    if ($lgpoExitCode -ne 0) {
        Stop-WithError "备份失败，LGPO.exe 退出代码：$lgpoExitCode。日志：$logFile" $lgpoExitCode
    }

    $newBackup = @(Get-ChildItem -LiteralPath $finalBackupPath -Directory -ErrorAction Stop |
        Where-Object { $_.Name -match $guidPattern } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1)
    Write-Host "`n✅ 备份成功。" -ForegroundColor Green
    if ($newBackup.Count -gt 0) {
        Write-Host "📂 备份目录：$($newBackup[0].FullName)" -ForegroundColor Gray
    }
    Write-Host "📄 日志文件：$logFile" -ForegroundColor Gray
    Wait-ForExit
    exit 0
}
catch {
    Stop-WithError "发生未处理错误：$($_.Exception.Message)"
}
