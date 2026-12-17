-- 快捷键
-- 文档: https://wiki.hypr.land/Configuring/Basics/Binds/
--       https://wiki.hypr.land/Configuring/Basics/Dispatchers/

local vars = require("modules.vars")
local mod  = vars.mainMod

----------------------------------------------------------------------
-- 工具类
----------------------------------------------------------------------

hl.bind(mod .. " + ALT + L", hl.dsp.exec_cmd("hyprlock"))
hl.bind(mod .. " + ALT + S", hl.dsp.exec_cmd("qs ipc call saver preview"))
-- 拖十字校准多屏坐标(config/quickshell/calibrate/Calibrate.qml)
hl.bind(mod .. " + ALT + D", hl.dsp.exec_cmd("qs ipc call calib begin"))
-- 电源菜单:wlogout → quickshell(config/quickshell/osd/Power.qml)
hl.bind(mod .. " + ALT + M", hl.dsp.exec_cmd("qs ipc call power toggle"))
-- 电源键短按也走电源菜单。HHKB 的 Fn + 左上角发的就是 KEY_POWER;logind 那边用
-- /etc/systemd/logind.conf.d/10-power-key.conf 设成 HandlePowerKey=ignore,否则会直接关机。
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("qs ipc call power toggle"))

hl.bind(mod .. " + Q",      hl.dsp.window.close())
hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd("uwsm-app -- " .. vars.terminal))
hl.bind(mod .. " + E",      hl.dsp.exec_cmd(vars.fileManager))
hl.bind(mod .. " + T",      hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + P",      hl.dsp.window.pseudo())        -- dwindle
hl.bind(mod .. " + S",      hl.dsp.layout("togglesplit"))  -- dwindle

-- 截图:smart(拉框,<20px² 自动吸附窗口/显示器) / region / window / fullscreen
hl.bind("PRINT",             hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh"))
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh region"))
hl.bind(mod .. " + SHIFT + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh window"))
hl.bind(mod .. " + SHIFT + P", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh fullscreen"))
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))

-- 录屏:region(默认拉框) / window / fullscreen,再次按下停止并保存到 ~/Videos
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenrecord.sh"))

-- 框选解码二维码,结果进剪贴板
hl.bind(mod .. " + SHIFT + Q", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh qr"))

----------------------------------------------------------------------
-- 平铺:焦点 / 移动 / 缩放 / 工作区
----------------------------------------------------------------------

-- 焦点移动 (hjkl)
hl.bind(mod .. " + h", hl.dsp.focus({ direction = "l" }))
hl.bind(mod .. " + l", hl.dsp.focus({ direction = "r" }))
hl.bind(mod .. " + k", hl.dsp.focus({ direction = "u" }))
hl.bind(mod .. " + j", hl.dsp.focus({ direction = "d" }))

-- 窗口移动 (SHIFT + hjkl)
hl.bind(mod .. " + SHIFT + h", hl.dsp.window.move({ direction = "l" }))
hl.bind(mod .. " + SHIFT + l", hl.dsp.window.move({ direction = "r" }))
hl.bind(mod .. " + SHIFT + k", hl.dsp.window.move({ direction = "u" }))
hl.bind(mod .. " + SHIFT + j", hl.dsp.window.move({ direction = "d" }))

-- 切换工作区 / 把窗口移到工作区 (1-10)
for i = 1, 10 do
  local key = i % 10 -- 10 映射到按键 0
  hl.bind(mod .. " + " .. key,           hl.dsp.focus({ workspace = i }))
  hl.bind(mod .. " + SHIFT + " .. key,   hl.dsp.window.move({ workspace = i }))
end

-- 缩放当前窗口:细调 (SHIFT + 方向键 ±40) / 粗调 (CTRL + SHIFT + 方向键 ±160)
hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }))
hl.bind(mod .. " + SHIFT + right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }))
hl.bind(mod .. " + SHIFT + up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }))
hl.bind(mod .. " + SHIFT + down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }))
hl.bind(mod .. " + CTRL + SHIFT + left",  hl.dsp.window.resize({ x = -160, y = 0,    relative = true }))
hl.bind(mod .. " + CTRL + SHIFT + right", hl.dsp.window.resize({ x = 160,  y = 0,    relative = true }))
hl.bind(mod .. " + CTRL + SHIFT + up",    hl.dsp.window.resize({ x = 0,    y = -160, relative = true }))
hl.bind(mod .. " + CTRL + SHIFT + down",  hl.dsp.window.resize({ x = 0,    y = 160,  relative = true }))

-- 记忆/恢复窗口尺寸(按 应用:工作区 存取)
hl.bind(mod .. " + ALT + HOME", hl.dsp.exec_cmd("~/.config/hypr/scripts/winsize.sh save"))
hl.bind(mod .. " + HOME",       hl.dsp.exec_cmd("~/.config/hypr/scripts/winsize.sh restore"))

-- 特殊工作区(scratchpad)
hl.bind(mod .. " + grave",         hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mod .. " + SHIFT + grave", hl.dsp.window.move({ workspace = "special:scratchpad" }))

-- 第二个特殊工作区(aux):独立于 scratchpad(同一显示器同时只显示一个 special workspace)
hl.bind(mod .. " + TAB",         hl.dsp.workspace.toggle_special("aux"))
hl.bind(mod .. " + SHIFT + TAB", hl.dsp.window.move({ workspace = "special:aux" }))

-- 鼠标拖拽移动/缩放窗口
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

----------------------------------------------------------------------
-- 多媒体键(笔记本音量/亮度)
----------------------------------------------------------------------

-- locked: 锁屏时仍生效;repeating: 按住可连发
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
-- 亮度作用于聚焦的显示器:内屏 brightnessctl,外接屏 DDC/CI
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh up"),        { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh down"),      { locked = true, repeating = true })

-- 需要 playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })

----------------------------------------------------------------------
-- 远程桌面快捷键透传
----------------------------------------------------------------------

-- Hyprland 的 keybind 在合成器层就被吃掉,VNC/RDP 客户端根本收不到,所以连着远程
-- 桌面时按 SUPER+1 切的是本机 workspace 而不是对面那台的。进入 passthrough submap
-- 后只剩下面这一个退出键,其余按键(含 SUPER 组合)全部交给焦点窗口,于是原样送到远程。
--
-- 注意:退出键自身不透传,远程那台机器上用不了这个组合(当前 binds 里没占用它)。
local PASSTHROUGH_EXIT = mod .. " + SHIFT + ESCAPE"

hl.define_submap("passthrough", function()
    hl.bind(PASSTHROUGH_EXIT, function()
        hl.dispatch(hl.dsp.submap("reset"))
        hl.dispatch(hl.dsp.exec_cmd("notify-send -t 1500 -a Hyprland '快捷键透传' '已关闭'"))
    end)
end)

hl.bind(PASSTHROUGH_EXIT, function()
    hl.dispatch(hl.dsp.submap("passthrough"))
    hl.dispatch(hl.dsp.exec_cmd(
        "notify-send -t 1500 -a Hyprland '快捷键透传' '已开启 — 快捷键送往远程,SUPER+SHIFT+ESC 退出'"))
end)
