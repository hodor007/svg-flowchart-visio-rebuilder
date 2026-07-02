# svg-flowchart-visio-rebuilder

English | [中文](#中文说明)

Codex skill for rebuilding vector SVG flowcharts and technical diagrams as editable Microsoft Visio `.vsdx` files.

The goal is not to paste an SVG or screenshot into Visio. The goal is to recreate the diagram with native Visio shapes, editable text, glue points, and connectors.

## Best For

- SVG workflow diagrams
- Process charts
- Subsystem interface diagrams
- Black-and-white engineering flowcharts
- Diagrams made from `rect`, `text`, `line`, `path`, `ellipse`, `circle`, `polygon`, `polyline`, and `g`

## Important Rules

- No full-page embedded image in the final `.vsdx`.
- Chinese SVG text must be read as UTF-8.
- Default text style is plain, non-bold, 12 pt.
- Decision diamonds should be a single editable shape.
- Shape-to-shape routes should become glued Visio connectors when endpoints are detectable.
- Node labels should live on the owning shape when practical.

## Install

Copy this folder into a Codex/agent skills directory, for example:

```powershell
Copy-Item -Recurse .\svg-flowchart-visio-rebuilder C:\Users\<you>\.agents\skills\
```

Restart or refresh the agent session so the skill list is reloaded.

## Script

The bundled PowerShell script is a first-pass converter for structured SVGs:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\svg_flowchart_to_visio.ps1 `
  -SvgPath "C:\path\diagram.svg" `
  -VsdxPath "C:\path\diagram.vsdx" `
  -PreviewPath "C:\path\diagram_preview.png"
```

For dense diagrams, custom icons, complex buses, or unusual routing, use the script as a starting point and customize the Visio-building logic for the specific diagram.

## Requirements

- Windows
- Microsoft Visio with COM automation available
- PowerShell

## Verification

After generation, inspect the `.vsdx` package and preview:

- `visio/media` should not contain the original full-page SVG/PNG/JPG.
- Labels should be editable text.
- Flow boxes should have connection points.
- Connectors should be editable, with glued endpoints where possible.

See `references/README.md` for verification snippets.

## Publish To GitHub

Option A: create an empty GitHub repository first, then push this folder:

```powershell
git init
git add .
git commit -m "Initial svg flowchart Visio rebuilder skill"
git branch -M main
git remote add origin https://github.com/<your-name>/svg-flowchart-visio-rebuilder.git
git push -u origin main
```

Option B: if GitHub CLI is installed and authenticated:

```powershell
gh repo create svg-flowchart-visio-rebuilder --public --source . --remote origin --push
```

## 中文说明

用于 Codex 的 skill：把矢量 SVG 流程图、接口图、技术架构图重建为可编辑的 Microsoft Visio `.vsdx` 文件。

这个 skill 的目标不是把 SVG 或截图整张贴进 Visio，而是用 Visio 原生形状、可编辑文字、连接点和连接线重新绘制图。

## 适用场景

- SVG 工作流程图
- 过程图
- 分系统接口图
- 黑白工程流程图
- 由 `rect`、`text`、`line`、`path`、`ellipse`、`circle`、`polygon`、`polyline`、`g` 等元素组成的图

## 关键规则

- 最终 `.vsdx` 不能包含整页嵌入图片。
- 中文 SVG 必须按 UTF-8 读取，避免乱码。
- 默认文字样式为 12pt、不加粗。
- 判断菱形应是一个可编辑形状，不能由四条线拼成。
- 能识别端点的形状到形状路线，应尽量生成胶合到连接点的 Visio 连接线。
- 节点文字应尽量归属于对应形状，而不是漂浮的独立文本框。

## 安装

把这个目录复制到 Codex/agent 的 skills 目录，例如：

```powershell
Copy-Item -Recurse .\svg-flowchart-visio-rebuilder C:\Users\<you>\.agents\skills\
```

然后重启或刷新 agent 会话，让 skill 列表重新加载。

## 脚本

内置 PowerShell 脚本可作为结构化 SVG 的第一轮转换工具：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\svg_flowchart_to_visio.ps1 `
  -SvgPath "C:\path\diagram.svg" `
  -VsdxPath "C:\path\diagram.vsdx" `
  -PreviewPath "C:\path\diagram_preview.png"
```

如果图很密、包含自定义图标、复杂总线或特殊路线，请把脚本当作起点，再针对具体图定制 Visio 绘制逻辑。

## 环境要求

- Windows
- 已安装 Microsoft Visio，且可使用 COM 自动化
- PowerShell

## 验证

生成后应检查 `.vsdx` 包体和预览图：

- `visio/media` 不应包含原始整页 SVG/PNG/JPG。
- 标签应是可编辑文字。
- 流程框应有连接点。
- 连接线应可编辑，能识别端点的路线应胶合到形状。

验证命令示例见 `references/README.md`。

## 发布到 GitHub

方式 A：你先在 GitHub 创建一个空仓库，然后在当前目录执行：

```powershell
git init
git add .
git commit -m "Initial svg flowchart Visio rebuilder skill"
git branch -M main
git remote add origin https://github.com/<your-name>/svg-flowchart-visio-rebuilder.git
git push -u origin main
```

方式 B：如果本机已经安装并登录 GitHub CLI：

```powershell
gh repo create svg-flowchart-visio-rebuilder --public --source . --remote origin --push
```
