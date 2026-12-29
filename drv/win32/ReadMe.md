# 说明

[htap.bat](htap.bat) 与 [htap.ps1](htap.ps1) 是功能等效的 Windows TAP 网卡管理脚本，用于添加、删除和列出本机的 TAP-Windows 网卡。

网卡命名遵循工程规则：`htap[序号]`，序号从 0 开始。添加网卡时默认自动选择最小的空闲序号，即 `htap0`、`htap1`、`htap2`……；判断名称是否被占用时会检查本机所有网络连接名（包括非 TAP 连接及注册表中保留的名称）。

# 使用

## 命令

`cmd.exe` 中使用：

```bat
htap.bat add [N]
htap.bat del NAME
htap.bat list
htap.bat help
```

PowerShell 中使用：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\htap.ps1 add [N]
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\htap.ps1 del NAME
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\htap.ps1 list
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\htap.ps1 help
```

`help` 也可写作 `--help`、`-h` 或 `/?`。命令及网卡名前缀不区分大小写。

## 参数

| 命令 | 参数 | 说明 |
| --- | --- | --- |
| `add` | `[N]`（可选） | 添加 TAP-Windows 网卡。省略 `N` 时自动使用从 0 开始的最小空闲 `htapN`；给出 `N` 时创建 `htapN`，`N` 为 0 或没有前导零的正整数（例如 `3` 或 `htap3`）。指定名称已被占用时报错。 |
| `del` | `NAME`（必填） | 删除名称为 `NAME` 的 TAP 网卡。`NAME` 可以写 `htap3`，也可以只写序号 `3`。只会删除符合 `htapN` 命名规则的 TAP 网卡；不存在或名称不合法时报错。`delete`、`remove` 是等效别名。 |
| `list` | 无 | 列出本机所有 TAP-Windows 网卡的连接名及实例 ID。 |
| `help` | 无 | 显示命令行用法。 |

# 示例

在管理员命令提示符中进入 `drv\win32` 目录后执行：

```bat
htap.bat add
htap.bat add
htap.bat add 5
htap.bat list
htap.bat del htap0
htap.bat del 1
```

连续执行两次 `htap.bat add` 会依次创建 `htap0`、`htap1`。`htap.bat add 5` 会创建 `htap5`（若该名称未被占用）。PowerShell 下使用前文对应的 `powershell.exe ... -File .\htap.ps1` 命令即可，参数相同。

`htap.bat list` 输出两列，列名分别为 `NAME`、`INSTANCE_ID`，以制表符分隔，例如：

```text
NAME	INSTANCE_ID
htap0	ROOT\NET\0003
"本地连接"	ROOT\NET\0002
```

名称为合法 `htapN` 时不带引号，其他已有连接名带双引号。列表会列出所有 TAP-Windows 网卡；名称不符合 `htapN` 的网卡不会被 `del` 删除。

# 权限与返回码

- `add`、`del` 需要管理员权限，请从“以管理员身份运行”的命令提示符或 PowerShell 中执行。脚本不会自动提权，也不会自动重启。`list`、`help` 不需要管理员权限。
- 安装或删除被 Windows 接受但要求重启时，脚本会输出 `NOTE` 并按成功处理，返回 `0`，请在方便时重启。若添加在改名失败后回滚，回滚删除也可能输出待重启的 `NOTE`，但本次添加仍返回 `1`。

# 运行环境

脚本使用仓库内 `dist.win10`、`dist.win7` 中对应架构的工具：

- Windows 10/11：使用 `dist.win10\<arch>\devcon.exe`；
- Windows 主版本低于 10（如 Windows 7）：使用 `dist.win7\<arch>\tapinstall.exe`；
- 架构目录根据系统架构选择 `amd64`、`i386` 或 `arm64`。

`htap.bat` 由 `cmd.exe` 执行；`htap.ps1` 可使用 Windows PowerShell 5.1 或 PowerShell 7 执行。两者行为等效，按需选择其中一个即可。
