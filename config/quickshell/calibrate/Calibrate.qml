//
// 显示器位置校准 —— 每块屏画一个贯穿全屏的十字,把相邻两屏的同色线拖成一条直线,
// 屏幕的逻辑坐标就和物理摆放对上了。
//
//   qs ipc call calib begin     绑在 SUPER + ALT + D
//   qs ipc call calib cancel
//   qs ipc call calib state     当前待应用的坐标(JSON)
//   qs ipc call calib drag <屏> <dx> <dy>   等价于鼠标拖十字,给脚本/测试用
//
// 拖动规则(几何都在 align.js):
//   - 左右相邻只能上下拖,上下相邻只能左右拖;夹角里两个方向都行,挪开一个方向后自然只剩它。
//   - 线往下移 10 等于屏幕的 y 减 10,方向相反:线是"贴在物理位置上"的那个,屏幕去迁就它。
//   - 对齐是相对的,整体可能偏离原点(比如竖屏拖到 y = -24)。最终坐标会整体平移,让外框左上角
//     回到 (0, 0)。拖动过程仍用平移前的坐标算,平移只体现在卡片显示和最后应用上。
//   - 基准屏不参与相对移动。拖它的十字是换"在共享边的哪一点对齐":像素密度不同的两块屏只能对准
//     一个点,离这个点越远偏差越大,所以让用户自己挑。
//
// 拖动期间只挪线、不改屏幕坐标,确认后才一次性应用(hypr/scripts/monitor-position.py):
// 屏幕在指针下面跳动会反过来影响拖动本身。
//
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "align.js" as Align

