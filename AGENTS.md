# AGENTS.md — Codex CLI 须知（GODOTgame / 蒂法玉腹沙盒）

Codex 每次运行会自动读取本文件。细节见 `docs/HANDOFF.md`（环境 §3、发布 §4、铁律 §5、老失败 §8）。

## 分工
- 只改代码、写测试、跑测试。**不要 git commit / push，不要打 APK、不要发 Release**：这些由项目经理（PM）验收后完成。
- 不要动工作区里别人的未提交改动；不要 `git add -A` / stash / reset / checkout 别人的文件。
- 实验 / 诊断脚本放 `/workspace/notes/wip/`，不要放进仓库；`zdiag_*.gd` 用完删除。

## 环境
- Godot 4.7.2：`/home/box/bin/godot`。
- Python 一律用 `python3`（没有 `python` 命令）。
- 新 worktree 首次运行先导入：`/home/box/bin/godot --headless --path . --import`。

## 定位代码
- 先查 `docs/CODE_MAP.md`（核心文件行数 / 职责 / 关键函数行号；`python3 tools/gen_code_map.py` 重新生成），再去大文件精确跳转，少做全库盲搜。
- 临时脚本、诊断报告、日志一律放 `/workspace/notes/wip/`（持久化），**不要放 `/tmp`**（容器重启会清空）。

## 测试
- **推荐**：用精简测试脚本跑（输出只含退出码 / 耗时 / 首个错误块 / FAIL 与 fails= 汇总，省 token）：
  ```bash
  python3 tools/run_test_brief.py <name>
  ```
  完整原始日志存 `/workspace/notes/wip/test-logs/<name>.log`，需要细节时再按需查看（`rg` 过滤，别整篇 cat）。
- 等价的原始无头串行模板（**逐个串行，绝不并行**）：
  ```bash
  timeout 900 env HOME=/tmp /home/box/bin/godot --headless --fixed-fps 60 --path . -s res://scripts/tests/<name>.gd
  ```
- 结尾打印 `<name>: fails=N`，退出码 = (N > 0)。
- 每次改动只跑：本次聚焦测试 + 2–3 个相关旧测试；碰到手术 / 扯肠代码时必跑 `surgery_check` / `v0447_check`。
- 已知老失败（HANDOFF §8）条数不变就当老问题，不要去基线重跑；失败变多才对比基线。大范围回归只在用户要求打 APK 时做。
- 过时 / 被取代的测试要删或改成新语义，别让测试集越来越复杂。

## 沙箱
- 在 `workspace-write` 沙箱里 `.git` 是只读的：提交留给 PM。
- 沙箱里没有 `xvfb-run` / X11，跑不了真实渲染。改了着色器 / 渲染时，在结果里写明需要 PM 在沙箱外跑 OpenGL 检查：
  ```bash
  timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" /home/box/bin/godot --path . --rendering-driver opengl3 -s res://scripts/tests/fix_check.gd
  ```
  改了 `organ.gdshader` 还要跑 `v0480_mucosa_budget_check`。没改着色器 / 渲染就不做 OpenGL 检查。
- 机器没有 GPU，复现不了真机 Vulkan Mobile 的问题；真机相关改动写「待真机确认」。

## 铁律（HANDOFF §5）
- 新功能**不能破坏手术扯肠**等已有功能。
- **不做每帧网格重建**：形变走着色器 uniform（脏标记 + `uniform_flush.gd` 帧末统一写入）。
- **手机上不许出现 `SpotLight3D`**（含运行时新建 / 打开的）；新灯用 `OmniLight3D` / `DirectionalLight3D`。
- 脏器网格保持在 `ORGAN_LIGHT_LAYER`（`1 << 19`）；不照脏器的灯要排除这一层。
- `shaders/organ.gdshader` 展开 include 后语句数 ≤ **1315**（`v0480` 的上限，**不许调高**）；varying ≤ 9。要加先删别的，或改用贴图 / uniform。
- **禁止 skip-recompute**（球杆 / 阴道 / 脱垂的「空闲跳过重算」，已撤回，永不再用）。
- 球杆是刚性杠杆：向腹 55°，向背 / 左 / 右各 10°，别放宽。
- 手术透视保持 0.4.19 行为；Android 渲染器保持 Mobile，不加 `forward_plus`。
- 外部网址 / 素材不放进项目；不回显 PAT，不读、不打印、不改签名密钥。

## 版本与文档
- 版本号在 `export_presets.cfg`：`version/code` 每版 +1，`version/name` 如 `0.4.NN`。提交前先确认 PM 指定的版本号。
- **每个版本化改动都要同时更新** `export_presets.cfg`、`README.md`（顶部版本小节）和 `docs/HANDOFF.md`。
- 每个版本新增 `scripts/tests/vNNNN_check.gd`（连同它自己的 `.uid`）。
- 结束时报告：改了哪些文件、跑了哪些测试及 fails 数、需要 PM 补跑的检查。

长期规则见 `docs/PROJECT_RULES.md`，开始工作前请先阅读。
