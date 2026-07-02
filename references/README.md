# SVG Flowchart Visio Rebuilder Notes

This skill rebuilds vector SVG diagrams into editable Microsoft Visio `.vsdx` files. It is intended for SVGs that contain real drawing primitives, not only a pasted bitmap.

## Requirements

- Windows with Microsoft Visio installed.
- PowerShell with COM access to `Visio.Application`.
- Source SVG encoded as UTF-8 when Chinese text is present.

## Typical Command

```powershell
powershell -ExecutionPolicy Bypass -File scripts\svg_flowchart_to_visio.ps1 `
  -SvgPath "C:\Users\you\Downloads\diagram.svg" `
  -VsdxPath "C:\Users\you\Desktop\diagram.vsdx" `
  -PreviewPath "C:\Users\you\Desktop\diagram_preview.png"
```

## Design Rules

- Final output must be native editable Visio, not one embedded SVG/image.
- Text defaults to plain, non-bold 12 pt.
- Chinese text should be read with `-Encoding UTF8`.
- Process boxes should expose connection points.
- Shape-to-shape routes should become glued Visio connectors when endpoints can be detected.
- Bent or decorative lines should not grow arrowheads on every segment.
- Decision diamonds should be one editable decision/diamond shape.

## Verification Snippets

Check for embedded media:

```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead("C:\path\diagram.vsdx")
($zip.Entries | Where-Object FullName -like "visio/media/*").Count
$zip.Dispose()
```

Check Visio shape and connector counts:

```powershell
$visio = New-Object -ComObject Visio.Application
$visio.Visible = $false
$doc = $visio.Documents.Open("C:\path\diagram.vsdx")
$page = $doc.Pages.Item(1)
$connectors = 0
$glued = 0
foreach ($s in $page.Shapes) {
  if ($s.OneD -ne 0) {
    $connectors++
    try { if ($s.CellsU("BeginX").GlueToCell -ne $null) { $glued++ } } catch {}
    try { if ($s.CellsU("EndX").GlueToCell -ne $null) { $glued++ } } catch {}
  }
}
"Shapes=$($page.Shapes.Count) Connectors=$connectors GluedEndpoints=$glued"
$doc.Close()
$visio.Quit()
```

## Known Limits

The bundled script is a first-pass converter. Dense bus diagrams, custom icons, transformed groups, curved Bezier routes, and unusual SVG inheritance may still need task-specific script customization. Do the customization in the workspace and keep the skill's output contract intact.
