param(
    [Parameter(Mandatory=$true)]
    [string]$SvgPath,

    [Parameter(Mandatory=$true)]
    [string]$VsdxPath,

    [string]$PreviewPath
)

$ErrorActionPreference = 'Stop'

function Get-Attr($node, [string]$name, $default = $null) {
    if ($node.Attributes -and $node.Attributes[$name]) { return $node.Attributes[$name].Value }
    return $default
}

function In-Defs($node) {
    $p = $node.ParentNode
    while ($p -ne $null) {
        if ($p.LocalName -eq 'defs' -or $p.LocalName -eq 'marker') { return $true }
        $p = $p.ParentNode
    }
    return $false
}

function Is-GroupedFlowNode($node) {
    $parent = $node.ParentNode
    if ($null -eq $parent -or $parent.LocalName -ne 'g') { return $false }
    $hasText = ($parent.SelectNodes('./*[local-name()="text"]').Count -gt 0)
    $hasShape = ($parent.SelectNodes('./*[local-name()="rect" or local-name()="ellipse" or local-name()="circle" or local-name()="polygon"]').Count -gt 0)
    return ($hasText -and $hasShape)
}

$script:ConsumedTextNodes = @{}
$script:ConnectorSegments = @()
$script:FlowShapes = @()

function Get-NodeKey($node) {
    return [string]$node.GetHashCode()
}

function Mark-TextConsumed($node) {
    $script:ConsumedTextNodes[(Get-NodeKey $node)] = $true
}

function Is-TextConsumed($node) {
    return $script:ConsumedTextNodes.ContainsKey((Get-NodeKey $node))
}

function Add-ConnectorSegment([double]$x1, [double]$y1, [double]$x2, [double]$y2) {
    $script:ConnectorSegments += ,@($x1, $y1, $x2, $y2)
}

function Distance-ToSegment([double]$px, [double]$py, [double]$x1, [double]$y1, [double]$x2, [double]$y2) {
    $dx = $x2 - $x1
    $dy = $y2 - $y1
    if ([Math]::Abs($dx) -lt 0.0001 -and [Math]::Abs($dy) -lt 0.0001) {
        return [Math]::Sqrt([Math]::Pow($px - $x1, 2) + [Math]::Pow($py - $y1, 2))
    }
    $t = (($px - $x1) * $dx + ($py - $y1) * $dy) / ($dx * $dx + $dy * $dy)
    $t = [Math]::Max(0, [Math]::Min(1, $t))
    $cx = $x1 + $t * $dx
    $cy = $y1 + $t * $dy
    return [Math]::Sqrt([Math]::Pow($px - $cx, 2) + [Math]::Pow($py - $cy, 2))
}

function Is-NearConnector([double]$x, [double]$y, [double]$threshold = 18) {
    foreach ($seg in $script:ConnectorSegments) {
        if ((Distance-ToSegment $x $y $seg[0] $seg[1] $seg[2] $seg[3]) -le $threshold) { return $true }
    }
    return $false
}

function Collect-ConnectorSegments($root) {
    $script:ConnectorSegments = @()
    foreach ($node in $root.SelectNodes('//*[local-name()="line"]')) {
        if (In-Defs $node) { continue }
        Add-ConnectorSegment (To-Double (Get-Attr $node 'x1' 0)) (To-Double (Get-Attr $node 'y1' 0)) (To-Double (Get-Attr $node 'x2' 0)) (To-Double (Get-Attr $node 'y2' 0))
    }
    foreach ($node in $root.SelectNodes('//*[local-name()="path"]')) {
        if (In-Defs $node) { continue }
        $d = Get-Attr $node 'd' ''
        $nums = [regex]::Matches($d, '-?\d+(?:\.\d+)?') | ForEach-Object { To-Double $_.Value }
        if ($nums.Count -ge 4 -and $d -match 'M' -and $d -match 'L') {
            for ($i = 0; $i -le $nums.Count - 4; $i += 2) {
                Add-ConnectorSegment $nums[$i] $nums[$i+1] $nums[$i+2] $nums[$i+3]
            }
        }
    }
}

function To-Double($value, [double]$default = 0) {
    if ($null -eq $value -or $value -eq '') { return $default }
    return [double]::Parse(($value -replace 'px$',''), [Globalization.CultureInfo]::InvariantCulture)
}

