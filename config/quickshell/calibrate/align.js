// 显示器对齐的几何计算。纯函数,不碰 QML,方便单独用 node 测。
//
// 屏幕 = { name, x, y, w, h },都是 Hyprland 的逻辑坐标。
// 参考线 = 一对相邻屏共享边上的一个全局坐标点,两块屏各画一条穿过它的长线:
//   左右相邻 → 水平线(axis "y",on 是全局 y);上下相邻 → 竖线(axis "x",on 是全局 x)。
// 线在某块屏上的位置 = on - 屏幕原点。所以线往下移 10,等价于屏幕的 y 减 10 —— **方向相反**。
.pragma library

function overlap(a0, a1, b0, b1) { return Math.min(a1, b1) - Math.max(a0, b0); }

// 返回 "y"(左右相邻,可沿 y 错动)/ "x"(上下相邻)/ ""(不相邻)
function adjacency(a, b) {
    if ((a.x + a.w === b.x || b.x + b.w === a.x) && overlap(a.y, a.y + a.h, b.y, b.y + b.h) > 0) return "y";
    if ((a.y + a.h === b.y || b.y + b.h === a.y) && overlap(a.x, a.x + a.w, b.x, b.x + b.w) > 0) return "x";
    return "";
}

function overlapArea(mons, name) {
    const m = mons.find(v => v.name === name);
    return mons.reduce((sum, o) => o === m ? sum : sum
        + Math.max(0, overlap(m.x, m.x + m.w, o.x, o.x + o.w))
        * Math.max(0, overlap(m.y, m.y + m.h, o.y, o.y + o.h)), 0);
}

// 从基准屏出发、沿相邻关系能走到几块屏
function reachable(mons, anchor) {
    const seen = [mons.find(m => m.name === anchor)];
    for (let i = 0; i < seen.length; i++)
        for (const m of mons)
            if (!seen.includes(m) && adjacency(seen[i], m)) seen.push(m);
    return seen.length;
}

// 这块屏当前能沿哪些轴拖。在夹角里两个轴都有;一旦沿一个轴挪开,另一侧的邻居就不再相邻,
// 自然只剩一个轴;挪回夹角又恢复。不需要额外记状态。
function axes(mons, name) {
    const m = mons.find(v => v.name === name);
    return ["x", "y"].filter(ax => mons.some(o => o !== m && adjacency(m, o) === ax));
}

function shifted(mons, name, axis, delta) {
    return mons.map(m => m.name !== name ? m : Object.assign({}, m, { [axis]: m[axis] + delta }));
}

// 整体平移,让所有屏的外框左上角落在 (0, 0)。相对位置不变。
function toOrigin(mons) {
    const dx = Math.min(...mons.map(m => m.x)), dy = Math.min(...mons.map(m => m.y));
    return mons.map(m => Object.assign({}, m, { x: m.x - dx, y: m.y - dy }));
}

// 不能新增重叠,也不能让任何屏从整体里断开
function legal(before, after, name, anchor) {
    return overlapArea(after, name) <= overlapArea(before, name)
        && reachable(after, anchor) >= reachable(before, anchor);
}

// 把屏幕沿 axis 挪到 target,一次 1px,碰到不合法就停在最后一个合法位置
function moveTo(mons, name, axis, target, anchor) {
    if (name === anchor || !axes(mons, name).includes(axis)) return mons;
    let cur = mons;
    for (;;) {
        const left = target - cur.find(m => m.name === name)[axis];
        if (left === 0) return cur;
        const next = shifted(cur, name, axis, Math.sign(left));
        if (!legal(cur, next, name, anchor)) return cur;
        cur = next;
    }
}

// 十字能否往 (axis, sign) 方向走;注意屏幕是反着动的
function canDrag(mons, name, axis, sign, anchor) {
    // QML 里 mons 和由它推出的 anchor 不是同一拍更新的,打开/关闭瞬间会拿旧名字来问
    if (![name, anchor].every(n => mons.some(m => m.name === n))) return false;
    return name === anchor
        ? axes(mons, name).includes(axis)
        : moveTo(mons, name, axis, mons.find(m => m.name === name)[axis] - sign, anchor) !== mons;
}

function pairKey(a, b, axis) { return [a.name, b.name].sort().join("|") + "|" + axis; }

// 所有参考线。refs 记录每对屏选定的全局坐标,没记录的取共享边中点;
// 超出当前共享边的夹回边内,保证线始终在两块屏上都看得见。
function lines(mons, refs) {
    const out = [];
    for (let i = 0; i < mons.length; i++) {
        for (let j = i + 1; j < mons.length; j++) {
            const a = mons[i], b = mons[j], axis = adjacency(a, b);
            if (!axis) continue;
            const len = axis === "x" ? "w" : "h";
            const lo = Math.max(a[axis], b[axis]);
            const hi = Math.min(a[axis] + a[len], b[axis] + b[len]);
            const key = pairKey(a, b, axis);
            const want = refs[key] ?? Math.round((lo + hi) / 2);
            out.push({ key: key, axis: axis, a: a.name, b: b.name, on: Math.max(lo, Math.min(hi, want)) });
        }
    }
    return out;
}

// 把当前的参考线位置固化下来。已有记录的保持不变,否则拖动时中点会跟着漂。
function pinRefs(mons, refs) {
    const out = Object.assign({}, refs);
    for (const l of lines(mons, refs)) if (!(l.key in out)) out[l.key] = l.on;
    return out;
}

// 拖基准屏的十字:屏幕不动,只换"在共享边的哪一点对齐"
function moveRefs(mons, refs, anchor, dx, dy) {
    const out = Object.assign({}, refs);
    for (const l of lines(mons, refs)) {
        if (l.a !== anchor && l.b !== anchor) continue;
        const probe = Object.assign({}, refs, { [l.key]: l.on + (l.axis === "x" ? dx : dy) });
        out[l.key] = lines(mons, probe).find(v => v.key === l.key).on;
    }
    return out;
}
