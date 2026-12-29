# 说明

[htap.sh](htap.sh) 用于管理 Linux 下的 TAP 网卡，支持添加、删除和列出。命令参数与 Windows 版 [htap.bat](../win32/htap.bat) 对应，网卡命名遵循工程规则：`htap[序号]`，序号从 0 开始。

**注意：htap.sh添加的网卡没有持久化，如需长期使用需要设置开机脚本添加相应网卡**

# 使用

先进入 `drv/linux` 目录（或使用脚本的相对/绝对路径），然后执行：

```sh
sudo ./htap.sh add [N]
sudo ./htap.sh del NAME
./htap.sh list
./htap.sh help
```

`help` 也可写作 `--help`、`-h` 或 `/?`。命令及所输入的 `htap` 名称前缀不区分大小写，并会规范为小写 `htapN`；Linux 接口名本身区分大小写，其他大小写形式的已有接口名不会被当作 `htapN` 管理。若 `htap.sh` 没有执行权限，可用 `sudo sh htap.sh ...` 运行。

## 参数

| 命令 | 参数 | 说明 |
| --- | --- | --- |
| `add` | `[N]`（可选） | 添加 TAP 网卡。省略 `N` 时自动选择从 0 开始的最小空闲 `htapN`；给出 `N` 时创建 `htapN`，`N` 为 0 或没有前导零的正整数（例如 `3` 或 `htap3`）。指定名称已被任何网络接口占用时报错。 |
| `del` | `NAME`（必填） | 删除名称为 `NAME` 的 TAP 网卡。`NAME` 可以写 `htap3`，也可以只写序号 `3`。只删除名称精确匹配且符合 `htapN` 规则的 TAP 网卡；不存在或名称不合法时报错。`delete`、`remove` 是等效别名。 |
| `list` | 无 | 列出当前网络命名空间内所有 TAP 接口（含非持久 TAP）的接口名和接口索引（IFINDEX）。 |
| `help` | 无 | 显示命令行用法。 |

自动分配名称时，会检查本机所有网络接口（不仅限于 TAP），跳过已被占用的 `htapN`。Linux 接口名最长 15 个字符（`IFNAMSIZ` 为 16，包含结尾的 NUL），因此 `htapN` 中的数字部分最多 11 位；超长名称会按名称不合法处理。

# 示例

```sh
sudo ./htap.sh add          # 创建 htap0
sudo ./htap.sh add          # 创建 htap1
sudo ./htap.sh add 5        # 创建 htap5
./htap.sh list
sudo ./htap.sh del htap0
sudo ./htap.sh del 1
```

`htap.sh list` 输出两列，列名分别为 `NAME`、`IFINDEX`，以制表符分隔。合法 `htapN` 名称不带引号，其他已有 TAP 名称带双引号，例如：

```text
NAME	IFINDEX
htap0	8
"htpa0"	3
```

# 权限与返回码

- `add`、`del` 需要 root 权限，请使用 `sudo` 运行；脚本不会自动提权。`list`、`help` 不需要 root 权限。
- 通过 `sudo` 执行 `add` 时，新 TAP 接口的所有者会设置为发起 `sudo` 的用户（`SUDO_USER`），以便该用户后续打开 `/dev/net/tun` 使用此接口；直接以 root 执行时所有者为 root。`del` 需要 root 权限；即使接口当前正被其他进程打开，也会被强制删除，占用它的进程随后会失去该接口。
- 创建成功时输出类似 `[htap] Added TAP adapter: htap0 (ifindex 8)`；删除成功时输出类似 `[htap] Deleted TAP adapter: htap0 (ifindex 8)`。

# 运行环境

- Linux，内核支持 TUN/TAP，且存在 `/dev/net/tun`（若不存在，请加载 `tun` 模块或启用 TUN/TAP 支持）。
- 提供 `ip` 命令的 iproute2（需支持 `ip tuntap`）。`add` 还会在创建前检查 `/dev/net/tun`。
- 脚本创建的接口初始为 DOWN 状态，且未配置 IP 地址；可使用标准网络工具（例如 `sudo ip link set htap0 up`、`ip addr add ...`）继续配置。
