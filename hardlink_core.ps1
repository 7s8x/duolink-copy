<#
.SYNOPSIS
    硬链接查询核心模块（被 CLI 与 GUI 共用）。
    基于 fsutil hardlink list。硬链接只能存在于同一 NTFS 卷内。
#>

function Normalize-Paths {
    param([string[]]$Raw, [string]$Qualifier)
    $out = @()
    foreach ($p in $Raw) {
        $t = $p.Trim()
        if ($t -eq "") { continue }
        if ($t -match '^[A-Za-z]:\\' -or $t -match '^\\\?\\' -or $t -match '^\\\\') {
            $out += $t
        } elseif ($t -match '^\\') {
            # 卷内相对路径，补上前缀盘符（如 J:）
            $out += ($Qualifier + $t)
        } else {
            $out += $t
        }
    }
    return ($out | Sort-Object -Unique)
}

function Get-HardlinkClusters {
    param(
        [string]$Path,
        [switch]$Recurse,
        [switch]$OnlyMultiples
    )

    $ErrorActionPreference = 'SilentlyContinue'
    $items = @()

    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path
        if ($item.PSIsContainer) {
            if ($Recurse) {
                $items = Get-ChildItem -LiteralPath $Path -File -Recurse
            } else {
                $items = Get-ChildItem -LiteralPath $Path -File
            }
        } else {
            $items = @($item)
        }
    } else {
        $items = Get-ChildItem -Path $Path -File
    }

    $clusters = @{}
    $total = 0

    foreach ($f in $items) {
        $total++
        $qual = Split-Path $f.FullName -Qualifier
        $raw = & fsutil hardlink list $f.FullName 2>&1
        $paths = Normalize-Paths -Raw $raw -Qualifier $qual
        $n = $paths.Count

        if ($OnlyMultiples -and $n -le 1) { continue }

        $sorted = $paths | Sort-Object
        $key = ($sorted -join "`n").GetHashCode().ToString()
        if (-not $clusters.ContainsKey($key)) {
            $clusters[$key] = [PSCustomObject]@{
                Representative = $f.Name
                Paths = $sorted
                LinkCount = $n
            }
        }
    }

    $multi = @($clusters.Values | Where-Object { $_.LinkCount -gt 1 }).Count

    return [PSCustomObject]@{
        Total = $total
        MultiClusters = $multi
        Clusters = @($clusters.Values | Sort-Object LinkCount -Descending)
        OnlyMultiples = [bool]$OnlyMultiples
    }
}

function Format-HardlinkReport {
    param([PSCustomObject]$Result, [string]$ScannedPath)

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("====== 硬链接检查结果 ======")
    if ($ScannedPath) { [void]$sb.AppendLine("目标: $ScannedPath") }
    [void]$sb.AppendLine("已扫描文件总数   : $($Result.Total)")
    [void]$sb.AppendLine("含多链接的文件簇 : $($Result.MultiClusters)")
    [void]$sb.AppendLine("=============================")
    [void]$sb.AppendLine()

    if ($Result.Clusters.Count -eq 0) {
        [void]$sb.AppendLine("未发现任何（符合条件的）硬链接。")
        return $sb.ToString()
    }

    $idx = 1
    foreach ($c in $Result.Clusters) {
        [void]$sb.AppendLine("【簇 #$idx】硬链接数量: $($c.LinkCount)    示例文件: $($c.Representative)")
        foreach ($p in $c.Paths) {
            [void]$sb.AppendLine("    - $p")
        }
        [void]$sb.AppendLine()
        $idx++
    }
    return $sb.ToString()
}
