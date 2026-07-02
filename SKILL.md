---
name: svg-flowchart-visio-rebuilder
description: Use when a user provides an SVG workflow, flowchart, interface diagram, architecture diagram, process chart, decision diagram, or vector drawing and asks for an editable Microsoft Visio .vsdx instead of an embedded image.
---

# SVG Flowchart Visio Rebuilder

## Overview

Rebuild SVG diagrams as native editable Visio files. Treat the SVG as structured source data or as a visual reference, then create Visio shapes, text, connection points, and dynamic connectors. The delivered `.vsdx` must not be a full-page SVG/PNG/JPG pasted into Visio.

This skill is optimized for technical diagrams made from `rect`, `text`, `line`, `path`, `ellipse`, `circle`, `polygon`, `polyline`, and `g` elements: workflow charts, subsystem interface diagrams, bus diagrams, two-column process charts, and black-and-white engineering flowcharts.

## Output Contract

The result is acceptable only when these are true:

| Area | Requirement |
| --- | --- |
| Native editability | Major nodes are Visio rectangles, rounded rectangles, ovals, circles, decision diamonds, or equivalent editable shapes. |
| Images | No full-page media remains in `visio/media`. A reference image may be used only as a temporary tracing layer and removed before delivery. |
| Text | Labels are editable Visio text. Default to plain, non-bold, 12 pt text unless the user asks otherwise. |
| Chinese text | Read SVG as UTF-8 first. Do not deliver mojibake caused by PowerShell ANSI decoding. |
| Node labels | Put a node's label on the owning shape when possible, not as a loose overlay text box. |
| Diamonds | Decision diamonds are one editable diamond/Decision shape, never four separate line segments. |
| Connectors | Shape-to-shape routes are Visio dynamic connectors glued to connection points when endpoints can be identified. |
| Lines | Use ordinary line segments only for borders, separators, bus trunks, decorative guides, or routes without shape endpoints. |

## Workflow

1. Inspect the SVG.
   - Record `width`, `height`, and `viewBox`.
   - Count `rect`, `text`, `line`, `path`, `ellipse`, `circle`, `polygon`, `polyline`, `image`, and `g`.
   - Check whether text is readable with UTF-8.
   - Check whether the SVG is vector-based or only wraps a bitmap `<image>`.

2. Choose a rebuild mode.
   - Structured SVG: start with `scripts/svg_flowchart_to_visio.ps1`, then customize if needed.
   - Bitmap-only SVG: manually inventory nodes, labels, connectors, arrows, and rebuild native shapes.
   - Mixed SVG: parse native elements and manually rebuild bitmap portions.

3. Rebuild native Visio.
   - Match page aspect ratio to the SVG canvas.
   - Convert top-left SVG coordinates to bottom-left Visio coordinates.
   - Create flow nodes as native shapes and add usable connection points.
   - Glue business connectors with `BeginX.GlueTo(...)` and `EndX.GlueTo(...)`.
   - Preserve arrowheads, dash patterns, route direction, and obvious bus/separator lines.
   - Keep text plain 12 pt, normally `Microsoft YaHei` or `SimHei` for Chinese diagrams.

4. Verify before delivery.
   - Export a PNG preview from Visio.
   - Inspect the `.vsdx` ZIP package and confirm `visio/media` has no full-page source image.
   - Confirm representative labels are editable text.
   - Confirm connector shapes exist and, for flow routes, have glued endpoints.
   - Confirm generated text size is 12 pt unless intentionally overridden.

## Script Usage

For a structured SVG:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\svg_flowchart_to_visio.ps1 `
  -SvgPath "C:\path\diagram.svg" `
  -VsdxPath "C:\path\diagram.vsdx" `
  -PreviewPath "C:\path\diagram_preview.png"
```

The script is a first-pass converter, not a substitute for judgment. If a diagram has unusual routing, compound icons, swimlanes, or dense interface buses, copy the script into the workspace and adapt the geometry. Keep the output contract above intact.

## Implementation Notes

- Force UTF-8 reads: `Get-Content -Raw -Encoding UTF8`.
- SVG `rect` maps to `DrawRectangle`; apply `Rounding` for rounded corners.
- SVG `ellipse` and `circle` map to `DrawOval`.
- Four-point diamond polygons should use Visio's Basic Flowchart `Decision` master when available; otherwise use one closed polygon/freeform.
- Grouped shape plus text should become one Visio shape with shape text.
- `marker-end` maps to an end arrow. For multi-segment decorative lines, put the arrow only on the final segment.
- `stroke-dasharray` maps to a dashed line pattern.
- For connector endpoint matching, ignore large background containers unless the connector clearly targets them.
- For dynamic connectors, prefer top, bottom, left, right, and center connection points. Add extra side points for dense diagrams when routes need them.

## Common Mistakes

| Mistake | Fix |
| --- | --- |
| Pasting the SVG as one image | Rebuild with native Visio shapes; verify no full-page media. |
| Reading Chinese SVG with ANSI | Read as UTF-8 and check labels before generating. |
| Turning one bent arrow into many arrows | Use one glued dynamic connector for node-to-node routes; if split as decorative segments, arrow only on the last segment. |
| Drawing diamonds from four lines | Use one Decision/diamond shape. |
| Leaving node labels as loose text | Put labels on the shape when the SVG grouping or bounds make ownership clear. |
| Using 9 pt because SVG said 12 px | Use Visio 12 pt unless the user explicitly requests pixel-equivalent sizing. |
| Creating boxes with no glue targets | Add connection points to every editable flow node. |

## Delivery Note

Tell the user the `.vsdx` path, preview path, whether an existing file was backed up, and any caveats such as corrupted source text or routes that needed manual interpretation.
