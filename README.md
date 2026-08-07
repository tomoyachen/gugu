# Gugu — 原生 macOS 状态栏股票小工具

菜单栏显示股票涨跌幅的 AppKit 小工具。A股（沪/深/京）+ 港股 + 美股，数据来自腾讯免费接口（无需 key）。

## 功能

- **状态栏**：SF Symbol 图标；左键打开下拉面板，右键在「图标 ↔ 涨幅」之间切换。
- **涨幅模式**：显示自选列表**前 3 只**（`名称 价格 涨幅`，如 `茅 1328.36 -2.25%`）。名称保持默认色，只有价格和涨幅跟随涨跌颜色。
- **展示样式**：默认（全名 `贵州茅台 1328.36 -2.25%`）/ 简洁（首字 `茅 1328.36 -2.25%`，默认）/ 隐蔽（仅涨跌幅 `-2.25%`）。
- **默认自选**：首次启动为上证指数（`sh000001`）。
- **下拉面板**：顶部搜索框（按名称或代码搜索），下方自选列表（名称 / 代码 / ✕ 移除），右下角齿轮设置按钮。列表中的股票名不随涨跌着色。
- **设置**：刷新间隔（0.5s / 1s / 5s）、开机启动（是 / 否，默认否）、展示样式（默认 / 简洁 / 隐蔽）、涨跌颜色（默认 / 红涨绿跌 / 绿涨红跌）、退出。
- 自选、刷新间隔、颜色方案、涨幅模式均持久化（UserDefaults）。

## 构建与运行

```bash
./build.sh          # 生成 Gugu.app（LSUIElement，无 Dock 图标）
open Gugu.app       # 运行
```

打包分发（dmg）：
```bash
./Scripts/make_dmg.sh   # 带样式的 dmg：磁盘图标 + 引导背景 + Applications 拖拽布局，产物 dist/Gugu.dmg
./dist.sh               # 快速 dmg：通用二进制（arm64+x86_64）+ ad-hoc 签名，无样式，产物 dist/Gugu.dmg
```

开发迭代（无需打包）：
```bash
swift run Gugu
```

> ⚠️ 注意：`swift run` 出来的裸进程没有 bundle identifier，**无法发送系统通知**
> （提醒、开机启动 这类能力会被跳过）。`swift run` 下提醒触发时会打印到终端
> （`Gugu [dev] 提醒触发 …`）。要测试真实通知，请用 `./build.sh` 打包后
> `open Gugu.app`。

自检（跑一遍真实数据管线后退出）：
```bash
swift run Gugu --selftest
```

## 数据源

腾讯财经免费接口，GBK 编码：

- 搜索：`https://smartbox.gtimg.cn/s3/?q={关键词}&t=all`（名称以 `\uXXXX` 转义，解析时需还原）
- 行情：`https://qt.gtimg.cn/q=sh600519,hk00700,usAAPL`（A股/港股/美股字段布局一致，涨跌幅在第 32 个字段）
- 美股代码需从 smartbox 的小写带后缀形式（如 `tme.n`）归一化为 `usTME`。

## 手动验证清单

| 操作 | 预期 |
|---|---|
| 启动 | 菜单栏出现图表图标，无 Dock 图标；首次自选=上证指数 |
| 右键 | 切换为涨幅文本（如 `上 3822.28 +0.33%`，名称默认色、价格/涨幅随颜色），再右键恢复图标 |
| 左键 | 打开面板、搜索框聚焦；点外部关闭 |
| 搜索 `600519` / `茅台` | 出结果；点击加入自选并立即刷新 |
| 搜索 `腾讯` / `apple` | 港股/美股结果可添加并显示行情 |
| 点 ✕ | 该行移除，状态栏涨幅同步更新 |
| 齿轮→刷新间隔 | 状态栏刷新频率随之变化（实时生效） |
| 齿轮→展示样式 | 默认/简洁/隐蔽 切换，状态栏实时生效 |
| 齿轮→涨跌颜色 | 默认=中性色；红涨绿跌/绿涨红跌切换（仅状态栏价格/涨幅生效） |
| 齿轮→开机启动 | 是=注册为登录项（开机自动启动），否=取消；默认否 |
| 齿轮→退出 | 应用退出 |

## 项目结构

```
Sources/Gugu/
├── main.swift                    # 入口（含 --selftest）
├── AppDelegate.swift
├── AppState.swift                # 唯一中枢：自选+设置+行情缓存+刷新定时器+观察者
├── SelfTest.swift                # 数据管线自检
├── Models/Stock.swift            # 搜索结果模型
├── Models/Quote.swift            # 行情模型
├── Networking/StockAPIClient.swift  # 腾讯搜索/行情 + GBK/\uXXXX 解码
├── Stores/SettingsStore.swift    # ColorScheme + 设置持久化
├── Stores/WatchlistStore.swift   # 自选持久化
├── StatusBar/StatusBarController.swift  # NSStatusItem + 左右键路由 + NSPopover
├── StatusBar/GainsTitleBuilder.swift    # 涨幅标题构建
└── Popover/PopoverViewController.swift  # 搜索框 + 表格 + 设置菜单
```
