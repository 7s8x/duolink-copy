# DuoLink Copy

![DuoLink Copy 图标](HardlinkTool-icon.png)

Windows 图形界面工具，支持查询硬链接、递归创建硬链接，以及通过 Robocopy 递归复制文件夹。

## 下载与运行

在 [Releases](https://github.com/7s8x/duolink-copy/releases/latest) 的 Assets 中下载 `DuoLink.Copy.exe`，双击运行。使用时只需要这个 EXE；无需安装第三方软件，也无需另行下载脚本或启动器。系统需要 Windows、PowerShell 5.1 和 .NET Framework 4.x。硬链接模式要求源与目的地位于同一个 NTFS 卷，复制模式使用 Windows 自带的 Robocopy，支持跨卷。

## 图形界面

### 查询硬链接

打开“查询”标签页，把文件或文件夹拖入页面即可开始扫描，也可以点击拖放区选择文件，或点击“选择文件夹”。可选择“递归子目录”“仅显示多链接”，查询结果可导出 CSV。把文件或文件夹拖到 EXE 图标上，也会直接打开“查询”页并扫描。

### 递归创建硬链接或复制文件夹

1. 打开“创建”标签页，将一个或多个文件或文件夹拖到“来源”。也可点击拖放区选择文件，或点击“选择文件夹”。
2. 将一个文件夹拖到“目标目录”，或点击该区域选择文件夹。
3. 选择“硬链接”或“复制（Robocopy）”，点击操作按钮，完成后查看报告。

单个文件以原文件名放入目标目录。对于来源文件夹，两种模式都会在目标目录下使用原文件夹名，递归处理子目录并保留空目录。

- **硬链接**为普通文件建立硬链接。目标同名目录会合并，已有同名文件会跳过。文件与目录类型冲突等错误会列入失败详情，其余项目继续执行。
- **复制（Robocopy）**生成独立文件，要求同名目标路径尚不存在。复制前会统计文件总大小，复制时显示当前文件百分比、最近几秒的估算速度，以及按字节汇总的整批进度。复制报告显示 Robocopy 的输出和退出码。复制遇到错误时，目标中可能保留已复制的文件。

## 注意事项

- 硬链接共享同一份文件数据；从任一路径修改文件内容，其他路径会看到相同变化。
- 目录本身不会变成硬链接；目录结构由普通文件夹组成。
- 创建前检查同卷 NTFS、源与目标是否重叠，以及所选路径是否包含目录重解析点。源目录内的符号链接、联接点等重解析点会跳过，不跟随。
- 已成功创建的链接不会因后续单项失败而回滚。失败后可修复问题并再次执行；已有目标文件会被跳过。

## 开发与构建

仓库保留 PowerShell 界面及核心脚本、C# 启动器源码，以及 build-single-file.ps1。构建脚本使用 Windows 自带的 .NET Framework C# 编译器，把脚本与多尺寸图标嵌入单个 GUI EXE。需要重新生成图标时，先运行 make-icon.ps1：

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\make-icon.ps1
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build-single-file.ps1

运行 EXE 时，启动器会在系统临时目录展开内嵌脚本，由 Windows PowerShell 启动图形界面；关闭界面后清理临时脚本。用户分发时只需 `DuoLink Copy.exe`。

## 许可证

Copyright © 2026 [7s8x](https://github.com/7s8x)。本项目采用 [MIT 许可证](LICENSE)。