function RGBFormula([string]$color, [string]$fallback) {
    if ($null -eq $color -or $color -eq '' -or $color -eq 'none') { return $fallback }
    if ($color -match '^#([0-9a-fA-F]{6})$') {
        $hex = $matches[1]
        $r = [Convert]::ToInt32($hex.Substring(0,2),16)
        $g = [Convert]::ToInt32($hex.Substring(2,2),16)
        $b = [Convert]::ToInt32($hex.Substring(4,2),16)
        return "RGB($r,$g,$b)"
    }
    return $fallback
}

# Windows PowerShell 5 defaults to the system ANSI code page for files without
# a BOM. Most browser/Inkscape SVGs are UTF-8, so force UTF-8 to preserve
# Chinese labels instead of producing mojibake.
$rawSvg = Get-Content -Raw -Encoding UTF8 -LiteralPath $SvgPath
# If a previously corrupted SVG is supplied, repair only this narrow malformed
# text ending before XML parsing so geometry can still be recovered.
$rawSvg = $rawSvg -replace '(?<!<)/text>', '</text>'
[xml]$svg = $rawSvg
$root = $svg.DocumentElement
$script:RootNode = $root

$viewBox = Get-Attr $root 'viewBox'
if ($viewBox) {
    $parts = $viewBox -split '[,\s]+' | Where-Object { $_ -ne '' }
    $RefW = To-Double $parts[2] 1200
    $RefH = To-Double $parts[3] 800
} else {
    $RefW = To-Double (Get-Attr $root 'width' 1200) 1200
    $RefH = To-Double (Get-Attr $root 'height' 800) 800
}

$PageW = 10.0
$PageH = $PageW * $RefH / $RefW

function VX([double]$x) { $script:PageW * $x / $script:RefW }
function VY([double]$y) { $script:PageH - ($script:PageH * $y / $script:RefH) }

function Set-Cell($shape, [string]$cell, [string]$formula) {
    try { $shape.CellsU($cell).FormulaU = $formula } catch {}
}

function Add-ConnectionPoints($shape) {
    $points = @(
        @{X='Width*0.5'; Y='Height'},
        @{X='Width*0.5'; Y='0'},
        @{X='0'; Y='Height*0.5'},
        @{X='Width'; Y='Height*0.5'},
        @{X='Width*0.5'; Y='Height*0.5'}
    )
    foreach ($pt in $points) {
        try {
            try { $shape.AddSection(7) | Out-Null } catch {}
            $row = $shape.AddRow(7, -2, 153)
            $shape.CellsSRC(7, $row, 0).FormulaU = $pt.X
            $shape.CellsSRC(7, $row, 1).FormulaU = $pt.Y
        } catch {}
    }
}

function Register-FlowShape($shape, [double]$x, [double]$y, [double]$w, [double]$h, [bool]$ConnectorTarget = $true) {
    if (-not $ConnectorTarget -or $w -le 0 -or $h -le 0) { return }
    $script:FlowShapes += ,[pscustomobject]@{
        Shape = $shape
        X = $x
        Y = $y
        W = $w
        H = $h
    }
}

function Find-ConnectorTarget([double]$x, [double]$y, [double]$maxDistance = 28) {
    $best = $null
    $bestDistance = [double]::PositiveInfinity
    foreach ($entry in $script:FlowShapes) {
        $left = $entry.X
        $right = $entry.X + $entry.W
        $top = $entry.Y
        $bottom = $entry.Y + $entry.H
        $dx = [Math]::Max([Math]::Max($left - $x, 0), $x - $right)
        $dy = [Math]::Max([Math]::Max($top - $y, 0), $y - $bottom)
        $distance = [Math]::Sqrt(($dx * $dx) + ($dy * $dy))
        if ($distance -lt $bestDistance) {
            $bestDistance = $distance
            $best = $entry
        }
    }
    if ($best -ne $null -and $bestDistance -le $maxDistance) { return $best }
    return $null
}

