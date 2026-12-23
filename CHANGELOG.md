# Changelog

## v1.0.0 — 2026-12-23

首个公开版本。

- 第一阶段：Claude Code / 桌面端历史残留扫描清理（含 MSIX 沙盒、Claude-3p、MCP 日志、原生安装本体），删除前停 Cowork 服务，VS Code 扩展复活提醒，MachineGuid 重置
- 第二阶段：按代理出口自动对齐时区、地区、语言、DNS、浏览器策略；新增系统时钟校准（多源 NTP + HTTPS 参考时间校验偏差）
- 第三阶段：逐项环境检测，时区按 UTC 偏移比对，新增时钟偏差检查
- 附带 AnyTLS 链式代理配置模板（AnTSL.yaml）
- 文档：真家宽 IP 验真指南（docs/IP-CHECK.md）、系统设置还原指南（docs/RESTORE.md）
