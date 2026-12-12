<#
.SYNOPSIS
    使用 Windows 自带的 .NET Framework 编译器生成单文件 GUI 程序。
#>
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $MyInvocation.MyCommand.Path
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) {
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (-not (Test-Path -LiteralPath $compiler)) { throw '未找到 Windows 自带的 .NET Framework C# 编译器。' }

$gui = [IO.File]::ReadAllText((Join-Path $project 'hardlink_gui.ps1'))
$core = [IO.File]::ReadAllText((Join-Path $project 'hardlink_core.ps1'))
$create = [IO.File]::ReadAllText((Join-Path $project 'hardlink_create.ps1'))
$coreImport = '. (Join-Path $scriptDir "hardlink_core.ps1")'
$createImport = '. (Join-Path $scriptDir "hardlink_create.ps1")'
if (-not $gui.Contains($coreImport) -or -not $gui.Contains($createImport)) {
    throw 'GUI 脚本的模块引用与构建脚本不匹配。'
}
$bundle = $gui.Replace($coreImport, $core).Replace($createImport, $create)
$tempBundle = Join-Path ([IO.Path]::GetTempPath()) ('HardlinkTool-build-' + [guid]::NewGuid().ToString('N') + '.ps1')
try {
    [IO.File]::WriteAllText($tempBundle, $bundle, (New-Object Text.UTF8Encoding($true)))
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($tempBundle, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw ('打包脚本语法检查失败：' + ($errors[0].Message)) }

    $output = Join-Path $project 'DuoLink Copy.exe'
    $icon = Join-Path $project 'HardlinkTool.ico'
    if (-not (Test-Path -LiteralPath $icon)) { throw '缺少 HardlinkTool.ico，请先运行 make-icon.ps1。' }
    $launcher = Join-Path $project 'HardlinkToolLauncher.cs'
    & $compiler /nologo /target:winexe /platform:anycpu /optimize+ /utf8output "/out:$output" "/resource:$tempBundle,HardlinkTool.Script" "/win32icon:$icon" /reference:System.Windows.Forms.dll $launcher
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $output)) {
        throw '单文件程序编译失败。'
    }
    Write-Output "已生成：$output"
}
finally {
    if (Test-Path -LiteralPath $tempBundle) { Remove-Item -LiteralPath $tempBundle -Force }
}
