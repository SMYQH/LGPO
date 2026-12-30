# LGPO 本地组策略备份与恢复工具

本项目使用微软 `LGPO.exe` 备份和恢复 Windows 本地组策略。脚本运行时会检查管理员权限、文件路径和 LGPO 返回值，并将操作日志保存在 `Logs` 目录。

## 快速开始

1. 在 Windows 上把整个目录解压到本地磁盘。
2. 双击 `Run-Generate-GPO.bat` 备份当前策略。
3. 双击 `Run-Restore-GPO.bat` 恢复策略。
4. Windows 显示 UAC 提示时选择“是”。两个 BAT 会自动切换到管理员权限，并始终以脚本所在目录作为工作目录。

恢复策略会先在 `%TEMP%\GPO_Rollback` 创建当前策略的回滚备份。恢复失败时可以使用该目录中的备份手动执行 `LGPO.exe /g <回滚目录>`。

## PowerShell 命令

```powershell
# 交互式备份
.\Generate-GPO.ps1

# 自动化备份，不覆盖已有备份
.\Generate-GPO.ps1 -NonInteractive

# 覆盖当前目录下的 GUID 备份
.\Generate-GPO.ps1 -Force

# 恢复指定备份，并跳过确认
.\Restore-GPO.ps1 -BackupPath .\GPO_Backup\GPO_Backup_20260101_120000_000 -Force
```

`Generate-GPO.ps1 -NonInteractive` 在已有备份时会创建 `GPO_Backup_yyyyMMdd_HHmmss_fff` 子目录，避免覆盖旧数据。恢复脚本在根目录只有一个这样的子目录时会自动选择它。存在多个时间戳备份时，请显式传入 `-BackupPath`，避免误选策略。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `Generate-GPO.ps1` | 备份本地组策略 |
| `Restore-GPO.ps1` | 恢复本地组策略并刷新策略 |
| `Run-Generate-GPO.bat` | 双击启动备份，自动请求 UAC 管理员权限 |
| `Run-Restore-GPO.bat` | 双击启动恢复，自动请求 UAC 管理员权限 |
| `LGPO.exe` | 微软 LGPO 工具 |
| `Logs` | 自动生成的操作日志目录 |

## 运行要求

- Windows 10/11 或受支持的 Windows Server
- 管理员权限
- Windows PowerShell 5.1 或更高版本
- `LGPO.exe` 与脚本位于同一目录，除非通过 `-LGPOExePath` 指定其他路径

## 安全提示

恢复本地组策略会改变计算机安全配置。请先确认备份来源可信，并保留回滚备份。不要把包含敏感策略数据的 `GPO_Backup` 或 `Logs` 目录提交到公开仓库。

## 退出码

- `0` 表示操作成功。
- 非零值表示权限、路径、LGPO 或 `gpupdate` 失败。详细信息见控制台和 `Logs`。
