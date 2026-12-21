#!/usr/bin/env python3
"""Generate docs/CODE_MAP.md: concise index of core scripts/shaders for fast symbol lookup.

Usage: python3 tools/gen_code_map.py   (run from repo root)
"""
import os
import re
import subprocess
from collections import Counter

OUT = "docs/CODE_MAP.md"
CORE = [
    "scripts/organs/organ_rig.gd", "scripts/surgery/surgery_system.gd", "scripts/hud.gd",
    "scripts/player_controller.gd", "scripts/interact/endoscope_mode.gd", "scripts/ui/endoscope_ui.gd",
    "scripts/interact/cross_section_view.gd", "scripts/body/vulva_flaps.gd", "scripts/interact/vagina_mode.gd",
    "scripts/ui/touch_controls.gd", "scripts/game_settings.gd", "scripts/game_root.gd",
    "scripts/surgery/surgery_geom.gd", "scripts/surgery/soft_organ.gd", "scripts/interact/uterus_balloon_tool.gd",
    "scripts/interact/ball_rod_tool.gd", "scripts/body/prolapse/prolapse_controller.gd",
    "scripts/organs/gut_physics.gd", "scripts/organs/uniform_flush.gd",
    "shaders/skin_xray.gdshader", "shaders/skin_xray_fade.gdshader", "shaders/skin_common.gdshaderinc",
    "shaders/organ.gdshader", "shaders/organ_common.gdshaderinc", "shaders/organ_vertex.gdshaderinc",
    "shaders/vulva_soft.gdshader", "shaders/uterus_balloon.gdshader",
]
GD_FUNC = re.compile(r"^(?:static\s+)?func\s+([A-Za-z_]\w*)")
SH_FUNC = re.compile(r"^[A-Za-z_]\w*(?:\s+[A-Za-z_]\w*)?\s+([A-Za-z_]\w*)\s*\([^;]*\)\s*\{")
MAX_FUNCS = 8


def tracked():
    out = subprocess.run(["git", "ls-files", "scripts", "shaders"], capture_output=True, text=True).stdout.split()
    return [p for p in out if re.search(r"\.(gd|gdshader|gdshaderinc)$", p) and os.path.exists(p)]


def role_of(path, lines):
    for l in lines[:15]:
        s = l.strip()
        if s.startswith(("##", "//")):
            s = s.lstrip("#/").strip()
            if s and not set(s) <= set("-=* "):
                return s[:72]
        if s.startswith("/*"):
            s = s.lstrip("/*").strip()
            if s:
                return s[:72]
    return os.path.splitext(os.path.basename(path))[0]


def funcs_of(path, lines):
    rx = GD_FUNC if path.endswith(".gd") else SH_FUNC
    return [(m.group(1), i) for i, l in enumerate(lines, 1) for m in [rx.match(l)] if m]


def main():
    files = tracked()
    src = {p: open(p, encoding="utf-8", errors="replace").read() for p in files}
    counts = Counter()
    for t in src.values():
        counts.update(re.findall(r"[A-Za-z_]\w*", t))
    tests = [p for p in files if p.startswith("scripts/tests/")]
    core = [p for p in CORE if p in src]
    missing = [p for p in CORE if p not in src]
    out = ["# CODE_MAP — 核心代码索引（自动生成）", "",
           "由 `python3 tools/gen_code_map.py` 生成；改动核心文件后请重新生成。先在这里定位文件 / 函数行号，再去大文件精确跳转，避免全库盲搜。",
           "",
           "格式：`文件 (行数, 函数数) — 职责`；下一行是关键函数 `名称:行号`（按全库引用次数挑选，最多 %d 个）。" % MAX_FUNCS,
           ""]
    for p in core:
        lines = src[p].splitlines()
        fs = funcs_of(p, lines)
        pub = [f for f in fs if not f[0].startswith("_")] or fs
        key = sorted(pub, key=lambda f: (-counts[f[0]], f[1]))[:MAX_FUNCS]
        key.sort(key=lambda f: f[1])
        out.append("- **%s** (%d 行, %d 函数) — %s" % (p, len(lines), len(fs), role_of(p, lines)))
        if key:
            out.append("  - " + ", ".join("%s:%d" % f for f in key))
    out += ["", "## 其他脚本（按行数，前 22）"]
    rest = [p for p in files if p not in core and not p.startswith("scripts/tests/")]
    rest.sort(key=lambda p: -len(src[p].splitlines()))
    for p in rest[:22]:
        out.append("- %s (%d 行) — %s" % (p, len(src[p].splitlines()), role_of(p, src[p].splitlines())))
    vt = sorted(p for p in tests if re.search(r"/v\d{4}", p))
    out += ["", "## 测试",
            "- `scripts/tests/`：%d 个测试；最新版本测试：%s" % (len(tests), ", ".join(os.path.basename(p)[:-3] for p in vt[-4:])),
            "- 精简运行：`python3 tools/run_test_brief.py <test_name>`（完整日志在 `/workspace/notes/wip/test-logs/`）"]
    if missing:
        out.append("")
        out.append("<!-- missing core files: %s -->" % ", ".join(missing))
    text = "\n".join(out) + "\n"
    open(OUT, "w", encoding="utf-8").write(text)
    print("%s: %d lines; missing=%s" % (OUT, text.count("\n"), missing))


if __name__ == "__main__":
    main()