function Style-Shape($shape, $node) {
    $fill = Get-Attr $node 'fill' '#ffffff'
    $stroke = Get-Attr $node 'stroke' 'none'
    $sw = To-Double (Get-Attr $node 'stroke-width' 1) 1

    if ($fill -eq 'none') {
        Set-Cell $shape 'FillPattern' '0'
    } else {
        Set-Cell $shape 'FillPattern' '1'
        Set-Cell $shape 'FillForegnd' (RGBFormula $fill 'RGB(255,255,255)')
    }

    if ($stroke -eq 'none') {
        Set-Cell $shape 'LinePattern' '0'
    } else {
        Set-Cell $shape 'LinePattern' '1'
        Set-Cell $shape 'LineColor' (RGBFormula $stroke 'RGB(0,0,0)')
        Set-Cell $shape 'LineWeight' "$sw pt"
    }

    if ((Get-Attr $node 'stroke-dasharray')) {
        Set-Cell $shape 'LinePattern' '2'
    }
}

function Set-TextStyle($shape, $node) {
    $fill = Get-Attr $node 'fill' '#000000'
    $shape.Text = [System.Net.WebUtility]::HtmlDecode($node.InnerText)
    Set-Cell $shape 'Char.Size' "12 pt"
    Set-Cell $shape 'Char.Font' 'Microsoft YaHei'
    Set-Cell $shape 'Char.Color' (RGBFormula $fill 'RGB(0,0,0)')
    Set-Cell $shape 'Char.Style' '0'
    Set-Cell $shape 'Para.HorzAlign' '1'
    Set-Cell $shape 'VerticalAlign' '1'
    foreach ($m in 'TxtMarginLeft','TxtMarginRight','TxtMarginTop','TxtMarginBottom') {
        Set-Cell $shape $m '1 pt'
    }
}

function Set-PlainShapeText($shape, [string]$text, [int]$align = 1) {
    $shape.Text = [System.Net.WebUtility]::HtmlDecode($text)
    Set-Cell $shape 'Char.Size' "12 pt"
    Set-Cell $shape 'Char.Font' 'Microsoft YaHei'
    Set-Cell $shape 'Char.Style' '0'
    Set-Cell $shape 'Char.Color' 'RGB(0,0,0)'
    Set-Cell $shape 'Para.HorzAlign' ([string]$align)
    Set-Cell $shape 'VerticalAlign' '1'
    foreach ($m in 'TxtMarginLeft','TxtMarginRight','TxtMarginTop','TxtMarginBottom') {
        Set-Cell $shape $m '2 pt'
    }
}

function Get-GroupText($g) {
    $texts = @()
    foreach ($t in $g.SelectNodes('./*[local-name()="text"]')) {
        $value = [string]$t.InnerText
        if (-not [string]::IsNullOrWhiteSpace($value)) { $texts += $value.Trim() }
    }
    return ($texts -join "`n")
}

function Get-TextInsideBounds([double]$x, [double]$y, [double]$w, [double]$h) {
    $texts = @()
    $margin = 12
    foreach ($t in $script:RootNode.SelectNodes('//*[local-name()="text"]')) {
        if (In-Defs $t) { continue }
        if (Is-GroupedFlowNode $t) { continue }
        if (Is-TextConsumed $t) { continue }
        $tx = To-Double (Get-Attr $t 'x' -999999)
        $ty = To-Double (Get-Attr $t 'y' -999999)
        if ($tx -ge ($x + $margin) -and $tx -le ($x + $w - $margin) -and $ty -ge ($y + $margin) -and $ty -le ($y + $h - $margin) -and -not (Is-NearConnector $tx $ty)) {
            $value = [string]$t.InnerText
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                $texts += [pscustomobject]@{ Y=$ty; Text=$value.Trim(); Node=$t }
            }
        }
    }
    $ordered = @($texts | Sort-Object Y)
    foreach ($item in $ordered) { Mark-TextConsumed $item.Node }
    return (($ordered | ForEach-Object { $_.Text }) -join "`n")
}

function Draw-TextNode($node) {
    $x = To-Double (Get-Attr $node 'x' 0)
    $y = To-Double (Get-Attr $node 'y' 0)
    $w = if ([Math]::Abs($x - ($script:RefW / 2)) -lt 20 -and $y -lt 60) { $script:RefW * 0.9 } else { 420 }
    $h = 24
    $s = $script:Page.DrawRectangle((VX ($x - $w/2)), (VY ($y + $h/2)), (VX ($x + $w/2)), (VY ($y - $h/2)))
    Set-Cell $s 'FillPattern' '0'
    Set-Cell $s 'LinePattern' '0'
    Set-TextStyle $s $node
}

