---
name: hypr-desktop
description: >
  本机(Arch + Hyprland 三屏)桌面自动化的约定与实测经验,配合 hypruse 使用。需要在这台机器上
  截图看效果、移动光标、点击、拖动、模拟按键,或验证 waybar / quickshell / Hyprland 外观改动时,
  先读本 skill。Use when screenshotting, clicking, dragging, typing, or visually verifying UI on this
  machine's Hyprland desktop, especially Quickshell overlays, waybar, and multi-monitor layouts.
---

# 本机桌面自动化

动词和通用流程看 `hypruse` skill 与 `hypruse <verb> --help`,这里只写它不知道的本机经验。
不要再手写虚拟鼠标客户端,也不要用 ydotool。

## 先选最省的观测手段

1. 有状态接口就读状态:`qs ipc show` 列出 quickshell 的接口,`qs ipc call <target> state` 之类直接给 JSON;
   窗口、工作区、显示器用 `hypruse desktop`。坐标、开关这类断言一律靠状态,不靠看图。
2. 只有"长什么样"才截图。屏幕上常有聊天和工作内容:只截需要的窗口或区域,看完删掉。
   `hypruse` 的截图存在 `$XDG_RUNTIME_DIR/hypruse/`,自动只留最近 20 张,重启即清。

## 截图

- `hypruse screenshot` 不带参数只截**焦点屏**,也没有按显示器名截的参数。指定某块屏用
  `--region x,y,WxH`,数值抄 `hypruse desktop` 的 monitor 行。坐标会随校准变,不要背。
- waybar、通知、quickshell 覆盖层是 layer surface,不是窗口,`--window` 截不到,用 `--region`。
- 窗口截图对隐藏工作区里的窗口也有效,不用切过去。
- 截图换算全局坐标:`geometry[:2] + 像素 / scale`。三块屏(1.5 / 1.6 / 旋转 90° 的 1.5)实测误差
  在 0.4 逻辑像素内。

## 鼠标与键盘

- 用户就坐在这台机器前,鼠标键盘是共用的:操作前说一声,记下 `hyprctl cursorpos` 和
  `hyprctl activewindow`,结束后移回光标,并确认焦点也回到了原窗口(在别的屏操作过时,焦点可能暂时跑掉)。
- 默认是后台模式:落点不在当前焦点窗口上时,`pointer` 会拒绝(退出码 3)。盖在上面的覆盖层只有
  namespace 在 hypruse 的内置名单里才会被认出来(`hypruse desktop` 里 layer 行的 `kind` 是
  `launcher` 而不是 `unknown`),认出来就放行。自己写的全屏交互覆盖层,namespace 用 `launcher-` 开头;
  校准(`launcher-calibrate`)和电源菜单(`quickshell:session`)已经这样命名。
- 不要为了绕过拒绝加 `--foreground`:它连保护一起关掉,覆盖层没开时会点到用户的窗口上。
- `pointer drag` 成功只代表事件发出去了,要用 `state` 之类另行确认效果。
- 需要分步的拖动用 `hypruse sequence` 里的 `down` / `move` / `up`。
- 独占键盘的覆盖层(校准、电源菜单)用不带 `--window` 的 `hypruse keyboard key` 就能收到按键。
  电源菜单里 `r` / `s` 会直接重启 / 关机,不要对它发字母键。
- Chrome、VSCode、Obsidian 没有开无障碍树,`ui` / `click_ui` 用不了,走截图 + `zoom`。
  `hypruse a11y on` 会改整个会话的设置,不要自己开。网页优先用 `magpie-browser`。

## 本机背景

- 三块屏的角色和当前坐标:`~/.config/hypr/local/init.lua`。
- quickshell 热重载、查日志、`sed -i` 的坑:`~/dotfiles/CLAUDE.md`。
- quickshell 组件和 IPC 接口:`~/dotfiles/config/quickshell/README.md`。
