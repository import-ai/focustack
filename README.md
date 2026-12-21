# Focustack

给 ADHD 用的 macOS 桌面待办悬浮窗。没有菜单栏图标，置顶在所有窗口之上；所在显示器上有应用全屏时（包括视频、演示等原地全屏）自动隐藏，退出全屏后自动回来。

> 以前叫 FocusStack。首次启动会把旧的待办数据和悬浮窗位置复制过来，旧数据原样保留。

## 用法

| 操作 | 作用 |
|---|---|
| `⌥Space` | 快速添加一条待办 |
| `⌥⇧Space` | 添加并 Pin |
| 点 ○ | 完成（1.5 秒内再点一次可撤销） |
| 点 📌 | Pin / 取消 Pin。Pin 的待办默认显示，其余的可折叠 |
| 展开「其余」后点底部「✓ 已完成」 | 看最近 7 天做完的事（按天分组，带完成时间），更早的点「更早 N 件」。点 ↺ 或 ✓ 恢复为未完成，右键可删除 |
| 点标题栏左边的 ⌄ | 一键全部收起（包括 Pin 的），只留一行标题和数量（📌 Pin 数、✓ 今天完成数）；再点展开。会记住 |
| 双击标题 | 重命名 |
| 右键 | Pin / 重命名 / 删除 |
| 拖动标题栏「待办」 | 移动位置（会记住；放在屏幕右半边时向左对齐） |
| 拖到另一台显示器 | 记成偏好显示器，每台显示器各记各的位置。偏好的那台不在时回到内建屏（合盖时用第一块屏），重新接上会自动回去 |
| ⚙ | 登录时自动启动、打开数据文件夹、退出 |

## 构建

只需要 Command Line Tools：

```bash
./scripts/build-app.sh            # 生成 build/Focustack.app
./scripts/build-app.sh --install  # 同时安装到 ~/Applications
./scripts/check.sh                # 数据逻辑自检
```

数据在 `~/Library/Application Support/Focustack/state.json`。

## 发布

CI（`.github/workflows/build.yml`）在 PR / main 上构建 Universal 的未签名 dmg 作为 artifact；
推 `v*` tag（须与 `Resources/Info.plist` 的 `CFBundleShortVersionString` 一致）时用组织的
Developer ID 签名、公证、staple，并发布到 GitHub Release：

```bash
git tag v0.1.3 && git push origin v0.1.3
```

调试用环境变量：`FOCUSTACK_DATA_DIR`（换数据目录）、`FOCUSTACK_EXPANDED=1`（启动即展开）、
`FOCUSTACK_SNAPSHOT_DIR`（把折叠 / 展开 / 已完成 / 全部收起四种状态截图到该目录后退出）。

## License

[Apache-2.0](LICENSE)