function Draw-LineSegment([double]$x1, [double]$y1, [double]$x2, [double]$y2, $node, [bool]$ArrowEnd = $false, [bool]$UseNodeMarker = $true) {
    $s = $script:Page.DrawLine((VX $x1), (VY $y1), (VX $x2), (VY $y2))
    Style-Shape $s $node
    if ($ArrowEnd -or ($UseNodeMarker -and (Get-Attr $node 'marker-end'))) { Set-Cell $s 'EndArrow' '4' }
    return $s
}

function Draw-ConnectorOrLine([double]$x1, [double]$y1, [double]$x2, [double]$y2, $node, [bool]$ArrowEnd = $false, [bool]$UseNodeMarker = $true) {
    $begin = Find-ConnectorTarget $x1 $y1
    $end = Find-ConnectorTarget $x2 $y2
    if ($begin -ne $null -and $end -ne $null -and $begin.Shape.ID -ne $end.Shape.ID) {
        $s = $script:Page.DrawLine((VX $x1), (VY $y1), (VX $x2), (VY $y2))
        Style-Shape $s $node
        if ($ArrowEnd -or ($UseNodeMarker -and (Get-Attr $node 'marker-end'))) { Set-Cell $s 'EndArrow' '4' }
        Set-Cell $s 'ObjType' '2'
        try { $s.CellsU('BeginX').GlueTo($begin.Shape.CellsU('PinX')) } catch {}
        try { $s.CellsU('EndX').GlueTo($end.Shape.CellsU('PinX')) } catch {}
        return $s
    }
    return Draw-LineSegment $x1 $y1 $x2 $y2 $node -ArrowEnd:$ArrowEnd -UseNodeMarker:$UseNodeMarker
}

function Is-DiamondPoints($parsed) {
    if ($parsed.Count -ne 4) { return $false }
    $xs = @($parsed | ForEach-Object { $_[0] })
    $ys = @($parsed | ForEach-Object { $_[1] })
    $minX = ($xs | Measure-Object -Minimum).Minimum
    $maxX = ($xs | Measure-Object -Maximum).Maximum
    $minY = ($ys | Measure-Object -Minimum).Minimum
    $maxY = ($ys | Measure-Object -Maximum).Maximum
    $cx = ($minX + $maxX) / 2
    $cy = ($minY + $maxY) / 2
    $tol = [Math]::Max(($maxX - $minX), ($maxY - $minY)) * 0.03
    $hasTop = $false; $hasRight = $false; $hasBottom = $false; $hasLeft = $false
    foreach ($p in $parsed) {
        if ([Math]::Abs($p[0] - $cx) -le $tol -and [Math]::Abs($p[1] - $minY) -le $tol) { $hasTop = $true }
        if ([Math]::Abs($p[0] - $maxX) -le $tol -and [Math]::Abs($p[1] - $cy) -le $tol) { $hasRight = $true }
        if ([Math]::Abs($p[0] - $cx) -le $tol -and [Math]::Abs($p[1] - $maxY) -le $tol) { $hasBottom = $true }
        if ([Math]::Abs($p[0] - $minX) -le $tol -and [Math]::Abs($p[1] - $cy) -le $tol) { $hasLeft = $true }
    }
    return ($hasTop -and $hasRight -and $hasBottom -and $hasLeft)
}

function Draw-DiamondShape($parsed, $node) {
    $xs = @($parsed | ForEach-Object { $_[0] })
    $ys = @($parsed | ForEach-Object { $_[1] })
    $minX = ($xs | Measure-Object -Minimum).Minimum
    $maxX = ($xs | Measure-Object -Maximum).Maximum
    $minY = ($ys | Measure-Object -Minimum).Minimum
    $maxY = ($ys | Measure-Object -Maximum).Maximum
    # Use one closed Visio shape for diamonds instead of depending on a
    # locale-specific Basic Flowchart stencil that may block in hidden COM mode.
    $coords = New-Object 'System.Double[]' ($parsed.Count * 2)
    for ($i = 0; $i -lt $parsed.Count; $i++) {
        $coords[$i * 2] = VX $parsed[$i][0]
        $coords[$i * 2 + 1] = VY $parsed[$i][1]
    }
    $s = $script:Page.DrawPolyline($coords, 1)
    Style-Shape $s $node
    Add-ConnectionPoints $s
    Register-FlowShape $s $minX $minY ($maxX - $minX) ($maxY - $minY)
    return $s
}

$targetDir = Split-Path -Parent $VsdxPath
if ($targetDir) { New-Item -ItemType Directory -Force -Path $targetDir | Out-Null }
if ($PreviewPath) { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $PreviewPath) | Out-Null }

