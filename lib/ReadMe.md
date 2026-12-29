# 说明

此库主要用于辅助编写使用HVCP的应用。现具有以下功能:

- 枚举Tap网卡（包括所有的Tap网卡及符合[HTap](../drv)命名规则的网卡）。
- 发送Mac数据帧
- 查询是否有Mac数据帧待接收
- 读取MAC数据帧

## 运行环境

此库可在以下环境运行:

- Windows Win32
- [MSYS2](https://msys2.org)
- [Cygwin](https://cygwin.org)
- Linux