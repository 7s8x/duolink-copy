<#
.SYNOPSIS
    DuoLink Copy（图形界面：查询、创建硬链接与复制）。
.DESCRIPTION
    打开窗口后，把文件或文件夹直接拖入即可显示硬链接个数与所有路径。
    也可以把文件 / 文件夹拖到单文件程序图标上，自动打开并扫描。
.PARAMETER InitialPath
    可选。启动时直接扫描的路径（拖到程序图标上时会自动传入）。
#>

param([string[]]$InitialPath)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
. (Join-Path $scriptDir "hardlink_core.ps1")
. (Join-Path $scriptDir "hardlink_create.ps1")

# ---------- 控件 ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = "DuoLink Copy"
$form.Size = New-Object System.Drawing.Size(840, 680)
if ($env:HARDLINK_TOOL_EXE -and [IO.File]::Exists($env:HARDLINK_TOOL_EXE)) {
    $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($env:HARDLINK_TOOL_EXE)
} elseif ([IO.File]::Exists((Join-Path $scriptDir "HardlinkTool.ico"))) {
    $form.Icon = [System.Drawing.Icon]::new((Join-Path $scriptDir "HardlinkTool.ico"))
}

$form.StartPosition = "CenterScreen"
$form.MinimumSize = New-Object Drawing.Size(840, 680)

