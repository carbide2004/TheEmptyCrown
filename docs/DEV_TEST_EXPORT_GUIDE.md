# 开发、隔离测试与 Windows 导出指南（Clean Checkout -> Isolated Test -> Windows Export）

本文档说明如何从干净的仓库检出状态，完成本地环境准备、**隔离用户目录的自动化测试**，以及 **Windows Desktop 发布包导出**。

---

## 1. 环境前置条件

- **Godot 引擎**：Godot **4.7.2 Standard**（GDScript 版，无需 .NET/C#）
  - 命令行版：`Godot_v4.7.2-stable_win64_console.exe`
  - 图形界面版：`Godot_v4.7.2-stable_win64.exe`
- **Shell**：PowerShell 7 (`pwsh`)
- **可选（美术管线）**：Python 3.10+（仅在运行 `tools/process_sprites.py` 处理 `art_raw/` 时需要）

> 默认脚本假设 Godot CLI 位于 `E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe`；若安装在其他路径，可将 `godot` 加入 `PATH` 或在运行脚本时传入 `-GodotPath "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"`。

---

## 2. 干净检出后的首次无头导入（必需）

`.godot/` 缓存目录不在 Git 追踪范围内。首次干净检出或新增 `class_name` 脚本后，**必须**先执行一次无头导入以生成 `.godot/global_script_class_cache.cfg` 及资源索引：

```powershell
& "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --import
```

---

## 3. 隔离用户目录运行自动化测试

`tools/run_tests.ps1` 会为**每个并行测试子进程**分配独立的临时目录（重写 `APPDATA` / `LOCALAPPDATA` / `USERPROFILE` / `XDG_DATA_HOME` / `XDG_CONFIG_HOME` / `HOME`），并在测试结束后自动清理临时目录：

- 绝不会读写宿主机玩家真实存档目录（`%APPDATA%\Godot\app_userdata\The Empty Crown\`）。
- 并发执行的测试套之间不会争抢同一个 `user://` 存档文件。

### 3.1 快速验证套件（日常开发推荐）

```powershell
pwsh -File tools/run_tests.ps1
# 或显式指定路径：
pwsh -File tools/run_tests.ps1 -Mode fast -GodotPath "C:\Tools\Godot_v4.7.2-stable_win64_console.exe"
```

### 3.2 全量验证套件（含 5 档 AI 阶梯 + 3 种子随机战役不变量模糊测试）

```powershell
pwsh -File tools/run_tests.ps1 -Mode full
```

### 3.3 手动隔离运行单个测试脚本

如果需要单独调试某个测试脚本（例如 `tests/test_round1_regressions.gd`），请务必隔离 `APPDATA` 后再调用 Godot CLI，以免污染正式存档：

```powershell
$tmp = Join-Path $env:TEMP ("calardia_single_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
try {
    $env_backup = @{ APPDATA = $env:APPDATA; LOCALAPPDATA = $env:LOCALAPPDATA; USERPROFILE = $env:USERPROFILE }
    $env:APPDATA = $tmp; $env:LOCALAPPDATA = $tmp; $env:USERPROFILE = $tmp
    & "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -s res://tests/test_round1_regressions.gd
} finally {
    $env:APPDATA = $env_backup.APPDATA
    $env:LOCALAPPDATA = $env_backup.LOCALAPPDATA
    $env:USERPROFILE = $env_backup.USERPROFILE
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
```

---

## 4. Windows Desktop 导出流程

仓库根目录的 `export_presets.cfg` 与 `build/` 均被 `.gitignore` 忽略（避免携带本机绝对路径或临时构建产物）。从干净检出构建 Windows 发布版步骤如下：

### 4.1 安装对应版本的 Export Templates

1. 打开 Godot 4.7.2 编辑器 → **Editor → Manage Export Templates**，下载并安装 **4.7.2.stable** 官方模板；
2. 或将 `Godot_v4.7.2-stable_export_templates.tpz` 解压至 `%APPDATA%\Godot\export_templates\4.7.2.stable\`。

### 4.2 在项目根目录创建 `export_presets.cfg`

可在 Godot 编辑器 **Project → Export → Add → Windows Desktop** 中配置，或直接保存以下标准配置到 `export_presets.cfg`（注意 `include_filter` 必须保留 `*.json, *.ico`，`exclude_filter` 必须排除 `audit/*`、`.env`、`tests/*`、`art_raw/*` 等开发与审计文件）：

```ini
[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json, *.ico"
exclude_filter=".env, .env.*, art_raw/*, art_review/*, audit/*, tests/*, tools/*, docs/*, .agents/*, AGENTS.md, build/*"
export_path="build/TheEmptyCrown_v0.12.0.exe"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=0
binary_format/embed_pck=true
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
shader_baker/enabled=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=true
application/icon="res://assets/icon.ico"
application/file_version="0.12.0.0"
application/product_version="0.12.0.0"
application/company_name="The Empty Crown"
application/product_name="The Empty Crown"
application/file_description="The Empty Crown (空冕) - 2.5D Medieval Tactical & Sandbox Strategy"
```

### 4.3 执行命令行导出与冒烟校验

```powershell
New-Item -ItemType Directory -Force -Path build | Out-Null
& "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --export-release "Windows Desktop" "build/TheEmptyCrown_v0.12.0.exe"
```

导出完成后：
1. 确认 `build/TheEmptyCrown_v0.12.0.exe` 已生成且单文件包含内嵌 `.pck`（`binary_format/embed_pck=true`）；
2. 在独立目录或隔离 `APPDATA` 环境中双击启动，验证主菜单快速首帧、开新档/读档流程、以及进入大地图和 3D 战场均无报错。
