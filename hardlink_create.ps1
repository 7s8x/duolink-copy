<#
.SYNOPSIS
    将源文件夹递归映射到目的地，并为普通文件创建硬链接。
#>
if (-not ('HardlinkCreateNative' -as [type])) {
    Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class HardlinkCreateNative { [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] [return: MarshalAs(UnmanagedType.Bool)] public static extern bool CreateHardLink(string newFileName, string existingFileName, IntPtr securityAttributes); }'
}

function Get-CanonicalDirectory {
    param([string]$Path)
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.Length -gt [IO.Path]::GetPathRoot($full).Length) { return $full.TrimEnd('\') }
    return $full
}

function Assert-NoReparseAncestor {
    param([string]$Path)
    $current = Get-CanonicalDirectory $Path
    $root = [IO.Path]::GetPathRoot($current)
    while ($current.TrimEnd('\').Length -gt $root.TrimEnd('\').Length) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "路径包含目录链接或重解析点：$current"
        }
        $current = Get-CanonicalDirectory ([IO.Path]::GetDirectoryName($current))
    }
}

function Test-DirectoryOverlap {
    param([string]$First, [string]$Second)
    $a = $First.TrimEnd('\')
    $b = $Second.TrimEnd('\')
    return ($a.Equals($b, [StringComparison]::OrdinalIgnoreCase) -or
        $a.StartsWith($b + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $b.StartsWith($a + '\', [StringComparison]::OrdinalIgnoreCase))
}

function Get-DirectoryTransferPaths {
    param(
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$DestinationDirectory
    )
    $source = Get-CanonicalDirectory $SourceDirectory
    $destination = Get-CanonicalDirectory $DestinationDirectory
    if (-not [IO.Directory]::Exists($source)) { throw "源文件夹不存在：$source" }
    if (-not [IO.Directory]::Exists($destination)) { throw "目的地文件夹不存在：$destination" }
    Assert-NoReparseAncestor $source
    Assert-NoReparseAncestor $destination
    if ($source -eq [IO.Path]::GetPathRoot($source)) { throw '不能将卷根目录作为源文件夹。' }
    $leaf = [IO.Path]::GetFileName($source.TrimEnd('\'))
    if ([string]::IsNullOrEmpty($leaf)) { throw '不能将卷根目录作为源文件夹。' }
    $target = [IO.Path]::Combine($destination, $leaf)
    if (Test-DirectoryOverlap $source $target) { throw '源文件夹和目标文件夹不能相同或相互包含。' }
    return [PSCustomObject]@{ Source = $source; Destination = $destination; Target = $target }
}

function Get-FileTransferPaths {
    param([string]$SourceFile, [string]$DestinationDirectory)
    $source = [IO.Path]::GetFullPath($SourceFile)
    $destination = Get-CanonicalDirectory $DestinationDirectory
    if (-not [IO.File]::Exists($source)) { throw "源文件不存在：$source" }
    if (-not [IO.Directory]::Exists($destination)) { throw "目标文件夹不存在：$destination" }
    Assert-NoReparseAncestor $source
    Assert-NoReparseAncestor $destination
    $target = [IO.Path]::Combine($destination, [IO.Path]::GetFileName($source))
    if ($source.Equals($target, [StringComparison]::OrdinalIgnoreCase)) { throw '源文件和目标文件不能相同。' }
    return [PSCustomObject]@{ Source = $source; Destination = $destination; Target = $target }
}

function New-HardlinkFileCopy {
    param([string]$SourceFile, [string]$DestinationDirectory)
    $paths = Get-FileTransferPaths $SourceFile $DestinationDirectory
    Assert-HardlinkVolume ([IO.Path]::GetDirectoryName($paths.Source)) $paths.Destination
    if (Test-Path -LiteralPath $paths.Target) { return "跳过已有目标：$($paths.Target)" }
    if (-not [HardlinkCreateNative]::CreateHardLink($paths.Target, $paths.Source, [IntPtr]::Zero)) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "创建硬链接失败：$((New-Object ComponentModel.Win32Exception($code)).Message)"
    }
    return "已创建：$($paths.Target)"
}

function Measure-CopySourceBytes {
    param([string]$Path, [scriptblock]$OnScan)
    if ([IO.File]::Exists($Path)) { return ([IO.FileInfo]::new($Path)).Length }
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($Path)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    [long]$bytes = 0
    while ($pending.Count -gt 0) {
        foreach ($item in (Get-ChildItem -LiteralPath $pending.Pop() -Force -ErrorAction Stop)) {
            if (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                if ($item.PSIsContainer) { $pending.Push($item.FullName) }
                else { $bytes += $item.Length }
            }
            if ($OnScan -and $clock.ElapsedMilliseconds -ge 100) {
                & $OnScan
                $clock.Restart()
            }
        }
    }
    return $bytes
}

function Read-RobocopyProgress {
    param([IO.StreamReader]$Reader, $Progress, [switch]$Final)
    # Robocopy overwrites the console progress line using carriage returns.
    $lines = ($Progress.Pending + $Reader.ReadToEnd()) -split '[\r\n]'
    $Progress.Pending = if ($Final) { '' } else { $lines[-1] }
    $limit = if ($Final) { $lines.Count } else { $lines.Count - 1 }
    for ($i = 0; $i -lt $limit; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(\d+(?:[.,]\d+)?)%\s*$' -and $Progress.FilePath) {
            $percent = [double]::Parse($Matches[1].Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture)
            $Progress.Percent = [Math]::Min(100, $percent)
            if ($percent -ge 100 -and -not $Progress.FileComplete) {
                $Progress.CompletedBytes += $Progress.FileSize
                $Progress.FileComplete = $true
            }
        } elseif ($line -match '^\t[^\t]+\t\s*(\d+)\t((?:[A-Za-z]:\\|\\\\).+[^\\])$') {
            $Progress.FilePath = $Matches[2]
            $Progress.FileSize = [long]$Matches[1]
            $Progress.Percent = 0
            $Progress.FileComplete = $false
        } elseif ($line -match '^\s*(?:\d{1,4}[-/年].*\s)?(?:ERROR|错误)\s+\d+') {
            $Progress.FilePath = ''
            $Progress.Percent = 0
        }
    }
}

function Invoke-RobocopyTransfer {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$DestinationDirectory,
        [scriptblock]$OnProgress
    )
    $isFile = [IO.File]::Exists($SourcePath)
    $paths = if ($isFile) { Get-FileTransferPaths $SourcePath $DestinationDirectory }
             else { Get-DirectoryTransferPaths $SourcePath $DestinationDirectory }
    $robocopy = Join-Path ([Environment]::SystemDirectory) 'robocopy.exe'
    if (-not [IO.File]::Exists($robocopy)) { throw '系统中未找到 Robocopy。' }
    if (Test-Path -LiteralPath $paths.Target) { throw "目标已存在，请选择其他目的地：$($paths.Target)" }

    $log = [IO.Path]::GetTempFileName()
    $process = New-Object Diagnostics.Process
    $reader = $null
    $progress = [PSCustomObject]@{
        Pending = ''; FilePath = ''; FileSize = 0L; Percent = 0.0
        FileComplete = $false; CompletedBytes = 0L
    }
    try {
        # Reserve a fresh directory before copying, so existing hard links cannot be overwritten.
        if ($isFile) {
            # A trailing dot keeps a drive root's backslash away from the closing quote.
            $from = Join-Path ([IO.Path]::GetDirectoryName($paths.Source)) '.'
            $to = Join-Path $paths.Destination '.'
            $selection = '"{0}" /XC /XN /XO' -f [IO.Path]::GetFileName($paths.Source)
        } else {
            [void](New-Item -ItemType Directory -Path $paths.Destination -Name ([IO.Path]::GetFileName($paths.Target)) -ErrorAction Stop)
            $from = $paths.Source
            $to = $paths.Target
            $selection = '/E /DCOPY:DA'
        }
        $process.StartInfo.FileName = $robocopy
        $process.StartInfo.Arguments = '"{0}" "{1}" {2} /XJ /COPY:DAT /R:2 /W:1 /BYTES /FP /UNILOG:"{3}"' -f $from, $to, $selection, $log
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        [void]$process.Start()
        do {
            $exited = $process.WaitForExit(100)
            if (-not $reader -and ([IO.FileInfo]::new($log)).Length -ge 2) {
                $stream = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
                $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::Unicode)
            }
            if ($reader) { Read-RobocopyProgress $reader $progress -Final:$exited }
            if ($OnProgress) { & $OnProgress $progress }
        } while (-not $exited)
        return [PSCustomObject]@{
            Source = $paths.Source; Target = $paths.Target
            ExitCode = $process.ExitCode; Log = [IO.File]::ReadAllText($log, [Text.Encoding]::Unicode)
            CompletedBytes = $progress.CompletedBytes
        }
    } finally {
        if ($reader) { $reader.Dispose() }
        $process.Dispose()
        Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
    }
}

function Assert-HardlinkVolume {
    param([string]$SourceDirectory, [string]$DestinationDirectory)
    $sourceVolume = Get-Volume -FilePath $SourceDirectory -ErrorAction Stop
    $destinationVolume = Get-Volume -FilePath $DestinationDirectory -ErrorAction Stop
    if (-not $sourceVolume.UniqueId.Equals($destinationVolume.UniqueId, [StringComparison]::OrdinalIgnoreCase)) {
        throw '源与目标必须位于同一卷。'
    }
    if ($sourceVolume.FileSystemType -ne 'NTFS') { throw '只支持在 NTFS 卷内创建硬链接。' }
}

function New-HardlinkDirectoryCopy {
    param(
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$DestinationDirectory,
        [scriptblock]$OnProgress
    )
    $paths = Get-DirectoryTransferPaths $SourceDirectory $DestinationDirectory
    $source = $paths.Source
    $target = $paths.Target
    Assert-HardlinkVolume $source $paths.Destination
    if ([IO.File]::Exists($target)) { throw "目标路径是文件：$target" }
    if ([IO.Directory]::Exists($target)) {
        Assert-NoReparseAncestor $target
    } else {
        [void][IO.Directory]::CreateDirectory($target)
    }

    $result = [PSCustomObject]@{
        Source = $source; Target = $target; Created = 0; Skipped = 0
        Failed = 0; Directories = 0; Failures = (New-Object 'System.Collections.Generic.List[string]')
    }
    $pending = New-Object 'System.Collections.Generic.Stack[object]'
    $pending.Push([PSCustomObject]@{ Source = $source; Target = $target })
    while ($pending.Count -gt 0) {
        $pair = $pending.Pop()
        $result.Directories++
        try { $children = @(Get-ChildItem -LiteralPath $pair.Source -Force -ErrorAction Stop) }
        catch {
            $result.Failed++
            $result.Failures.Add("$($pair.Source)：$($_.Exception.Message)")
            continue
        }
        foreach ($child in $children) {
            $newPath = [IO.Path]::Combine($pair.Target, $child.Name)
            try {
                if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                    $result.Skipped++
                } elseif ($child.PSIsContainer) {
                    if ([IO.File]::Exists($newPath)) { throw "目标位置是文件：$newPath" }
                    if ([IO.Directory]::Exists($newPath)) {
                        if (([IO.File]::GetAttributes($newPath) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                            throw "目标目录是重解析点：$newPath"
                        }
                    } else {
                        [void][IO.Directory]::CreateDirectory($newPath)
                    }
                    $pending.Push([PSCustomObject]@{ Source = $child.FullName; Target = $newPath })
                } elseif ([IO.File]::Exists($newPath) -or [IO.Directory]::Exists($newPath)) {
                    $result.Skipped++
                } elseif ([HardlinkCreateNative]::CreateHardLink($newPath, $child.FullName, [IntPtr]::Zero)) {
                    $result.Created++
                } else {
                    $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                    throw "创建硬链接失败：$((New-Object ComponentModel.Win32Exception($code)).Message)"
                }
            } catch {
                $result.Failed++
                $result.Failures.Add("$($child.FullName) → $($newPath)：$($_.Exception.Message)")
            }
            if ($OnProgress) { & $OnProgress $result $child.FullName }
        }
    }
    return $result
}