$tabs = New-Object Windows.Forms.TabControl
$tabs.Dock = 'Fill'
$tabs.SizeMode = 'Fixed'
$tabs.DrawMode = 'OwnerDrawFixed'
$tabFont = New-Object Drawing.Font('Microsoft YaHei UI', 11, [Drawing.FontStyle]::Bold)
$tabs.Font = $tabFont
$tabs.Add_Resize({
    param($sender, $eventArgs)
    $width = [Math]::Max(1, [int][Math]::Floor(($sender.ClientSize.Width - 6) / 2))
    if ($sender.ItemSize.Width -ne $width -or $sender.ItemSize.Height -ne 38) {
        $sender.ItemSize = New-Object Drawing.Size($width, 38)
    }
})
$tabs.Add_SelectedIndexChanged({ param($sender, $eventArgs); $sender.Invalidate() })
$tabs.Add_DrawItem({
    param($sender, $eventArgs)
    $selected = $eventArgs.Index -eq $sender.SelectedIndex
    $background = if ($selected) { [Drawing.Brushes]::RoyalBlue } else { [Drawing.Brushes]::WhiteSmoke }
    $foreground = if ($selected) { [Drawing.Color]::White } else { [Drawing.Color]::FromArgb(45, 58, 75) }
    $bounds = $eventArgs.Bounds
    $eventArgs.Graphics.FillRectangle($background, $bounds)
    $flags = [Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, SingleLine'
    [Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics, $sender.TabPages[$eventArgs.Index].Text,
        $sender.Font, $bounds, $foreground, $flags)
    if ($selected -and $sender.Focused) { $eventArgs.DrawFocusRectangle() }
})
$tabs.Add_Disposed({ $tabFont.Dispose() })
$createPage = New-Object Windows.Forms.TabPage('创建')
$queryPage = New-Object Windows.Forms.TabPage('查询')
$tabs.TabPages.AddRange(@($createPage, $queryPage))
$form.Controls.Add($tabs)
$form.PerformLayout()
$createPage.Size = $tabs.DisplayRectangle.Size
$queryPage.Size = $tabs.DisplayRectangle.Size

function Add-UiControl {
    param($Parent, [string]$Type, [string]$Text, [int]$X, [int]$Y, [int]$Width, [int]$Height,
          [string]$Anchor = 'Top, Left')
    $control = New-Object "Windows.Forms.$Type"
    $control.Text = $Text
    $control.SetBounds($X, $Y, $Width, $Height)
    $control.Anchor = $Anchor
    $Parent.Controls.Add($control)
    return $control
}

function Add-DropZone {
    param($Page, [string]$Hint, [int]$Y, [int]$Height)
    $zone = Add-UiControl $Page Button $Hint 20 $Y 780 $Height 'Top, Left, Right'
    $zone.BackColor = [Drawing.Color]::FromArgb(235, 245, 255)
    $zone.FlatStyle = 'Flat'
    $zone.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(160, 191, 222)
    $zone.ForeColor = [Drawing.Color]::FromArgb(0, 76, 142)
    $zone.AllowDrop = $true
    return $zone
}

function Add-ReportBox {
    param($Page, [int]$Y, [int]$Height)
    $box = Add-UiControl $Page TextBox '' 20 $Y 780 $Height 'Top, Bottom, Left, Right'
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.ScrollBars = 'Both'
    $box.WordWrap = $false
    return $box
}

$null = Add-UiControl $createPage Label '来源' 20 14 120 22
$btnSource = Add-DropZone $createPage "拖入文件或文件夹，也可点击选择文件" 40 76
$btnSource.AccessibleName = '来源'
$btnSourceFolder = Add-UiControl $createPage Button '选择文件夹…' 670 8 130 28 'Top, Right'
$null = Add-UiControl $createPage Label '目标目录' 20 130 780 22
$btnDestination = Add-DropZone $createPage "拖入一个目标文件夹，也可点击选择" 156 76
$btnDestination.AccessibleName = '目标目录'
$null = Add-UiControl $createPage Label '操作方式' 20 250 80 24
$mode = Add-UiControl $createPage ComboBox '' 105 246 170 26
$mode.AccessibleName = '操作方式'
$mode.DropDownStyle = 'DropDownList'
$mode.Items.AddRange(@('硬链接', '复制（Robocopy）'))
$mode.SelectedIndex = 0
$btnCreate = Add-UiControl $createPage Button '创建硬链接' 640 240 160 36 'Top, Right'
$btnCreate.Enabled = $false
$fileProgressLabel = Add-UiControl $createPage Label '当前文件' 20 286 780 20 'Top, Left, Right'
$fileProgressBar = Add-UiControl $createPage ProgressBar '' 20 308 780 14 'Top, Left, Right'
$batchProgressLabel = Add-UiControl $createPage Label '整批任务' 20 331 780 20 'Top, Left, Right'
$batchProgressBar = Add-UiControl $createPage ProgressBar '' 20 353 780 14 'Top, Left, Right'
$copyProgressControls = @($fileProgressLabel, $fileProgressBar, $batchProgressLabel, $batchProgressBar)
foreach ($control in $copyProgressControls) { $control.Visible = $false }
$createReport = Add-ReportBox $createPage 292 266
$createStatus = Add-UiControl $createPage Label '选择来源和目标目录。' 20 568 780 38 'Bottom, Left, Right'

$queryDrop = Add-DropZone $queryPage "拖入文件或文件夹立即查询，也可点击选择文件" 18 88
$queryDrop.AccessibleName = '查询文件'
$chkRecurse = Add-UiControl $queryPage CheckBox '递归子目录' 20 120 120 28
$chkRecurse.Checked = $true
$chkOnly = Add-UiControl $queryPage CheckBox '仅显示多链接' 150 120 130 28
$btnBrowse = Add-UiControl $queryPage Button '选择文件夹…' 525 120 130 28 'Top, Right'
$btnExport = Add-UiControl $queryPage Button '导出 CSV' 670 120 130 28 'Top, Right'
$txt = Add-ReportBox $queryPage 162 396
$status = Add-UiControl $queryPage Label '拖入文件或文件夹开始查询。' 20 568 780 38 'Bottom, Left, Right'

$script:creating = $false
$script:sources = @()
$script:destination = ''
# ---------- 核心逻辑 ----------
$master = @{}
$totalScanned = 0

function Merge-Cluster {
    param([PSCustomObject]$Res)
    $script:totalScanned += $Res.Total
    foreach ($c in $Res.Clusters) {
        $key = (($c.Paths | Sort-Object) -join "`n").GetHashCode().ToString()
        if (-not $script:master.ContainsKey($key)) { $script:master[$key] = $c }
    }
}

function Show-Report {
    param([string]$ScannedLabel)
    $merged = [PSCustomObject]@{
        Total = $script:totalScanned
        MultiClusters = @($script:master.Values | Where-Object { $_.LinkCount -gt 1 }).Count
        Clusters = @($script:master.Values | Sort-Object LinkCount -Descending)
    }
    $report = Format-HardlinkReport -Result $merged -ScannedPath $ScannedLabel
    $txt.Text = $report
    $status.Text = "已扫描 $($merged.Total) 个文件，发现 $($merged.MultiClusters) 个含多链接的簇。"
}

function Scan-Paths {
    param([string[]]$Paths)
    if (-not $Paths -or $Paths.Count -eq 0) { return }
    $script:master = @{}
    $script:totalScanned = 0
    $labels = @()
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) { $status.Text = "路径不存在：$p"; continue }
        $labels += $p
        $res = Get-HardlinkClusters -Path $p -Recurse:$chkRecurse.Checked -OnlyMultiples:$chkOnly.Checked
        Merge-Cluster -Res $res
    }
    $lbl = if ($labels.Count -gt 1) { "（多个目标）" } else { $labels[0] }
    Show-Report -ScannedLabel $lbl
}


function Choose-Paths {
    param([switch]$Folder)
    if ($Folder) { $dialog = New-Object Windows.Forms.FolderBrowserDialog }
    else {
        $dialog = New-Object Windows.Forms.OpenFileDialog
        $dialog.Multiselect = $true
    }
    try {
        if ($dialog.ShowDialog($form) -eq 'OK') {
            if ($Folder) { return $dialog.SelectedPath }
            return $dialog.FileNames
        }
    } finally { $dialog.Dispose() }
}

