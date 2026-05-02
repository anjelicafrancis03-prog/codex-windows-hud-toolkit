# 把本地维护状态做成一个透明 Windows HUD

我整理了一个 Windows 本地 HUD 工具包：**Codex Windows HUD Toolkit**。

它的目标不是做一个完整监控平台，而是提供一组轻量 PowerShell/WPF 模板，把本地维护状态以半透明 HUD 的方式挂在桌面上。

适合那些长期在 Windows 上使用 Codex、Clash/mihomo、本地 wrapper 和各种开发工具的人。

## 它解决什么问题

本地维护状态经常散落在很多地方：

- CPU 和内存状态在任务管理器里
- Clash/mihomo 节点状态在代理软件里
- 模型 profile 状态在本地配置里
- 切换、测试、调用动作藏在脚本里

这个工具包的思路是：

> 桌面上放一个极简透明 HUD，只显示安全状态，只触发受控 wrapper，不直接暴露私有配置。

## 包含什么

当前公开版包含：

- `codex-monitor-hud.ps1`：半透明桌面 HUD，显示 Windows CPU/内存、代理流量、模型/profile 状态。
- `clash-us-nodes-hud.ps1`：美国节点延迟 HUD。
- `clash-us-nodes-worker.ps1`：通过 mihomo named pipe 做节点延迟检查和选择切换。
- `sample-dashboard-api.ps1`：演示用 JSON wrapper，返回假数据。
- `start-maintenance-huds.ps1`：同时启动维护 HUD。
- `validate.ps1`：PowerShell parser 校验脚本。
- `skills/windows-maintenance-hud`：配套 Codex skill，用于让 AI agent 安全地维护、改造和发布这类 HUD。

## 效果图

全景图：

![Codex Windows HUD 全景图](../images/codex-windows-hud-toolkit/full-dashboard.png)

US Nodes 面板：

![US Nodes 面板](../images/codex-windows-hud-toolkit/us-nodes.png)

Codex Monitor 面板：

![Codex Monitor 面板](../images/codex-windows-hud-toolkit/codex-monitor.png)

## 安全模型

这个工具包最重要的设计点是：HUD 不直接读取敏感配置。

模型状态、profile 切换、测试、调用动作都应该放到本地 JSON wrapper 后面。

HUD 只调用 wrapper，读取结构化 JSON：

- `status-json`
- `list-json`
- `switch-json`
- `test-json`
- `call-json`

公开版示例只返回 `remote-a`、`remote-b`、`https://example.invalid/v1` 这类演示数据。

真实 API key、真实 base URL、真实 profile 名、真实 Clash 订阅和节点名，都不应该进入 HUD 或公开仓库。

## 为什么用 PowerShell/WPF

因为这个工具包关注的是本地 Windows 维护，不是跨平台产品。

PowerShell/WPF 的好处是：

- Windows 上直接可跑
- 适合做轻量透明窗口
- 容易调用本地脚本和 wrapper
- 不需要引入 Electron 或完整前端工程

这不是最华丽的技术路线，但足够直接、可改、可审查。

## 适合谁

适合：

- 在 Windows 上长期使用 Codex / AI coding tools 的人
- 想做本地维护 HUD 的人
- 想把敏感配置藏在 wrapper 后面，只让 UI 做安全动作的人
- 想用 PowerShell/WPF 快速做桌面状态面板的人

不适合：

- 想要完整商业监控平台的人
- 想要开箱即用管理真实模型配置的人
- 不想维护本地 wrapper 的人

## GitHub

公开仓库：

https://github.com/anjelicafrancis03-prog/codex-windows-hud-toolkit

License：MIT

## 当前状态

这是一个本地优先的模板工具包。

它更像一套安全边界和可运行样例，而不是一个成熟成品 App。

后续可以继续补：

- 更漂亮的 HUD 样式
- 更简单的 wrapper 示例
- 更清楚的 Clash/mihomo 适配说明
- 托盘启动器
- 可配置布局

真正值得复用的是这个原则：

> 桌面 HUD 可以显示状态，但敏感动作必须交给本地 wrapper 控制。
