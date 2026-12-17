#!/usr/bin/env python3
"""改显示器坐标:立即生效,并写回 local/init.lua。

    monitor-position.py [--dry-run] DP-2=900,1915 [HDMI-A-1=2560,-12 ...]

由 quickshell/calibrate/Calibrate.qml 在确认时调用,也可以手动跑(拿旧坐标跑一遍就是撤销)。
成功时 stdout 每块屏一行 "名字 旧坐标 → 新坐标";失败时原因写 stderr,退出码非 0。
"""

import json
import re
import subprocess
import sys
import time
from pathlib import Path

CONFIG = Path.home() / ".config/hypr/local/init.lua"

CALL = re.compile(r"^[ \t]*hl\.monitor\(\{.*?\}\)", re.S | re.M)  # 行首锚定,跳过注释掉的
OUTPUT = re.compile(r'\boutput\s*=\s*(?:"([^"]*)"|(\w+))')
POSITION = re.compile(r'(\bposition\s*=\s*")[^"]*(")')
LOCAL = re.compile(r'^\s*local\s+(\w+)\s*=\s*"([^"]*)"', re.M)


def die(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def rewrite(text, targets):
    """只替换目标屏那条 hl.monitor 里的 position 值,返回 (新文本, 没找到的屏)。"""
    names = dict(LOCAL.findall(text))  # output 可能写成 PRIMARY 这样的变量
    missing = set(targets)

    def fix(call):
        out = OUTPUT.search(call[0])
        name = out and (out[1] if out[1] is not None else names.get(out[2]))
        if name not in targets:
            return call[0]
        x, y = targets[name]
        body, n = POSITION.subn(rf"\g<1>{x}x{y}\g<2>", call[0])
        if n:
            missing.discard(name)
        return body

    return CALL.sub(fix, text), missing


def positions():
    out = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, check=True).stdout
    return {m["name"]: (m["x"], m["y"]) for m in json.loads(out)}


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    targets = {}
    for arg in args:
        if arg == "--dry-run":
            continue
        m = re.fullmatch(r"([\w-]+)=(-?\d+),(-?\d+)", arg)
        if not m:
            die(f"参数格式不对: {arg}")
        targets[m[1]] = (int(m[2]), int(m[3]))
    if not targets:
        die(__doc__)

    before = positions()
    if unknown := targets.keys() - before.keys():
        die(f"没有这块显示器: {', '.join(sorted(unknown))}")

    # 先确认配置写得进去再动屏幕,避免"当场生效、重启丢失"
    text = CONFIG.read_text()
    new, missing = rewrite(text, targets)
    if missing:
        die(f"{CONFIG} 里没找到 {', '.join(sorted(missing))} 的 position,未做任何改动")

    if not dry:
        # 合成一次 eval,几块屏同时生效,中间不会出现临时重叠
        lua = "; ".join(f'hl.monitor({{ output = "{n}", position = "{x}x{y}" }})' for n, (x, y) in targets.items())
        res = subprocess.run(["hyprctl", "eval", lua], capture_output=True, text=True)
        if res.stdout.strip() != "ok":
            die(f"hyprctl eval 失败: {(res.stdout + res.stderr).strip()}")

        # 原地覆盖(不先截断):Hyprland 盯着这个文件自动重载,截断会让它有机会读到半截配置
        data = new.encode()
        with CONFIG.open("r+b", buffering=0) as f:
            f.write(data)
            f.truncate(len(data))

        deadline = time.monotonic() + 2
        while any(positions().get(n) != p for n, p in targets.items()):
            if time.monotonic() > deadline:
                die(f"配置已写入,但实际坐标没有变成预期值: {positions()}")
            time.sleep(0.1)

    for name, (x, y) in targets.items():
        print(f"{name} {before[name][0]}x{before[name][1]} → {x}x{y}")


if __name__ == "__main__":
    main()