function Set-TransferInput {
    param([string[]]$Paths, [switch]$Destination)
    if ($script:creating -or -not $Paths) { return }
    if ($Destination) {
        if ($Paths.Count -ne 1 -or -not [IO.Directory]::Exists($Paths[0])) {
            $createStatus.Text = '请拖入一个目标文件夹。'
            return
        }
        $script:destination = $Paths[0]
        $btnDestination.Text = $script:destination
    } else {
        $script:sources = @($Paths | Select-Object -Unique)
        $first = $script:sources[0]
        $btnSource.Text = if ($script:sources.Count -eq 1) { $first } else { "$($script:sources.Count) 个来源 · $first" }
    }
    $btnCreate.Enabled = $script:sources.Count -gt 0 -and [bool]$script:destination
    $createStatus.Text = if ($btnCreate.Enabled) { '已就绪，可以开始。' } else { '请选择另一项路径。' }
}

function Enable-PathDrop {
    param($Control, [scriptblock]$OnDrop)
    $Control.AllowDrop = $true
    $Control.Add_DragEnter({
        param($sender, $eventArgs)
        if (-not $script:creating -and $eventArgs.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) {
            $eventArgs.Effect = [Windows.Forms.DragDropEffects]::Copy
        }
    })
    $Control.Add_DragDrop($OnDrop)
}

$btnSource.Add_Click({ Set-TransferInput -Paths @(Choose-Paths) })
$btnSourceFolder.Add_Click({ Set-TransferInput -Paths @(Choose-Paths -Folder) })
$btnDestination.Add_Click({ Set-TransferInput -Destination -Paths @(Choose-Paths -Folder) })
Enable-PathDrop $btnSource {
    param($sender, $eventArgs)
    Set-TransferInput -Paths $eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop)
}
Enable-PathDrop $btnDestination {
    param($sender, $eventArgs)
    Set-TransferInput -Destination -Paths $eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop)
}
foreach ($control in @($queryPage, $queryDrop, $txt, $status, $chkRecurse, $chkOnly, $btnBrowse, $btnExport)) {
    Enable-PathDrop $control {
        param($sender, $eventArgs)
        Scan-Paths -Paths $eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop)
    }
}
$queryDrop.Add_Click({ Scan-Paths -Paths @(Choose-Paths) })
$btnBrowse.Add_Click({ Scan-Paths -Paths @(Choose-Paths -Folder) })
$mode.Add_SelectedIndexChanged({
    $copyMode = $mode.SelectedIndex -eq 1
    $btnCreate.Text = if ($copyMode) { '开始复制' } else { '创建硬链接' }
    foreach ($control in $copyProgressControls) { $control.Visible = $copyMode }
    $reportTop = if ($copyMode) { 382 } else { 292 }
    $createReport.SetBounds($createReport.Left, $reportTop, $createReport.Width, $createStatus.Top - 10 - $reportTop)
})

$btnExport.Add_Click({
    if ($script:master.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show("请先扫描出结果再导出。", "提示"); return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = "CSV 文件 (*.csv)|*.csv"
    $dlg.FileName = "hardlink_result.csv"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $rows = @()
        foreach ($c in $script:master.Values) {
            foreach ($p in $c.Paths) { $rows += [PSCustomObject]@{ Count = $c.LinkCount; Path = $p } }
        }
        $rows | Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8
        [System.Windows.Forms.MessageBox]::Show("已导出至：`n" + $dlg.FileName, "完成")
    }
})


