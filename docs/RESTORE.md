# 第二阶段改了什么，怎么还原

第二阶段会修改系统设置且不自动还原。下面逐项列出改动和手动还原方法。建议运行前先记下自己原来的时区、语言和 DNS 设置，或在专用机器/虚拟机上使用。

## 时区

- 改动：按代理出口所在地设置系统时区
- 还原：设置 → 时间和语言 → 日期和时间 → 时区，改回原来的（如「(UTC+08:00) 北京，重庆，香港特别行政区，乌鲁木齐」）

## 系统时钟 / NTP

- 改动：W32Time 服务设为自动启动，NTP 服务器改为多源（time.windows.com / pool.ntp.org / time.nist.gov）并强制同步
- 还原：一般无需还原，时钟准是好事。如需恢复默认：管理员 PowerShell 执行 `w32tm /config /manualpeerlist:"time.windows.com" /syncfromflags:manual /update` 后重启 W32Time 服务

## 地区（GeoID）与首选语言

- 改动：Windows 家庭位置改为出口所在国家，首选语言设为 en-US
- 还原：设置 → 时间和语言 → 语言和区域，把国家/地区和首选语言改回原来的

## DNS 服务器

- 改动：网卡 DNS 固定为指定服务器，禁用智能多宿主名称解析
- 还原：设置 → 网络和 Internet → 以太网/Wi-Fi → DNS 服务器分配改为「自动」；智能多宿主策略如需恢复，删除注册表 `HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient` 下的 `DisableSmartNameResolution` 值

## IPv6

- 改动：禁用网卡 IPv6 绑定
- 还原：控制面板 → 网络和共享中心 → 更改适配器设置 → 网卡属性，重新勾选「Internet 协议版本 6 (TCP/IPv6)」

## 定位传感器

- 改动：通过策略禁用 Windows 定位
- 还原：删除注册表 `HKLM\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors` 下的 `DisableLocation` 值，或在设置 → 隐私和安全性 → 位置中重新开启

## Chrome / Edge 浏览器策略

- 改动：浏览器界面语言设为 en-US，禁用本地字体枚举
- 还原：删除注册表 `HKLM\SOFTWARE\Policies\Google\Chrome` 与 `HKLM\SOFTWARE\Policies\Microsoft\Edge` 下本工具写入的值（ApplicationLocaleValue、SpellcheckLanguage、SpellcheckEnabled、DefaultLocalFontsSetting），重启浏览器

## WebRTC STUN 防火墙规则

- 改动：新增出站防火墙规则阻止 WebRTC STUN 端口
- 还原：Windows Defender 防火墙 → 高级设置 → 出站规则，删除本工具创建的规则

## Claude 快捷方式参数

- 改动：为 Claude 快捷方式写入启动参数
- 还原：右键快捷方式 → 属性 → 目标，删除追加的参数；或删除快捷方式重新创建

## 第一阶段的删除不可还原

第一阶段删除的配置、凭据、会话记录无法恢复，运行前务必备份想保留的内容（不要备份 deviceId / userId 等设备标识）。MachineGuid 重置后旧值不保留，如需记录请在运行前自行查看 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`。
