# 说明

对于Linux系统而言，内核已经支持tap驱动，可直接使用。

对于windows而言采用，openvpn的tap驱动[tap-windows6](https://github.com/OpenVPN/tap-windows6)。

# 设备命名规则

本工程中无论是Linux还是Windows，网卡命名均为 `htap[网卡序号]`。其中网卡序号从0开始。

# 安装

## Linux

见[linux](linux)目录。通常需要root权限。

## Windows

见[win32](win32)目录。通常需要管理员权限。

