<#
.SYNOPSIS
    使用 LGPO.exe 从备份目录恢复本地组策略。

.DESCRIPTION
    恢复前先把当前策略备份到 TEMP 下的 GPO_Rollback 目录，以便手动回滚。
    脚本会校验备份目录、记录日志，并单独保存 LGPO.exe 与 gpupdate 的退出码。

.PARAMETER BackupPath
    包含 GUID 备份目录的路径，默认是脚本目录下的 GPO_Backup。
    如果该目录只有一个时间戳子目录，脚本会自动使用它。

.PARAMETER LGPOExePath
    LGPO.exe 路径，默认是脚本目录下的 LGPO.exe。

.PARAMETER NonInteractive
    不显示确认提示，适合自动化调用。

.PARAMETER Force
    跳过恢复确认。备份校验仍然执行。

.EXAMPLE
    .\Restore-GPO.ps1
    .\Restore-GPO.ps1 -BackupPath '.\GPO_Backup\GPO_Backup_20260101_120000_000' -Force
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$BackupPath = (Join-Path -Path $PSScriptRoot -ChildPath 'GPO_Backup'),
    [Parameter()]
    [string]$LGPOExePath = (Join-Path -Path $PSScriptRoot -ChildPath 'LGPO.exe'),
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

function Get-GuidFolders {
    param([Parameter(Mandatory = $true)][string]$Path)
    $guidPattern = '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
    return @(Get-ChildItem -LiteralPath $Path -Directory -ErrorAction Stop |
        Where-Object { $_.Name -match $guidPattern })
}

try {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8

    Write-Host '========================================' -ForegroundColor Cyan
    Write-Host '   本地组策略恢复工具 (LGPO Restore)   ' -ForegroundColor Cyan
    Write-Host '========================================' -ForegroundColor Cyan

    if ($env:OS -ne 'Windows_NT') {
        Stop-WithError '此工具只能在 Windows 上运行。'
    }
    if (-not (Test-IsAdministrator)) {
        Stop-WithError '此脚本必须以管理员身份运行。请双击 Run-Restore-GPO.bat，或使用管理员 PowerShell。'
    }

    $exePath = ConvertTo-FullPath $LGPOExePath
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        Stop-WithError "找不到 LGPO.exe：$exePath"
    }

    $requestedBackupPath = ConvertTo-FullPath $BackupPath
    if (-not (Test-Path -LiteralPath $requestedBackupPath -PathType Container)) {
        Stop-WithError "找不到备份文件夹：$requestedBackupPath"
    }

    $restorePath = $requestedBackupPath
    $guidFolders = @(Get-GuidFolders $restorePath)
    if ($guidFolders.Count -eq 0) {
        $nestedCandidates = @(
            Get-ChildItem -LiteralPath $restorePath -Directory -ErrorAction Stop |
            Where-Object { @(Get-GuidFolders $_.FullName).Count -gt 0 }
        )
        if ($nestedCandidates.Count -eq 1) {
            $restorePath = $nestedCandidates[0].FullName
            $guidFolders = @(Get-GuidFolders $restorePath)
            Write-Host "📁 自动选择唯一的时间戳备份：$restorePath" -ForegroundColor Cyan
        }
        else {
            Stop-WithError '备份目录中没有唯一可用的 GUID 备份。请将 -BackupPath 指向实际的时间戳备份目录。'
        }
    }

    Write-Host "✅ 找到 $($guidFolders.Count) 个 GPO 备份。" -ForegroundColor Green

    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
    $rollbackRoot = Join-Path -Path $env:TEMP -ChildPath 'GPO_Rollback'
    $preRestoreBackup = Join-Path -Path $rollbackRoot -ChildPath "PreRestore_$timestamp"
    New-Item -ItemType Directory -Path $preRestoreBackup -Force | Out-Null

    $logDir = Join-Path -Path $PSScriptRoot -ChildPath 'Logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $rollbackLog = Join-Path -Path $logDir -ChildPath "rollback_$timestamp.log"
    $restoreLog = Join-Path -Path $logDir -ChildPath "restore_$timestamp.log"

    Write-Host "`n🔄 正在备份当前策略：$preRestoreBackup" -ForegroundColor Cyan
    $rollbackExitCode = Invoke-Lgpo -Executable $exePath -Arguments @('/b', $preRestoreBackup) -LogFile $rollbackLog
    if ($rollbackExitCode -ne 0) {
        Stop-WithError "当前策略备份失败，已终止恢复。LGPO.exe 退出代码：$rollbackExitCode。日志：$rollbackLog" $rollbackExitCode
    }
    if (@(Get-GuidFolders $preRestoreBackup).Count -eq 0) {
        Stop-WithError "当前策略备份没有生成有效的 GUID 目录，已终止恢复。日志：$rollbackLog"
    }

    if (-not ($NonInteractive -or $Force)) {
        $confirm = (Read-Host '即将覆盖本机组策略，确认继续？(y/N)').Trim()
        if ($confirm -notin @('y', 'Y')) {
            Write-Host "已取消。当前策略备份保留在：$preRestoreBackup" -ForegroundColor Gray
            exit 0
        }
    }

    Write-Host "`n🔄 正在恢复组策略：$restorePath" -ForegroundColor Cyan
    $restoreExitCode = Invoke-Lgpo -Executable $exePath -Arguments @('/g', $restorePath) -LogFile $restoreLog
    if ($restoreExitCode -ne 0) {
        Stop-WithError "策略恢复失败，LGPO.exe 退出代码：$restoreExitCode。回滚备份：$preRestoreBackup" $restoreExitCode
    }

    Write-Host "✅ 策略文件恢复成功。" -ForegroundColor Green
    Write-Host "`n🔄 正在刷新组策略 (gpupdate /force)..." -ForegroundColor Cyan
    & gpupdate.exe /force 2>&1 | ForEach-Object { Write-Host $_ }
    $gpupdateExitCode = if ($null -eq $LASTEXITCODE) { 1 } else { [int]$LASTEXITCODE }

    if ($gpupdateExitCode -eq 0) {
        Write-Host '✅ 组策略刷新完成。' -ForegroundColor Green
    }
    else {
        Write-Host "⚠️ gpupdate 失败，退出代码：$gpupdateExitCode。策略文件已恢复，建议重启后重试。" -ForegroundColor Yellow
    }

    Write-Host "`n📄 恢复日志：$restoreLog" -ForegroundColor Gray
    Write-Host "🔄 回滚备份：$preRestoreBackup" -ForegroundColor Gray
    Wait-ForExit
    if ($gpupdateExitCode -ne 0) { exit $gpupdateExitCode }
    exit 0
}
catch {
    Stop-WithError "发生未处理错误：$($_.Exception.Message)"
}