$btnCreate.Add_Click({
    if ($script:creating -or -not $btnCreate.Enabled) { return }
    $script:creating = $true
    $isCopy = $mode.SelectedIndex -eq 1
    $createPage.Enabled = $false
    $queryPage.Enabled = $false
    $createReport.Clear()
    $createStatus.Text = '正在检查来源与目标…'
    $form.Update()
    $failed = 0
    try {
        [long]$totalBytes = 0
        [long]$completedBytes = 0
        if ($isCopy) {
            $fileProgressBar.Value = 0
            $batchProgressBar.Value = 0
            $fileProgressLabel.Text = '当前文件 · 等待复制'
            $batchProgressLabel.Text = '整批任务 · 正在统计文件大小…'
        }
        $targets = @{}
        foreach ($source in $script:sources) {
            $paths = if ([IO.File]::Exists($source)) { Get-FileTransferPaths $source $script:destination }
                     else { Get-DirectoryTransferPaths $source $script:destination }
            if ($targets.ContainsKey($paths.Target)) { throw "多个来源对应同一目标：$($paths.Target)" }
            if ($isCopy -and (Test-Path -LiteralPath $paths.Target)) { throw "目标已存在：$($paths.Target)" }
            $targets[$paths.Target] = $paths.Source
        }
        foreach ($target in $targets.Keys) {
            foreach ($source in $targets.Values) {
                if (Test-DirectoryOverlap $source $target) { throw "目标与来源重叠：$target" }
            }
        }
        if ($isCopy) {
            $form.Update()
            foreach ($source in $script:sources) {
                $totalBytes += Measure-CopySourceBytes $source -OnScan { [Windows.Forms.Application]::DoEvents() }
            }
        }
        $index = 0
        foreach ($source in $script:sources) {
            $index++
            $createStatus.Text = "正在处理 $index / $($script:sources.Count)：$source"
            $form.Update()
            try {
                if ($isCopy) {
                    $samples = [Collections.Generic.Queue[object]]::new()
                    $clock = [Diagnostics.Stopwatch]::StartNew()
                    $result = Invoke-RobocopyTransfer $source $script:destination -OnProgress {
                        param($progress)
                        $bytes = $progress.CompletedBytes
                        if ($progress.FilePath -and -not $progress.FileComplete) {
                            $bytes += [long]($progress.FileSize * $progress.Percent / 100)
                        }
                        $batchBytes = $completedBytes + $bytes
                        $now = $clock.Elapsed.TotalSeconds
                        $samples.Enqueue([PSCustomObject]@{ Time = $now; Bytes = $bytes })
                        while ($samples.Count -gt 1 -and $now - $samples.Peek().Time -gt 3) { [void]$samples.Dequeue() }
                        $oldest = $samples.Peek()
                        $seconds = $now - $oldest.Time
                        $speed = if ($seconds -ge 0.5) {
                            '约 {0:N1} MiB/s' -f ([Math]::Max(0, $bytes - $oldest.Bytes) / $seconds / 1MB)
                        } else { '正在估算速度' }
                        if ($progress.FilePath) {
                            $fileProgressBar.Value = [int][Math]::Floor($progress.Percent)
                            $fileProgressLabel.Text = '当前文件 · {0:0.0}% · {1} · {2}' -f $progress.Percent, $speed, [IO.Path]::GetFileName($progress.FilePath)
                        } else {
                            $fileProgressBar.Value = 0
                            $fileProgressLabel.Text = '当前文件 · 等待进度数据'
                        }
                        $percent = if ($totalBytes -gt 0) { [Math]::Min(99, [Math]::Floor(100.0 * $batchBytes / $totalBytes)) } else { 0 }
                        $batchProgressBar.Value = [int]$percent
                        $batchProgressLabel.Text = '整批任务 · {0}% · {1:N1} / {2:N1} MiB' -f $percent, ($batchBytes / 1MB), ($totalBytes / 1MB)
                        [Windows.Forms.Application]::DoEvents()
                    }
                    $completedBytes += $result.CompletedBytes
                    if ($result.ExitCode -ge 8) { $failed++ }
                    $lines = @("目标：$($result.Target)", "Robocopy 退出码：$($result.ExitCode)", $result.Log)
                } elseif ([IO.File]::Exists($source)) {
                    $lines = @(New-HardlinkFileCopy $source $script:destination)
                } else {
                    $result = New-HardlinkDirectoryCopy $source $script:destination -OnProgress { [Windows.Forms.Application]::DoEvents() }
                    if ($result.Failed -gt 0) { $failed++ }
                    $lines = @("目标：$($result.Target)", "创建 $($result.Created)，跳过 $($result.Skipped)，失败 $($result.Failed)。") + @($result.Failures.ToArray())
                }
            } catch {
                $failed++
                $lines = @("失败：$source", $_.Exception.Message)
            }
            $createReport.AppendText(($lines -join [Environment]::NewLine) + [Environment]::NewLine + [Environment]::NewLine)
        }
        $createStatus.Text = "处理完成：$index 个来源，$failed 个遇到错误。"
        if ($isCopy) {
            $fileProgressLabel.Text = '当前文件 · 任务已结束'
            if ($failed -eq 0 -and $completedBytes -ge $totalBytes) { $batchProgressBar.Value = 100 }
            $batchProgressLabel.Text = '整批任务 · {0}% · 已复制约 {1:N1} / {2:N1} MiB' -f $batchProgressBar.Value, ($completedBytes / 1MB), ($totalBytes / 1MB)
        }
    } catch {
        $createStatus.Text = '操作未开始，请查看提示。'
        $createReport.Text = $_.Exception.Message
    } finally {
        $script:creating = $false
        $createPage.Enabled = $true
        $queryPage.Enabled = $true
    }
})

$form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($script:creating) { $eventArgs.Cancel = $true }
})

if ($InitialPath) {
    $tabs.SelectedTab = $queryPage
    Scan-Paths -Paths $InitialPath
}
[System.Windows.Forms.Application]::Run($form)