$backup = $null
if (Test-Path -LiteralPath $VsdxPath) {
    $backup = Join-Path $targetDir (([IO.Path]::GetFileNameWithoutExtension($VsdxPath)) + ".backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".vsdx")
    Copy-Item -LiteralPath $VsdxPath -Destination $backup
}

$visio = $null
$doc = $null
try {
    $visio = New-Object -ComObject Visio.Application
    $script:Visio = $visio
    $visio.Visible = $false
    $doc = $visio.Documents.Add('')
    $script:Page = $doc.Pages.Item(1)
    $script:PageW = $PageW
    $script:PageH = $PageH
    $script:RefW = $RefW
    $script:RefH = $RefH
    $script:Page.PageSheet.CellsU('PageWidth').FormulaU = "$PageW in"
    $script:Page.PageSheet.CellsU('PageHeight').FormulaU = "$PageH in"

    $ns = New-Object Xml.XmlNamespaceManager($svg.NameTable)
    $ns.AddNamespace('svg', 'http://www.w3.org/2000/svg')
    Collect-ConnectorSegments $root

    foreach ($g in $root.SelectNodes('//*[local-name()="g"]')) {
        if (In-Defs $g) { continue }
        $text = Get-GroupText $g
        if ([string]::IsNullOrWhiteSpace($text)) { continue }

        $shapeNode = $g.SelectSingleNode('./*[local-name()="rect" or local-name()="ellipse" or local-name()="circle" or local-name()="polygon"]')
        if ($null -eq $shapeNode) { continue }

        if ($shapeNode.LocalName -eq 'rect') {
            $x = To-Double (Get-Attr $shapeNode 'x' 0)
            $y = To-Double (Get-Attr $shapeNode 'y' 0)
            $w = To-Double (Get-Attr $shapeNode 'width' 0)
            $h = To-Double (Get-Attr $shapeNode 'height' 0)
            if ($w -le 0 -or $h -le 0) { continue }
            $s = $script:Page.DrawRectangle((VX $x), (VY ($y+$h)), (VX ($x+$w)), (VY $y))
            Style-Shape $s $shapeNode
            $rx = To-Double (Get-Attr $shapeNode 'rx' 0)
            if ($rx -gt 0) { Set-Cell $s 'Rounding' ((VX $rx).ToString([Globalization.CultureInfo]::InvariantCulture) + ' in') }
            Add-ConnectionPoints $s
            Register-FlowShape $s $x $y $w $h
            Set-PlainShapeText $s $text
        } elseif ($shapeNode.LocalName -eq 'ellipse' -or $shapeNode.LocalName -eq 'circle') {
            $cx = To-Double (Get-Attr $shapeNode 'cx' 0)
            $cy = To-Double (Get-Attr $shapeNode 'cy' 0)
            if ($shapeNode.LocalName -eq 'circle') {
                $rx = To-Double (Get-Attr $shapeNode 'r' 0)
                $ry = $rx
            } else {
                $rx = To-Double (Get-Attr $shapeNode 'rx' 0)
                $ry = To-Double (Get-Attr $shapeNode 'ry' 0)
            }
            $s = $script:Page.DrawOval((VX ($cx-$rx)), (VY ($cy+$ry)), (VX ($cx+$rx)), (VY ($cy-$ry)))
            Style-Shape $s $shapeNode
            Add-ConnectionPoints $s
            Register-FlowShape $s ($cx - $rx) ($cy - $ry) ($rx * 2) ($ry * 2)
            Set-PlainShapeText $s $text
        } elseif ($shapeNode.LocalName -eq 'polygon') {
            $points = (Get-Attr $shapeNode 'points' '') -split '\s+' | Where-Object { $_ -match ',' }
            $parsed = @()
            foreach ($p in $points) {
                $xy = $p -split ','
                $parsed += ,@((To-Double $xy[0]), (To-Double $xy[1]))
            }
            if (Is-DiamondPoints $parsed) {
                $s = Draw-DiamondShape $parsed $shapeNode
                Set-PlainShapeText $s $text
                continue
            }
            for ($i = 0; $i -lt $parsed.Count - 1; $i++) {
                Draw-LineSegment $parsed[$i][0] $parsed[$i][1] $parsed[$i+1][0] $parsed[$i+1][1] $shapeNode | Out-Null
            }
            if ($parsed.Count -gt 2) {
                Draw-LineSegment $parsed[-1][0] $parsed[-1][1] $parsed[0][0] $parsed[0][1] $shapeNode | Out-Null
                $xs = @($parsed | ForEach-Object { $_[0] })
                $ys = @($parsed | ForEach-Object { $_[1] })
                $minX = ($xs | Measure-Object -Minimum).Minimum
                $maxX = ($xs | Measure-Object -Maximum).Maximum
                $minY = ($ys | Measure-Object -Minimum).Minimum
                $maxY = ($ys | Measure-Object -Maximum).Maximum
                $hotspot = $script:Page.DrawRectangle((VX $minX), (VY $maxY), (VX $maxX), (VY $minY))
                Set-Cell $hotspot 'FillPattern' '0'
                Set-Cell $hotspot 'LinePattern' '0'
                Add-ConnectionPoints $hotspot
                Register-FlowShape $hotspot $minX $minY ($maxX - $minX) ($maxY - $minY)
                Set-PlainShapeText $hotspot $text
            }
        }
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="rect"]')) {
        if (In-Defs $node) { continue }
        if (Is-GroupedFlowNode $node) { continue }
        $x = To-Double (Get-Attr $node 'x' 0)
        $y = To-Double (Get-Attr $node 'y' 0)
        $w = To-Double (Get-Attr $node 'width' 0)
        $h = To-Double (Get-Attr $node 'height' 0)
        if ($w -le 0 -or $h -le 0) { continue }
        $isBackground = ($x -eq 0 -and $y -eq 0 -and [Math]::Abs($w - $RefW) -lt 0.01 -and [Math]::Abs($h - $RefH) -lt 0.01 -and -not (Get-Attr $node 'stroke'))
        if ($isBackground) { continue }
        $s = $script:Page.DrawRectangle((VX $x), (VY ($y+$h)), (VX ($x+$w)), (VY $y))
        Style-Shape $s $node
        Add-ConnectionPoints $s
        $isContainer = ($w -gt ($RefW * 0.35) -or $h -gt ($RefH * 0.25))
        Register-FlowShape $s $x $y $w $h (-not $isContainer)
        $insideText = if ($isContainer) { '' } else { Get-TextInsideBounds $x $y $w $h }
        if (-not [string]::IsNullOrWhiteSpace($insideText)) {
            $align = if ($w -gt ($RefW * 0.6)) { 0 } else { 1 }
            Set-PlainShapeText $s $insideText $align
        }
        $rx = To-Double (Get-Attr $node 'rx' 0)
        if ($rx -gt 0) { Set-Cell $s 'Rounding' ((VX $rx).ToString([Globalization.CultureInfo]::InvariantCulture) + ' in') }
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="ellipse"]')) {
        if (In-Defs $node) { continue }
        if (Is-GroupedFlowNode $node) { continue }
        $cx = To-Double (Get-Attr $node 'cx' 0)
        $cy = To-Double (Get-Attr $node 'cy' 0)
        $rx = To-Double (Get-Attr $node 'rx' 0)
        $ry = To-Double (Get-Attr $node 'ry' 0)
        $s = $script:Page.DrawOval((VX ($cx-$rx)), (VY ($cy+$ry)), (VX ($cx+$rx)), (VY ($cy-$ry)))
        Style-Shape $s $node
        Add-ConnectionPoints $s
        Register-FlowShape $s ($cx - $rx) ($cy - $ry) ($rx * 2) ($ry * 2)
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="circle"]')) {
        if (In-Defs $node) { continue }
        if (Is-GroupedFlowNode $node) { continue }
        $cx = To-Double (Get-Attr $node 'cx' 0)
        $cy = To-Double (Get-Attr $node 'cy' 0)
        $r = To-Double (Get-Attr $node 'r' 0)
        $s = $script:Page.DrawOval((VX ($cx-$r)), (VY ($cy+$r)), (VX ($cx+$r)), (VY ($cy-$r)))
        Style-Shape $s $node
        Add-ConnectionPoints $s
        Register-FlowShape $s ($cx - $r) ($cy - $r) ($r * 2) ($r * 2)
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="line"]')) {
        if (In-Defs $node) { continue }
        Draw-ConnectorOrLine (To-Double (Get-Attr $node 'x1' 0)) (To-Double (Get-Attr $node 'y1' 0)) (To-Double (Get-Attr $node 'x2' 0)) (To-Double (Get-Attr $node 'y2' 0)) $node | Out-Null
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="polygon" or local-name()="polyline"]')) {
        if (In-Defs $node) { continue }
        if (Is-GroupedFlowNode $node) { continue }
        $points = (Get-Attr $node 'points' '') -split '\s+' | Where-Object { $_ -match ',' }
        $parsed = @()
        foreach ($p in $points) {
            $xy = $p -split ','
            $parsed += ,@((To-Double $xy[0]), (To-Double $xy[1]))
        }
        if ($node.LocalName -eq 'polygon' -and (Is-DiamondPoints $parsed)) {
            Draw-DiamondShape $parsed $node | Out-Null
            continue
        }
        for ($i = 0; $i -lt $parsed.Count - 1; $i++) {
            Draw-LineSegment $parsed[$i][0] $parsed[$i][1] $parsed[$i+1][0] $parsed[$i+1][1] $node | Out-Null
        }
        if ($node.LocalName -eq 'polygon' -and $parsed.Count -gt 2) {
            Draw-LineSegment $parsed[-1][0] $parsed[-1][1] $parsed[0][0] $parsed[0][1] $node | Out-Null
        }
        if ($parsed.Count -gt 2) {
            $xs = @($parsed | ForEach-Object { $_[0] })
            $ys = @($parsed | ForEach-Object { $_[1] })
            $minX = ($xs | Measure-Object -Minimum).Minimum
            $maxX = ($xs | Measure-Object -Maximum).Maximum
            $minY = ($ys | Measure-Object -Minimum).Minimum
            $maxY = ($ys | Measure-Object -Maximum).Maximum
            $hotspot = $script:Page.DrawRectangle((VX $minX), (VY $maxY), (VX $maxX), (VY $minY))
            Set-Cell $hotspot 'FillPattern' '0'
            Set-Cell $hotspot 'LinePattern' '0'
            Add-ConnectionPoints $hotspot
            Register-FlowShape $hotspot $minX $minY ($maxX - $minX) ($maxY - $minY)
        }
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="path"]')) {
        if (In-Defs $node) { continue }
        $d = Get-Attr $node 'd' ''
        $nums = [regex]::Matches($d, '-?\d+(?:\.\d+)?') | ForEach-Object { To-Double $_.Value }
        if ($nums.Count -ge 4 -and $d -match 'M' -and $d -match 'L') {
            $hasArrow = [bool](Get-Attr $node 'marker-end')
            $begin = Find-ConnectorTarget $nums[0] $nums[1]
            $end = Find-ConnectorTarget $nums[$nums.Count - 2] $nums[$nums.Count - 1]
            if ($begin -ne $null -and $end -ne $null -and $begin.Shape.ID -ne $end.Shape.ID) {
                Draw-ConnectorOrLine $nums[0] $nums[1] $nums[$nums.Count - 2] $nums[$nums.Count - 1] $node -ArrowEnd:$hasArrow -UseNodeMarker:$false | Out-Null
            } else {
                for ($i = 0; $i -le $nums.Count - 4; $i += 2) {
                    $isLast = ($i -eq ($nums.Count - 4))
                    Draw-LineSegment $nums[$i] $nums[$i+1] $nums[$i+2] $nums[$i+3] $node -ArrowEnd:($hasArrow -and $isLast) -UseNodeMarker:$false | Out-Null
                }
            }
        }
    }

    foreach ($node in $root.SelectNodes('//*[local-name()="text"]')) {
        if (In-Defs $node) { continue }
        if (Is-GroupedFlowNode $node) { continue }
        if (Is-TextConsumed $node) { continue }
        Draw-TextNode $node
    }

    $doc.SaveAs($VsdxPath) | Out-Null
    if ($PreviewPath) { $script:Page.Export($PreviewPath) | Out-Null }

    Write-Output "Saved=$VsdxPath"
    if ($backup) { Write-Output "Backup=$backup" } else { Write-Output "Backup=<new file>" }
    if ($PreviewPath) { Write-Output "Preview=$PreviewPath" }
    Write-Output "ShapeCount=$($script:Page.Shapes.Count)"
} finally {
    if ($doc -ne $null) { try { $doc.Close() } catch {} }
    if ($visio -ne $null) { try { $visio.Quit() } catch {} }
}
