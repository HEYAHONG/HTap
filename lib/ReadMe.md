# 说明

此库主要用于辅助编写使用HVCP的应用。现具有以下功能:

- 枚举Tap网卡（包括所有的Tap网卡及符合[HTap](../drv)命名规则的网卡）。
- 发送Mac数据帧
- 查询是否有Mac数据帧待接收
- 读取MAC数据帧
- 获取与设置网卡MAC地址

Windows 实现同时支持 `drv\win32\dist.win7` 与 `drv\win32\dist.win10` 中的 TAP-Windows V9 驱动。

获取MAC地址无需额外权限；设置MAC地址需要相应系统权限（Windows 通常需要管理员权限，Linux 需要配置网络接口的权限）。Windows TAP驱动修改为新MAC时要求本地管理的单播地址，通过驱动配置并重启网卡完成；若目标地址与当前地址相同则按成功处理。Linux 通过 `SIOCSIFHWADDR` 设置。

## 运行环境

此库可在以下环境运行:

- Windows Win32
- [MSYS2](https://msys2.org)
- [Cygwin](https://cygwin.org)
- Linux
