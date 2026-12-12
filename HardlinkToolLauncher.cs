using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("DuoLink Copy")]
[assembly: AssemblyProduct("DuoLink Copy")]
[assembly: AssemblyDescription("DuoLink Copy")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]
[assembly: AssemblyInformationalVersion("1.0.0")]

internal static class HardlinkToolLauncher
{
    private const string AppName = "DuoLink Copy";

    [STAThread]
    private static int Main(string[] paths)
    {
        string scriptPath = Path.Combine(Path.GetTempPath(), "HardlinkTool-" + Guid.NewGuid().ToString("N") + ".ps1");
        try
        {
            using (Stream embedded = Assembly.GetExecutingAssembly().GetManifestResourceStream("HardlinkTool.Script"))
            {
                if (embedded == null) throw new InvalidOperationException("程序缺少内嵌的图形界面脚本。");
                using (FileStream output = new FileStream(scriptPath, FileMode.CreateNew, FileAccess.Write, FileShare.Read))
                    embedded.CopyTo(output);
            }

            string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(powershell)) throw new FileNotFoundException("找不到 Windows PowerShell 5.1。", powershell);

            StringBuilder arguments = new StringBuilder("-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File ");
            arguments.Append(Quote(scriptPath));
            foreach (string path in paths) arguments.Append(" ").Append(Quote(path));

            ProcessStartInfo start = new ProcessStartInfo(powershell, arguments.ToString());
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.WindowStyle = ProcessWindowStyle.Hidden;
            start.RedirectStandardError = true;
            start.EnvironmentVariables["HARDLINK_TOOL_EXE"] = Assembly.GetExecutingAssembly().Location;
            using (Process child = Process.Start(start))
            {
                string errors = child.StandardError.ReadToEnd();
                child.WaitForExit();
                if (child.ExitCode != 0)
                {
                    MessageBox.Show(String.IsNullOrWhiteSpace(errors) ? "图形界面未能正常启动。" : errors,
                        AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                return child.ExitCode;
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            try { if (File.Exists(scriptPath)) File.Delete(scriptPath); }
            catch { }
        }
    }

    private static string Quote(string value)
    {
        return "\"" + value.Replace("\"", "\\\"") + "\"";
    }
}
