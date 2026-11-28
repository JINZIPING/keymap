# keymap

[English](README.md) | [简体中文](README.zh-CN.md)

轻量的 macOS 改键工具：一个二进制，规则用 Swift 写。不需要内核扩展或 DriverKit 驱动，不需要 root，也没有 GUI。

默认规则：

| 按键 | 行为 |
|---|---|
| **Caps Lock** | 和其他键组合时是 **Control**，单独按下松开是 **Esc** |
| **Tab + H / J / K / L** | **← ↓ ↑ →**，修饰键照样生效：Tab + Shift + H 向左选中 |
| 单独按 **Tab** | 仍是 Tab；Cmd‑Tab、Shift‑Tab、Ctrl‑Tab 不受影响 |

规则对所有已连接的键盘生效，之后插入的键盘也一样。

## 为什么做这个

[Karabiner-Elements](https://github.com/pqrs-org/Karabiner-Elements) 能做到这些，功能也多得多，但为此要装虚拟 HID 驱动、root 守护进程和设置 App。如果你只需要几个双功能键加一个层，keymap 只用 macOS 公开 API 就能做到：

- **HID 事件系统的 `UserKeyMapping`**（`hidutil` 用的就是它）：Caps Lock 在所有 App 之下就变成真正的 Control，密码框里也有效。
- **`CGEventTap`**：在上面一层实现「单击发 Esc」和 Tab 层。

所以没有会被系统更新弄坏的驱动，也没有任何东西以 root 运行。

## 安装

需要 macOS 13+，以及 Xcode 或 Command Line Tools（Swift 6）。

```bash
git clone https://github.com/JINZIPING/keymap.git
cd keymap
make install
```

`make install` 会做这些事：

1. 编译 release 版本并签名。
2. 复制到 `~/.local/bin/keymap`。用 `PREFIX=/usr/local`（命令行或 `config.mk` 里设置）可以装到别处。
3. 注册一个 LaunchAgent：登录时自动启动，崩溃后自动重启。

首次启动时，macOS 会请求权限，在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 keymap，大约 15 秒内就会生效。

> **重新编译后**：默认是临时签名（ad-hoc），每次替换二进制，macOS 都会忘记辅助功能权限，需要在列表里删掉旧条目再重新勾选。用证书签一次名就能避免，见[重新编译后保留权限](#重新编译后保留权限)。

### 重新编译后保留权限

macOS 对临时签名的二进制按精确哈希记住权限，对用证书签名的二进制则按「标识符 + 证书」记住。所以只要用任意代码签名证书签名，重新编译后权限也不会丢。步骤如下：

1. 准备一张证书，二选一：
   - **已有 Apple Development 证书**：直接用。Xcode 登录过 Apple ID 就能创建。
   - **没有的话，免费自建一张**：打开 **钥匙串访问**，选 **钥匙串访问 → 证书助理 → 创建证书…**，名称填 `keymap`，**身份类型**选「自签名根证书」，**证书类型**选「代码签名」。
2. 查看证书名称或 SHA-1：
   ```bash
   security find-identity -v -p codesigning
   ```
3. 在仓库里创建 `config.mk`（不会被 git 跟踪）并填上证书：
   ```bash
   cp config.mk.example config.mk
   # 编辑 config.mk：SIGN_IDENTITY = keymap
   ```
4. 运行 `make install`，最后再授权一次。之后每次 `make install` 都会保留权限。

签名在本机完成，证书一直留在你的钥匙串里，`config.mk` 已被 git 忽略。`keymap status` 会显示已安装的二进制是怎么签名的。

[Releases](https://github.com/JINZIPING/keymap/releases) 里提供预编译的通用二进制（同时支持 Apple 芯片和 Intel）。它没有经过公证；如果是用浏览器下载的，需要先清除隔离属性才能运行：`xattr -d com.apple.quarantine keymap`。

## 使用

```text
keymap run         前台运行（Ctrl-C 停止并恢复键盘）
keymap install     安装并启动 LaunchAgent
keymap uninstall   停止并移除 LaunchAgent，恢复键盘
keymap restart     重启 LaunchAgent
keymap status      查看运行状态和当前规则
keymap version     打印版本号
```

日志在 `~/Library/Logs/keymap.log`。完全卸载：

```bash
make uninstall
```

## 自定义规则

规则是 [`Sources/KeymapCore/DefaultConfig.swift`](Sources/KeymapCore/DefaultConfig.swift) 里的 Swift 值：

```swift
public static let `default` = Config(
    tapTimeout: 1.0,
    hidRemaps: [
        HIDRemap(from: .capsLock, to: .rightControl),
    ],
    dualRoleModifiers: [
        DualRoleModifier(key: .rightControl, tap: .escape),
    ],
    layers: [
        Layer(trigger: .tab, mappings: [
            .h: .leftArrow, .j: .downArrow, .k: .upArrow, .l: .rightArrow,
        ]),
    ]
)
```

| 规则 | 作用 | 生效层 |
|---|---|---|
| `HIDRemap` | 把一个物理键换成另一个，处处生效 | HID 事件系统 |
| `DualRoleModifier` | 修饰键单独点按时额外输出一个键。修饰键本身不会被延迟，组合键依然即时 | Event tap |
| `Layer` | 按住 `trigger` 时改写 `mappings` 中的键；单独点按 `trigger` 仍输出它本身 | Event tap |

`tapTimeout`：按住超过这个时长再松开，就不算单击，什么也不会输出。

改完后应用：

```bash
make test && make install
```

`make install` 会重新编译，并带着新规则重启 LaunchAgent。keymap 启动时会校验配置，比如用修饰键做层触发键这类无效配置，会直接拒绝运行。

## 原理

```
物理按键 ─► HID 事件系统 ─► CGEventTap（keymap）─► 各个 App
            Caps Lock → Right Control
                                 单独点按 Right Control → 追加 Esc
                                 按住 Tab：H J K L → 方向键
```

- **为什么映射成右 Control**：Caps Lock 映射到*右* Control，这样 event tap 能区分 Caps Lock 和真正的左 Control 键。
- **纯逻辑引擎**：所有判断都由 `KeymapCore` 里的 `Engine` 完成。它是不依赖 CoreGraphics 的纯状态机，有单元测试覆盖（`make test`）。`keymap` 目标只负责在 `CGEvent` 和引擎之间做转换。
- **退出时恢复键盘**：收到 `SIGINT`/`SIGTERM`/`SIGHUP` 时，keymap 会移除自己设置的 `UserKeyMapping` 条目。其他工具对*其他*按键的映射会保留；但如果原本就有针对 Caps Lock 的映射，keymap 运行期间会替换它，退出时会删除它。如果 keymap 崩溃，launchd 会把它重新拉起；想手动清掉映射，运行 `keymap uninstall`。
- **单实例**：同一时间只会有一个 `keymap run` 生效。前台再启动一个会直接退出；LaunchAgent 则会等前台那个结束后再接管。
- **插拔与唤醒**：插入新设备或系统唤醒时，会重新应用 HID 映射。

## 已知限制

- **安全输入**：在密码框里，或开启了终端的「安全键盘输入」时，macOS 不会把按键交给 event tap。这时 Caps Lock 仍是 Control，但单击 Esc 和 Tab 层会暂停，直到安全输入结束。
- **单击在松开时触发**：Esc 和 Tab 都在松开按键时才输出，所以长按 Tab 不会连续输入。
- **连打误触**：Tab 还没完全松开就按下 H/J/K/L，会得到方向键。按其他键则没问题：会先补上 Tab，再输出那个键。
- **物理右 Control**：外接键盘如果有物理右 Control 键，它的行为会和 Caps Lock 一样，单击也会输出 Esc。

## 排查问题

- **`keymap status` 显示 "running but not active yet"**：说明还在等权限，去辅助功能里授权。弹出授权提示后的 10 分钟内，keymap 会自动识别；如果你是之后才授权的，或者早就勾选了，运行 `keymap restart`（或把权限关掉再打开）。如果每次重新编译后都这样，请用证书签名，见[重新编译后保留权限](#重新编译后保留权限)。
- **键盘停在被改过的状态**：运行 `keymap uninstall`。实在不行，运行 `hidutil property --set '{"UserKeyMapping":[]}'`。

## 开发

```bash
swift build          # debug 编译
swift test           # 引擎单元测试
swift run keymap run # 从编译目录前台运行（Ctrl-C 停止；需先 `keymap uninstall` 停掉后台服务）
make dist            # 在 dist/ 下生成通用 release 压缩包
```

发布：推送一个 `vX.Y.Z` 格式的 tag，并且要和 `Sources/keymap/Support.swift` 里的 `Version.string` 一致。

## 许可证

[MIT](LICENSE)