Scope {
    id: calib

    // 坐标固定不动的那块屏;空串或不存在时取第一块
    property string anchorMonitor: ""

    property var before: []          // 打开时的屏幕 [{ name, x, y, w, h }]
    property var mons: []            // 拖动后的,基准屏固定不动
    readonly property var result: Align.toOrigin(calib.mons)   // 整体贴回原点,确认时应用这份
    property var refs: ({})          // 每对相邻屏在共享边上的对齐点
    property string selected: ""     // 方向键作用于哪块屏
    readonly property bool active: calib.mons.length > 0
    readonly property string anchor: calib.mons.some(m => m.name === calib.anchorMonitor)
        ? calib.anchorMonitor : (calib.mons[0]?.name ?? "")
    readonly property var lines: Align.lines(calib.mons, calib.refs)
    readonly property var changed: calib.result.filter(m => {
        const o = calib.find(calib.before, m.name);
        return o.x !== m.x || o.y !== m.y;
    })

    readonly property var palette: ["#0a84ff", "#ff9f0a", "#30d158", "#ff375f", "#bf5af2", "#64d2ff"]
    property var colors: ({})        // 参考线 key → 颜色,打开时定死,拖动中线增减也不换色

    function find(list, name) { return list.find(m => m.name === name) }

    function start(list): void {
        calib.before = list;
        calib.refs = Align.pinRefs(list, {});
        calib.colors = {};
        calib.mons = list;
        calib.paint();
        calib.selected = list.find(m => m.name !== calib.anchor)?.name ?? "";
    }

    function paint(): void {
        const c = Object.assign({}, calib.colors);
        for (const l of calib.lines)
            if (!(l.key in c)) c[l.key] = calib.palette[Object.keys(c).length % calib.palette.length];
        calib.colors = c;
    }

    function cancel(): void { calib.mons = [] }

    function reset(): void {
        calib.mons = calib.before;
        calib.refs = Align.pinRefs(calib.before, {});
    }

    // --- 拖动。一次手势 = beginDrag + 若干 drag(相对起点的总位移) ---
    property var gesture: null

    function beginDrag(name): void {
        calib.selected = name;
        calib.gesture = { mons: calib.mons, refs: calib.refs, axis: "" };
    }

    function drag(dx, dy): void {
        const g = calib.gesture, name = calib.selected;
        if (!g) return;
        if (name === calib.anchor) {
            calib.refs = Align.moveRefs(g.mons, g.refs, name, Math.round(dx), Math.round(dy));
            return;
        }
        const axes = Align.axes(g.mons, name);
        // 夹角里按主导方向选轴。真的挪动了才锁定:往被邻屏挡住的方向推没有位移,允许换方向再试
        const axis = g.axis || (axes.length === 2 ? (Math.abs(dx) > Math.abs(dy) ? "x" : "y") : axes[0]);
        if (!axis) return;
        const target = calib.find(g.mons, name)[axis] - Math.round(axis === "x" ? dx : dy);
        const next = Align.moveTo(g.mons, name, axis, target, calib.anchor);
        if (next !== g.mons) g.axis = axis;
        calib.mons = next;
        calib.refs = Align.pinRefs(next, g.refs);
        calib.paint();
    }

    function nudge(dx, dy): void {
        calib.beginDrag(calib.selected);
        calib.drag(dx, dy);
        calib.gesture = null;
    }

    function confirm(): void {
        const args = calib.changed.map(m => `${m.name}=${m.x},${m.y}`);
        calib.cancel();
        if (args.length === 0) return;
        apply.command = [Quickshell.env("HOME") + "/.config/hypr/scripts/monitor-position.py", ...args];
        apply.running = true;
    }

    Process {
        id: apply
        stdout: StdioCollector { id: applyOut }
        stderr: StdioCollector { id: applyErr }
        onExited: code => Quickshell.execDetached(["notify-send", "-a", "Hyprland",
            "-u", code === 0 ? "normal" : "critical",
            code === 0 ? "显示器位置已更新" : "显示器位置更新失败",
            (code === 0 ? applyOut.text : applyErr.text).trim()])
    }

    // 坐标以合成器为准,打开时现查一次
    Process {
        id: query
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: calib.start(JSON.parse(this.text).map(m => {
                const w = Math.round(m.width / m.scale), h = Math.round(m.height / m.scale);
                return { name: m.name, x: m.x, y: m.y, w: m.transform % 2 ? h : w, h: m.transform % 2 ? w : h };
            }))
        }
    }

    // 校准途中插拔/熄屏导致屏幕增减,手里的几何已经作废
    Connections {
        target: Quickshell
        function onScreensChanged(): void { calib.cancel() }
    }

    IpcHandler {
        target: "calib"
        // 不能叫 show,见 ../README.md 坑 15
        function begin(): void { if (!calib.active) query.running = true }
        function cancel(): void { calib.cancel() }
        function state(): string {
            return JSON.stringify({ active: calib.active, anchor: calib.anchor, selected: calib.selected,
                mons: calib.mons, result: calib.result, lines: calib.lines, changed: calib.changed.map(m => m.name) });
        }
        function drag(name: string, dx: int, dy: int): string {
            if (!calib.find(calib.mons, name)) return "no such monitor";
            calib.selected = name;
            calib.nudge(dx, dy);
            return this.state();
        }
    }

    LazyLoader {
        active: calib.active

        Variants {
            model: Quickshell.screens

            PanelWindow {
                id: win
                required property var modelData

                readonly property string name: win.modelData.name
                // 关闭的瞬间 mons 先清空、面板后销毁,中间这一拍用占位值兜住
                readonly property var mon: calib.find(calib.mons, win.name) ?? { x: 0, y: 0, w: 1, h: 1 }
                readonly property var orig: calib.find(calib.before, win.name) ?? win.mon
                readonly property var final: calib.find(calib.result, win.name) ?? win.mon
                readonly property bool isAnchor: win.name === calib.anchor
                readonly property bool isSelected: win.name === calib.selected
                readonly property var myLines: calib.lines.filter(l => l.a === win.name || l.b === win.name)

                // 十字中心:优先取和基准屏共享的线。离开夹角后某个方向的线会消失,此时停在它
                // 打开时的位置(否则手柄拖到一半会跳走);从来没有线的方向用屏幕中线。
                function center(axis, size) {
                    const pick = (lines, mon) => {
                        const own = lines.filter(l => l.axis === axis && (l.a === win.name || l.b === win.name));
                        const l = own.find(v => v.a === calib.anchor || v.b === calib.anchor) ?? own[0];
                        return l ? l.on - mon[axis] : undefined;
                    };
                    return pick(calib.lines, win.mon) ?? pick(Align.lines(calib.before, {}), win.orig) ?? size / 2;
                }
                readonly property real cx: win.center("x", win.mon.w)
                readonly property real cy: win.center("y", win.mon.h)

                screen: win.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; bottom: true; left: true; right: true }

                WlrLayershell.layer: WlrLayer.Overlay
                // hypruse 按 namespace 认覆盖层,launcher 开头的才算"会接走指针输入",
                // 否则它会按底下的窗口拦截点击
                WlrLayershell.namespace: "launcher-calibrate"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

                Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.8 }

                FocusScope {
                    anchors.fill: parent
                    focus: true

                    Keys.onPressed: event => {
                        event.accepted = true;
                        const step = event.modifiers & Qt.ShiftModifier ? 10 : 1;
                        switch (event.key) {
                        case Qt.Key_Escape: calib.cancel(); break;
                        case Qt.Key_Return:
                        case Qt.Key_Enter:  calib.confirm(); break;
                        case Qt.Key_R:      calib.reset(); break;
                        case Qt.Key_Left:   calib.nudge(-step, 0); break;
                        case Qt.Key_Right:  calib.nudge(step, 0); break;
                        case Qt.Key_Up:     calib.nudge(0, -step); break;
                        case Qt.Key_Down:   calib.nudge(0, step); break;
                        case Qt.Key_Tab: {
                            const i = calib.mons.findIndex(m => m.name === calib.selected);
                            calib.selected = calib.mons[(i + 1) % calib.mons.length].name;
                            break;
                        }
                        }
                    }

                    // 没有参考线的方向补一条暗线,只是为了让十字完整
                    Rectangle {
                        visible: !win.myLines.some(l => l.axis === "x")
                        x: win.cx - 1; width: 2; height: parent.height; color: "#33ffffff"
                    }
                    Rectangle {
                        visible: !win.myLines.some(l => l.axis === "y")
                        y: win.cy - 1; height: 2; width: parent.width; color: "#33ffffff"
                    }

                    Repeater {
                        // 用 ScriptModel 按 key 复用 delegate,拖动时不整列重建(../README.md 坑 6)
                        model: ScriptModel { values: win.myLines.map(l => l.key) }

                        Item {
                            id: ref
                            required property string modelData
                            readonly property var line: win.myLines.find(l => l.key === ref.modelData) ?? null
                            readonly property bool vertical: ref.line?.axis === "x"
                            readonly property real at: ref.line ? ref.line.on - win.mon[ref.line.axis] : 0
                            readonly property color tint: calib.colors[ref.modelData] ?? "#ffffff"
                            anchors.fill: parent

                            Rectangle {
                                x: ref.vertical ? ref.at - 1 : 0
                                y: ref.vertical ? 0 : ref.at - 1
                                width: ref.vertical ? 2 : parent.width
                                height: ref.vertical ? parent.height : 2
                                color: ref.tint
                            }
                            Text {
                                x: ref.vertical ? ref.at + 12 : parent.width / 4 - width / 2
                                y: ref.vertical ? parent.height / 4 : ref.at + 8
                                text: "对齐 " + (ref.line?.a === win.name ? ref.line?.b : ref.line?.a)
                                color: ref.tint
                                font { family: "Noto Sans"; pixelSize: 16 }
                            }
                        }
                    }

                    // 整屏都能拖,不必点准十字中心
                    MouseArea {
                        id: input
                        property real sx
                        property real sy
                        anchors.fill: parent
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        onPressed: event => { sx = event.x; sy = event.y; calib.beginDrag(win.name) }
                        onPositionChanged: event => calib.drag(event.x - sx, event.y - sy)
                        onReleased: calib.gesture = null
                        onCanceled: calib.gesture = null
                    }

                    // 十字中心的手柄,箭头亮 = 这个方向还能拖
                    Rectangle {
                        x: win.cx - width / 2
                        y: win.cy - height / 2
                        width: 88; height: 88; radius: 44
                        color: "transparent"
                        border { width: 2; color: win.isSelected ? "#f5f5f7" : "#66f5f5f7" }

                        Repeater {
                            model: [
                                { axis: "x", sign: -1, icon: "◀" }, { axis: "x", sign: 1, icon: "▶" },
                                { axis: "y", sign: -1, icon: "▲" }, { axis: "y", sign: 1, icon: "▼" }
                            ]
                            Text {
                                required property var modelData
                                readonly property real off: 60 * modelData.sign
                                x: parent.width / 2 - width / 2 + (modelData.axis === "x" ? off : 0)
                                y: parent.height / 2 - height / 2 + (modelData.axis === "y" ? off : 0)
                                text: modelData.icon
                                color: "#f5f5f7"
                                opacity: calib.active
                                    && Align.canDrag(calib.mons, win.name, modelData.axis, modelData.sign, calib.anchor) ? 1 : 0.15
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 20 }
                            }
                        }
                    }

                    // 信息卡放在十字对角的象限,打开时定好位置,拖动中不跟着跳
                    Rectangle {
                        id: card
                        property bool toRight: false
                        property bool toBottom: false
                        Component.onCompleted: {
                            card.toRight = win.cx < win.mon.w / 2;
                            card.toBottom = win.cy < win.mon.h / 2;
                        }
                        x: card.toRight ? parent.width - width - 64 : 64
                        y: card.toBottom ? parent.height - height - 64 : 64
                        width: info.width + 48
                        height: info.height + 40
                        radius: 16
                        color: "#f21c1c1e"
                        border { width: 1; color: win.isSelected ? "#66ffffff" : "#1affffff" }

                        MouseArea { anchors.fill: parent }   // 卡片上的点击不当成拖动

                        Column {
                            id: info
                            x: 24; y: 20
                            spacing: 10

                            Text {
                                text: win.name + (win.isAnchor ? " · 基准屏" : "")
                                color: "#f5f5f7"
                                font { family: "Noto Sans"; pixelSize: 22; weight: Font.DemiBold }
                            }
                            Text {
                                readonly property bool moved: win.final.x !== win.orig.x || win.final.y !== win.orig.y
                                text: `${win.orig.x}, ${win.orig.y}` + (moved ? `  →  ${win.final.x}, ${win.final.y}` : "")
                                color: moved ? "#ffd60a" : "#99f5f5f7"
                                font { family: "JetBrainsMono Nerd Font"; pixelSize: 18 }
                            }
                            Text {
                                text: win.isAnchor
                                    ? "其他屏向它对齐。拖动十字,选择在哪一点对齐"
                                    : win.myLines.length === 0
                                        ? "没有与其他屏相邻,无法拖动"
                                        : "拖动十字,让同色线跨屏连成直线"
                                color: "#99f5f5f7"
                                font { family: "Noto Sans"; pixelSize: 15 }
                            }
                            Row {
                                spacing: 10
                                Repeater {
                                    model: [
                                        { label: "确认 Enter", run: () => calib.confirm() },
                                        { label: "还原 R", run: () => calib.reset() },
                                        { label: "取消 Esc", run: () => calib.cancel() }
                                    ]
                                    Rectangle {
                                        id: btn
                                        required property var modelData
                                        required property int index
                                        width: label.width + 28; height: 36; radius: 9
                                        color: btn.index === 0 ? (hover.containsMouse ? "#409cff" : "#0a84ff")
                                                               : (hover.containsMouse ? "#33ffffff" : "#1affffff")
                                        Text {
                                            id: label
                                            anchors.centerIn: parent
                                            text: btn.modelData.label
                                            color: "#f5f5f7"
                                            font { family: "Noto Sans"; pixelSize: 15 }
                                        }
                                        MouseArea {
                                            id: hover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btn.modelData.run()
                                        }
                                    }
                                }
                            }
                            Text {
                                text: "方向键微调 1px · Shift 10px · Tab 换屏"
                                color: "#66f5f5f7"
                                font { family: "Noto Sans"; pixelSize: 13 }
                            }
                        }
                    }
                }
            }
        }
    }
}
