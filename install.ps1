# LPStudioInstaller - CLI Installer
# Tương thích Windows PowerShell 5.1 & PowerShell 7+. File lưu UTF-8 có BOM (bắt buộc để PowerShell 5.1 đọc đúng tiếng Việt).
# Gọi từ phần mềm khác: powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<đường dẫn>\install.ps1"
#   Nên chép file ra %TEMP% trước khi gọi: cài xong script tự xoá chính nó.
#   Mã thoát: 0 = cài xong, 1 = lỗi, 2 = người dùng huỷ, 3 = không được cấp quyền admin (bấm No ở UAC)
# Chạy từ mạng: iex ((irm <url>).TrimStart([char]0xFEFF))   (không có mã thoát)

function Invoke-LPStudioInstaller {
    # Đường dẫn file .ps1 để tự xoá khi cài xong (rỗng khi chạy bằng irm | iex)
    param([string]$SelfPath = $PSCommandPath)

    $ErrorActionPreference = 'Stop'

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {}

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Add-Type -AssemblyName System.Net.Http

    if (-not ([System.Management.Automation.PSTypeName]'LPSNativeWin32').Type) {
        Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class LPSNativeWin32 {
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
}
"@
    }

    # Tự động nâng quyền Administrator nếu đang chạy ở quyền thường
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        $elevatedScript = Join-Path $env:TEMP "LPS_Installer_Elevated.ps1"
        $fnBody = (Get-Item Function:\Invoke-LPStudioInstaller).Definition
        $selfArg = ([string]$SelfPath).Replace("'", "''")
        $scriptContent = "function Invoke-LPStudioInstaller {`r`n$fnBody`r`n}`r`nexit @(Invoke-LPStudioInstaller -SelfPath '$selfArg')[-1]"
        [System.IO.File]::WriteAllText($elevatedScript, $scriptContent, [System.Text.Encoding]::UTF8)

        # Chờ bản admin chạy xong rồi trả lại mã thoát của nó, để phần mềm gọi biết kết quả
        try {
            $p = New-Object System.Diagnostics.Process
            $p.StartInfo.FileName = "powershell.exe"
            $p.StartInfo.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$elevatedScript`""
            $p.StartInfo.UseShellExecute = $true
            $p.StartInfo.Verb = "runas"
            [void]$p.Start()
            $p.WaitForExit()
            return $p.ExitCode
        } catch {
            # Bấm No ở hộp thoại UAC
            try { Remove-Item -LiteralPath $elevatedScript -Force -ErrorAction SilentlyContinue } catch {}
            return 3
        }
    }

    # Dọn file tạm nâng quyền nếu có
    $selfElevatedFile = Join-Path $env:TEMP "LPS_Installer_Elevated.ps1"
    if (Test-Path $selfElevatedFile) {
        try { Remove-Item -LiteralPath $selfElevatedFile -Force -ErrorAction SilentlyContinue } catch {}
    }

    [System.Windows.Forms.Application]::EnableVisualStyles()

    # ═══════════════════════════════════════════════════════
    #  GIAO DIỆN HỘP THOẠI TIẾN TRÌNH ĐƠN GIẢN
    # ═══════════════════════════════════════════════════════

    $clrBg      = [System.Drawing.Color]::FromArgb(13, 17, 27)
    $clrPanel   = [System.Drawing.Color]::FromArgb(20, 28, 44)
    $clrText    = [System.Drawing.Color]::FromArgb(228, 234, 240)
    $clrDim     = [System.Drawing.Color]::FromArgb(130, 145, 165)
    $clrAccent  = [System.Drawing.Color]::FromArgb(0, 210, 255)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "LP Studio Installer"
    $form.Size = New-Object System.Drawing.Size(540, 200)
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $form.MaximizeBox = $false
    $form.BackColor = $clrBg
    $form.ForeColor = $clrText

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "CÀI ĐẶT TỰ ĐỘNG LPS STUDIO"
    $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = $clrAccent
    $lblTitle.AutoSize = $false
    $lblTitle.Size = New-Object System.Drawing.Size(490, 26)
    $lblTitle.Location = New-Object System.Drawing.Point(22, 16)
    $form.Controls.Add($lblTitle)

    $lblStep = New-Object System.Windows.Forms.Label
    $lblStep.Text = "Đang chuẩn bị cài đặt..."
    $lblStep.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $lblStep.ForeColor = $clrText
    $lblStep.AutoSize = $false
    $lblStep.Size = New-Object System.Drawing.Size(415, 24)
    $lblStep.Location = New-Object System.Drawing.Point(22, 52)
    $form.Controls.Add($lblStep)

    $lblPercent = New-Object System.Windows.Forms.Label
    $lblPercent.Text = "0%"
    $lblPercent.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $lblPercent.ForeColor = $clrAccent
    $lblPercent.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblPercent.AutoSize = $false
    $lblPercent.Size = New-Object System.Drawing.Size(65, 24)
    $lblPercent.Location = New-Object System.Drawing.Point(442, 52)
    $form.Controls.Add($lblPercent)

    $progressBar = New-Object System.Windows.Forms.ProgressBar
    $progressBar.Location = New-Object System.Drawing.Point(22, 84)
    $progressBar.Size = New-Object System.Drawing.Size(485, 24)
    $progressBar.Minimum = 0
    $progressBar.Maximum = 100
    $progressBar.Value = 0
    $progressBar.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
    $form.Controls.Add($progressBar)

    $lblDetail = New-Object System.Windows.Forms.Label
    $lblDetail.Text = "Vui lòng giữ cửa sổ này mở trong suốt quá trình cài đặt."
    $lblDetail.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $lblDetail.ForeColor = $clrDim
    $lblDetail.AutoSize = $false
    $lblDetail.Size = New-Object System.Drawing.Size(485, 22)
    $lblDetail.Location = New-Object System.Drawing.Point(22, 120)
    $form.Controls.Add($lblDetail)

    # Trạng thái chia sẻ giữa luồng cài đặt (Runspace) và luồng UI
    $sync = [hashtable]::Synchronized(@{
        StepText   = "Đang kết nối GitHub Release..."
        DetailText = "Đang lấy danh sách tệp cài đặt..."
        Progress   = 0
        Maximum    = 100
        Done       = $false
        Success    = $false
        ErrorMsg   = ""
        CancelReq  = $false
    })

    # ═══════════════════════════════════════════════════════
    #  LUỒNG CÀI ĐẶT NỀN (CHẠY TOÀN BỘ LOGIC CỦA FORM1.CS)
    # ═══════════════════════════════════════════════════════

    $workerScript = {
        param($sync)

        $ErrorActionPreference = 'Stop'

        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        } catch {}

        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        Add-Type -AssemblyName System.Net.Http
        Add-Type -AssemblyName System.Windows.Forms

        $RELEASE_API_URL = "https://api.github.com/repos/PhuongOS/LiveVocalSetup_CB_16/releases/tags/v1.0.0"
        $RELEASE_DOWNLOAD_BASE_URL = "https://github.com/PhuongOS/LiveVocalSetup_CB_16/releases/download/v1.0.0/"

        function Set-StepStatus([string]$step, [string]$detail = $null) {
            $sync.StepText = $step
            if ($null -ne $detail) {
                $sync.DetailText = $detail
            }
        }

        function Set-ProgressValue([int]$val, [int]$max = -1) {
            if ($max -gt 0) { $sync.Maximum = $max }
            $clamped = [Math]::Max(0, [Math]::Min($sync.Maximum, $val))
            $sync.Progress = $clamped
        }

        function Step-Increment() {
            if ($sync.Progress -lt $sync.Maximum) {
                $sync.Progress = [int]$sync.Progress + 1
            }
        }

        function Test-Cancelled() {
            if ($sync.CancelReq) {
                throw "Người dùng đã hủy quá trình cài đặt."
            }
        }

        function Get-SysFolder() {
            if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
                return [System.IO.Path]::Combine([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows), "sysnative")
            }
            return [Environment]::SystemDirectory
        }

        function Run-ElevatedBat([string]$batPath) {
            try {
                $sysFolder = Get-SysFolder
                $p = New-Object System.Diagnostics.Process
                $p.StartInfo.FileName = [System.IO.Path]::Combine($sysFolder, "cmd.exe")
                $p.StartInfo.Arguments = "/c `"`"$batPath`" < nul`""
                $p.StartInfo.WorkingDirectory = [System.IO.Path]::GetDirectoryName($batPath)
                $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                $p.StartInfo.CreateNoWindow = $true
                $p.StartInfo.UseShellExecute = $true
                $p.StartInfo.Verb = "runas"
                [void]$p.Start()
                [void]$p.WaitForExit(30000)
            } catch {}
        }

        # Không đặt tên tham số là $args: biến có sẵn của PowerShell, giá trị truyền vào sẽ bị rỗng
        function Run-ElevatedExe([string]$exePath, [string]$arguments) {
            try {
                $p = New-Object System.Diagnostics.Process
                $p.StartInfo.FileName = $exePath
                $p.StartInfo.Arguments = $arguments
                $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                $p.StartInfo.CreateNoWindow = $true
                $p.StartInfo.UseShellExecute = $true
                $p.StartInfo.Verb = "runas"
                [void]$p.Start()
                $p.WaitForExit()
            } catch {}
        }

        function Detect-DriverSilentArgs([string]$exePath) {
            try {
                $fs = New-Object System.IO.FileStream($exePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try {
                    $chunk = [int][Math]::Min(2 * 1024 * 1024, $fs.Length)
                    $buf = New-Object byte[] $chunk
                    $read = $fs.Read($buf, 0, $chunk)
                    $head = [System.Text.Encoding]::ASCII.GetString($buf, 0, $read)

                    $tail = ""
                    if ($fs.Length -gt $chunk) {
                        [void]$fs.Seek([Math]::Max(0, $fs.Length - $chunk), [System.IO.SeekOrigin]::Begin)
                        $readTail = $fs.Read($buf, 0, $chunk)
                        $tail = [System.Text.Encoding]::ASCII.GetString($buf, 0, $readTail)
                    }
                    $stub = if ($head.Length -gt 524288) { $head.Substring(0, 524288) } else { $head }
                    if ($stub.IndexOf("Nullsoft", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/S"
                    }
                    if ($stub.IndexOf("Inno Setup", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-"
                    }

                    $sample = $head + $tail

                    if ($sample.IndexOf("Nullsoft", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/S"
                    }
                    if ($sample.IndexOf("Inno Setup", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-"
                    }
                    if ($sample.IndexOf("WixBundle", [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $sample.IndexOf(".wixburn", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/install /quiet /norestart"
                    }
                    if ($sample.IndexOf("InstallShield", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return "/s /v`"/qn REBOOT=ReallySuppress`""
                    }
                } finally {
                    $fs.Dispose()
                }
            } catch {}
            return "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
        }

        function Run-SilentInstall([string]$exePath, [string]$arguments) {
            try {
                if ($arguments -eq "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S") {
                    $detected = Detect-DriverSilentArgs $exePath
                    if (-not [string]::IsNullOrEmpty($detected)) { $arguments = $detected }
                }
                $p = New-Object System.Diagnostics.Process
                $p.StartInfo.FileName = $exePath
                $p.StartInfo.Arguments = $arguments
                $p.StartInfo.UseShellExecute = $true
                $p.StartInfo.Verb = "runas"
                $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
                [void]$p.Start()
                [void]$p.WaitForExit(600000)
            } catch {}
        }

        function Find-UnrarExe() {
            $candidates = @(
                "C:\Program Files\WinRAR\UnRAR.exe",
                "C:\Program Files\WinRAR\Rar.exe",
                "C:\Program Files\WinRAR\WinRAR.exe",
                "C:\Program Files (x86)\WinRAR\UnRAR.exe",
                "C:\Program Files (x86)\WinRAR\Rar.exe"
            )
            foreach ($c in $candidates) {
                if ([System.IO.File]::Exists($c)) { return $c }
            }
            return ""
        }

        # ZipFile.ExtractToDirectory(zip, dir, $true) chỉ có trên .NET Core; PowerShell 5.1 (.NET Framework) phải giải nén từng mục
        function Expand-ZipOverwrite([string]$zipPath, [string]$destDir) {
            $root = [System.IO.Path]::GetFullPath($destDir).TrimEnd('\') + '\'
            [void][System.IO.Directory]::CreateDirectory($root)
            $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
            try {
                foreach ($entry in $archive.Entries) {
                    $path = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $entry.FullName))
                    if (-not $path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
                        throw "Tệp nén có mục trỏ ra ngoài thư mục đích: $($entry.FullName)"
                    }
                    if ($entry.FullName.EndsWith("/") -or $entry.FullName.EndsWith("\")) {
                        [void][System.IO.Directory]::CreateDirectory($path)
                        continue
                    }
                    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($path))
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path, $true)
                }
            } finally {
                $archive.Dispose()
            }
        }

        function Extract-Package([string]$archivePath, [string]$destDir) {
            if (-not [System.IO.File]::Exists($archivePath)) { return }
            [void][System.IO.Directory]::CreateDirectory($destDir)

            $isRar = $false
            try {
                $header = New-Object byte[] 7
                $fs = New-Object System.IO.FileStream($archivePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try {
                    $r = $fs.Read($header, 0, $header.Length)
                    if ($r -ge 4 -and $header[0] -eq 0x52 -and $header[1] -eq 0x61 -and $header[2] -eq 0x72 -and $header[3] -eq 0x21) {
                        $isRar = $true
                    }
                } finally {
                    $fs.Dispose()
                }
            } catch {}

            $unrarExe = Find-UnrarExe

            if ($isRar) {
                if (-not [string]::IsNullOrEmpty($unrarExe) -and [System.IO.File]::Exists($unrarExe)) {
                    try {
                        $p = New-Object System.Diagnostics.Process
                        $args = if ($unrarExe.EndsWith("WinRAR.exe", [StringComparison]::OrdinalIgnoreCase)) {
                            "x -ibck -y `"$archivePath`" `"$destDir\`""
                        } else {
                            "x -y -idq `"$archivePath`" `"$destDir\`""
                        }
                        $p.StartInfo = New-Object System.Diagnostics.ProcessStartInfo
                        $p.StartInfo.FileName = $unrarExe
                        $p.StartInfo.Arguments = $args
                        $p.StartInfo.CreateNoWindow = $true
                        $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                        [void]$p.Start()
                        [void]$p.WaitForExit(300000)
                        if ([System.IO.Directory]::GetFileSystemEntries($destDir).Length -gt 0) { return }
                    } catch {}
                }
                return
            }

            # 1. Thử ZipFile chuẩn
            try {
                Expand-ZipOverwrite $archivePath $destDir
                if ([System.IO.Directory]::GetFileSystemEntries($destDir).Length -gt 0) { return }
            } catch {}

            # 2. Fallback UnRAR nếu có
            if (-not [string]::IsNullOrEmpty($unrarExe) -and [System.IO.File]::Exists($unrarExe)) {
                try {
                    $p = New-Object System.Diagnostics.Process
                    $p.StartInfo = New-Object System.Diagnostics.ProcessStartInfo
                    $p.StartInfo.FileName = $unrarExe
                    $p.StartInfo.Arguments = "x -y -idq `"$archivePath`" `"$destDir\`""
                    $p.StartInfo.CreateNoWindow = $true
                    $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                    [void]$p.Start()
                    [void]$p.WaitForExit(300000)
                    if ([System.IO.Directory]::GetFileSystemEntries($destDir).Length -gt 0) { return }
                } catch {}
            }

            # 3. Fallback tar.exe
            try {
                $p = New-Object System.Diagnostics.Process
                $p.StartInfo = New-Object System.Diagnostics.ProcessStartInfo
                $p.StartInfo.FileName = "tar.exe"
                $p.StartInfo.Arguments = "-xf `"$archivePath`" -C `"$destDir`""
                $p.StartInfo.CreateNoWindow = $true
                $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                [void]$p.Start()
                [void]$p.WaitForExit(180000)
            } catch {}
        }

        function Robust-Extract([string]$zipFile, [string]$destDir) {
            if (-not [System.IO.File]::Exists($zipFile)) { return }
            if (-not [System.IO.Directory]::Exists($destDir)) { [void][System.IO.Directory]::CreateDirectory($destDir) }

            try {
                $archive = [System.IO.Compression.ZipFile]::OpenRead($zipFile)
                try {
                    $isNested = $false
                    $expectedNestedFolder = [System.IO.Path]::GetFileName($destDir) + "/"
                    $hasNestedFolder = $false
                    $hasFilesOutside = $false

                    foreach ($entry in $archive.Entries) {
                        if ($entry.FullName.StartsWith($expectedNestedFolder, [StringComparison]::OrdinalIgnoreCase)) {
                            $hasNestedFolder = $true
                        } elseif (-not $entry.FullName.StartsWith("__MACOSX") -and -not $entry.FullName.EndsWith(".DS_Store")) {
                            $hasFilesOutside = $true
                        }
                    }

                    if ($hasNestedFolder -and -not $hasFilesOutside) { $isNested = $true }

                    foreach ($entry in $archive.Entries) {
                        if ($entry.FullName.StartsWith("__MACOSX")) { continue }
                        $fullName = $entry.FullName
                        if ($isNested) {
                            if ($fullName.Length -le $expectedNestedFolder.Length) { continue }
                            $fullName = $fullName.Substring($expectedNestedFolder.Length)
                        }
                        $path = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($destDir, $fullName))
                        if ($entry.FullName.EndsWith("/")) {
                            [void][System.IO.Directory]::CreateDirectory($path)
                        } else {
                            [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($path))
                            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path, $true)
                        }
                    }
                } finally {
                    $archive.Dispose()
                }
            } catch {
                Extract-Package $zipFile $destDir
            }
        }

        function Remove-ReparsePointIfExists([string]$path) {
            try {
                $di = New-Object System.IO.DirectoryInfo($path)
                if ([int]$di.Attributes -ne -1 -and (($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
                    if (($di.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
                        try { [System.IO.Directory]::Delete($path, $false) } catch {}
                    } else {
                        try { [System.IO.File]::Delete($path) } catch {}
                    }
                }
            } catch {}
        }

        function Copy-DirectoryRecursive([string]$sourceDir, [string]$destDir) {
            Remove-ReparsePointIfExists $destDir
            if (-not [System.IO.Directory]::Exists($destDir)) { [void][System.IO.Directory]::CreateDirectory($destDir) }

            foreach ($file in [System.IO.Directory]::GetFiles($sourceDir)) {
                $destFile = [System.IO.Path]::Combine($destDir, [System.IO.Path]::GetFileName($file))
                try {
                    Remove-ReparsePointIfExists $destFile
                    if ([System.IO.File]::Exists($destFile)) {
                        $attr = [System.IO.File]::GetAttributes($destFile)
                        if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                            [System.IO.File]::SetAttributes($destFile, $attr -band (-bnot [System.IO.FileAttributes]::ReadOnly))
                        }
                    }
                    [System.IO.File]::Copy($file, $destFile, $true)
                } catch {}
            }

            foreach ($dir in [System.IO.Directory]::GetDirectories($sourceDir)) {
                Copy-DirectoryRecursive $dir ([System.IO.Path]::Combine($destDir, [System.IO.Path]::GetFileName($dir)))
            }
        }

        function Copy-OrExtract([string]$sourcePath, [string]$destDir) {
            if ([System.IO.Directory]::Exists($sourcePath)) {
                Copy-DirectoryRecursive $sourcePath $destDir
            } elseif ([System.IO.File]::Exists($sourcePath + ".zip")) {
                Robust-Extract ($sourcePath + ".zip") $destDir
            } elseif ([System.IO.File]::Exists($sourcePath + ".rar")) {
                Extract-Package ($sourcePath + ".rar") $destDir
            }
        }

        function Resolve-PackageDirectory([string]$extractDir) {
            if (-not [System.IO.Directory]::Exists($extractDir)) { return $extractDir }

            if ([System.IO.Directory]::GetFiles($extractDir, "*Setup New*", [System.IO.SearchOption]::TopDirectoryOnly).Length -gt 0 -or
                [System.IO.Directory]::GetFiles($extractDir, "*MediaBay*", [System.IO.SearchOption]::TopDirectoryOnly).Length -gt 0 -or
                [System.IO.Directory]::GetFiles($extractDir, "*Cubase*", [System.IO.SearchOption]::TopDirectoryOnly).Length -gt 0 -or
                [System.IO.Directory]::GetFiles($extractDir, "*.iso", [System.IO.SearchOption]::TopDirectoryOnly).Length -gt 0 -or
                [System.IO.Directory]::GetFiles($extractDir, "*.msi", [System.IO.SearchOption]::TopDirectoryOnly).Length -gt 0) {
                return $extractDir
            }

            $subDirs = [System.IO.Directory]::GetDirectories($extractDir)
            if ($subDirs.Length -eq 1 -and [System.IO.Directory]::GetFiles($extractDir).Length -eq 0) {
                return $subDirs[0]
            }
            foreach ($d in $subDirs) {
                if ([System.IO.Directory]::GetFiles($d, "*MediaBay*", [System.IO.SearchOption]::AllDirectories).Length -gt 0 -or
                    [System.IO.Directory]::GetFiles($d, "*Setup New*", [System.IO.SearchOption]::AllDirectories).Length -gt 0 -or
                    [System.IO.Directory]::GetFiles($d, "*Cubase*", [System.IO.SearchOption]::AllDirectories).Length -gt 0 -or
                    [System.IO.Directory]::GetFiles($d, "*.iso", [System.IO.SearchOption]::AllDirectories).Length -gt 0 -or
                    [System.IO.Directory]::GetFiles($d, "*.msi", [System.IO.SearchOption]::AllDirectories).Length -gt 0 -or
                    [System.IO.Directory]::GetFiles($d, "1.MediaBay.exe", [System.IO.SearchOption]::AllDirectories).Length -gt 0) {
                    return $d
                }
            }
            return $extractDir
        }

        function Run-MatchingInstaller([string]$dir, [string]$keyword, [string]$exclude = $null) {
            if (-not [System.IO.Directory]::Exists($dir)) { return }
            try {
                $files = [System.IO.Directory]::GetFiles($dir, "*.exe", [System.IO.SearchOption]::AllDirectories)
                $target = $null
                $kwClean = $keyword.Replace(" ", "").Replace(".", "").Replace("_", "").Replace("-", "").ToLower()
                $exClean = if ($null -ne $exclude) { $exclude.Replace(" ", "").Replace(".", "").Replace("_", "").Replace("-", "").ToLower() } else { $null }

                foreach ($f in $files) {
                    $name = [System.IO.Path]::GetFileNameWithoutExtension($f).ToLower()
                    $nameClean = $name.Replace(" ", "").Replace(".", "").Replace("_", "").Replace("-", "")

                    if ($nameClean.Contains($kwClean) -or $name.Contains($keyword.ToLower())) {
                        if ($null -ne $exClean -and ($nameClean.Contains($exClean) -or $name.Contains($exclude.ToLower()))) {
                            continue
                        }
                        $target = $f
                        break
                    }
                }

                if ($null -ne $target -and [System.IO.File]::Exists($target)) {
                    Run-SilentInstall $target "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
                }
            } catch {}
        }

        function Run-StepInstaller([string]$dir, [string]$exactFileName, [string]$fallbackKeyword, [string]$exclude = $null) {
            if (-not [System.IO.Directory]::Exists($dir)) { return }
            try {
                # 1. Ưu tiên file .msi cùng tên (cài đặt hoàn toàn im lặng qua msiexec /qn)
                $msiFileName = [System.IO.Path]::ChangeExtension($exactFileName, ".msi")
                $msiPath = [System.IO.Path]::Combine($dir, $msiFileName)
                if (-not [System.IO.File]::Exists($msiPath)) {
                    $foundMsi = [System.IO.Directory]::GetFiles($dir, $msiFileName, [System.IO.SearchOption]::AllDirectories)
                    if ($foundMsi.Length -gt 0) { $msiPath = $foundMsi[0] } else { $msiPath = "" }
                }
                if (-not [string]::IsNullOrEmpty($msiPath) -and [System.IO.File]::Exists($msiPath)) {
                    Run-MsiInstall $msiPath
                    return
                }

                # 2. Fallback file .exe gốc
                $exactPath = [System.IO.Path]::Combine($dir, $exactFileName)
                if (-not [System.IO.File]::Exists($exactPath)) {
                    $found = [System.IO.Directory]::GetFiles($dir, $exactFileName, [System.IO.SearchOption]::AllDirectories)
                    if ($found.Length -gt 0) { $exactPath = $found[0] } else { $exactPath = "" }
                }

                if (-not [string]::IsNullOrEmpty($exactPath) -and [System.IO.File]::Exists($exactPath)) {
                    Run-SilentInstall $exactPath "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
                    return
                }
            } catch {}

            Run-MatchingInstaller $dir $fallbackKeyword $exclude
        }

        function Run-MsiInstall([string]$msiPath) {
            try {
                $p = New-Object System.Diagnostics.Process
                $p.StartInfo.FileName = "msiexec.exe"
                $p.StartInfo.Arguments = "/i `"$msiPath`" /qn /norestart"
                $p.StartInfo.WorkingDirectory = [System.IO.Path]::GetDirectoryName($msiPath)
                $p.StartInfo.CreateNoWindow = $true
                $p.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                $p.StartInfo.UseShellExecute = $true
                $p.StartInfo.Verb = "runas"
                [void]$p.Start()
                $p.WaitForExit()
                Start-Sleep -Seconds 2
            } catch {}
        }

        function Install-CubaseIso([string]$isoPath) {
            $fullPath = [System.IO.Path]::GetFullPath($isoPath)
            $letter = ""

            try {
                $img = Get-DiskImage -ImagePath $fullPath -ErrorAction SilentlyContinue
                if (-not $img -or -not $img.Attached) {
                    Mount-DiskImage -ImagePath $fullPath -ErrorAction SilentlyContinue | Out-Null
                }
                for ($i = 0; $i -lt 10; $i++) {
                    $vol = Get-DiskImage -ImagePath $fullPath -ErrorAction SilentlyContinue | Get-Volume -ErrorAction SilentlyContinue
                    if ($vol -and $vol.DriveLetter) {
                        $letter = [string]$vol.DriveLetter
                        break
                    }
                    Start-Sleep -Milliseconds 500
                }

                if ([string]::IsNullOrEmpty($letter)) {
                    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
                        if ($drive.DriveType -eq [System.IO.DriveType]::CDRom -and $drive.IsReady) {
                            if ([System.IO.File]::Exists([System.IO.Path]::Combine($drive.RootDirectory.FullName, "Cubase16.msi")) -or
                                [System.IO.Directory]::GetFiles($drive.RootDirectory.FullName, "*cubase*.msi", [System.IO.SearchOption]::AllDirectories).Length -gt 0) {
                                $letter = $drive.Name.Substring(0, 1)
                                break
                            }
                        }
                    }
                }

                if (-not [string]::IsNullOrEmpty($letter)) {
                    $driveRoot = "$letter`:\"
                    $msiFiles = [System.IO.Directory]::GetFiles($driveRoot, "*.msi", [System.IO.SearchOption]::AllDirectories)
                    $cubaseMsi = ($msiFiles | Where-Object { [System.IO.Path]::GetFileName($_).IndexOf("cubase", [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
                    if (-not $cubaseMsi) { $cubaseMsi = ($msiFiles | Select-Object -First 1) }

                    if ($cubaseMsi) {
                        Run-MsiInstall $cubaseMsi
                    } else {
                        $exeFiles = [System.IO.Directory]::GetFiles($driveRoot, "*.exe", [System.IO.SearchOption]::AllDirectories)
                        $cubaseExe = ($exeFiles | Where-Object { [System.IO.Path]::GetFileName($_).IndexOf("cubase", [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
                        if (-not $cubaseExe) {
                            $cubaseExe = ($exeFiles | Where-Object { [System.IO.Path]::GetFileName($_).IndexOf("setup", [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
                        }
                        if ($cubaseExe) {
                            Run-SilentInstall $cubaseExe "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
                        }
                    }
                }
            } catch {} finally {
                try { Dismount-DiskImage -ImagePath $fullPath -ErrorAction SilentlyContinue | Out-Null } catch {}
            }
        }

        function Install-CubaseApp([string]$searchDir) {
            if (-not [System.IO.Directory]::Exists($searchDir)) { return }

            $msiFiles = [System.IO.Directory]::GetFiles($searchDir, "*.msi", [System.IO.SearchOption]::AllDirectories)
            $cubaseMsi = ($msiFiles | Where-Object { [System.IO.Path]::GetFileName($_).Equals("5.App.msi", [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1)
            if (-not $cubaseMsi) {
                $cubaseMsi = ($msiFiles | Where-Object { [System.IO.Path]::GetFileName($_).IndexOf("cubase", [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
            }
            if (-not $cubaseMsi) { $cubaseMsi = ($msiFiles | Select-Object -First 1) }

            if ($cubaseMsi) {
                Run-MsiInstall $cubaseMsi
                return
            }

            $isoFiles = [System.IO.Directory]::GetFiles($searchDir, "*.iso", [System.IO.SearchOption]::AllDirectories)
            $cubaseIso = ($isoFiles | Where-Object { [System.IO.Path]::GetFileName($_).IndexOf("cubase", [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
            if (-not $cubaseIso) { $cubaseIso = ($isoFiles | Select-Object -First 1) }

            if ($cubaseIso) {
                Install-CubaseIso $cubaseIso
                return
            }

            $exeFiles = [System.IO.Directory]::GetFiles($searchDir, "*.exe", [System.IO.SearchOption]::AllDirectories)
            $cubaseExe = ($exeFiles | Where-Object {
                $n = [System.IO.Path]::GetFileName($_).ToLower()
                $n.Contains("cubase") -and -not $n.Contains("unlocker") -and -not $n.Contains("activation")
            } | Select-Object -First 1)
            if ($cubaseExe) {
                Run-SilentInstall $cubaseExe "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
            }
        }

        function Test-R2RSystemInstalled([Version]$minVersion) {
            try {
                $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\R2R System_is1")
                if ($null -ne $key) {
                    try {
                        $verStr = $key.GetValue("DisplayVersion")
                        if ($verStr) {
                            $parsed = $null
                            if ([Version]::TryParse($verStr.ToString(), [ref]$parsed)) {
                                return ($parsed -ge $minVersion)
                            }
                        }
                        if ([System.IO.File]::Exists("C:\Program Files\TEAM R2R\R2R System\WitchWand.exe")) { return $true }
                    } finally {
                        $key.Dispose()
                    }
                }
            } catch {}
            return $false
        }

        function Install-BlackFolder([string]$currentDir, [string]$desktop) {
            $blackDir = [System.IO.Path]::Combine($currentDir, "BLACK")
            if (-not [System.IO.Directory]::Exists($blackDir)) {
                $found = [System.IO.Directory]::GetDirectories($currentDir, "BLACK", [System.IO.SearchOption]::AllDirectories)
                $blackDir = if ($found.Length -gt 0) { $found[0] } else { "" }
            }

            if ([string]::IsNullOrEmpty($blackDir) -or -not [System.IO.Directory]::Exists($blackDir)) {
                $blackZip = ([System.IO.Directory]::GetFiles($currentDir, "BLACK.zip", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                if (-not $blackZip) {
                    $blackZip = ([System.IO.Directory]::GetFiles($currentDir, "BLACK.rar", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ($blackZip -and [System.IO.File]::Exists($blackZip)) {
                    $blackDir = [System.IO.Path]::Combine($currentDir, "BLACK_Ext")
                    if ([System.IO.Directory]::Exists($blackDir)) { [System.IO.Directory]::Delete($blackDir, $true) }
                    [void][System.IO.Directory]::CreateDirectory($blackDir)
                    Extract-Package $blackZip $blackDir
                }
            }

            if ([string]::IsNullOrEmpty($blackDir) -or -not [System.IO.Directory]::Exists($blackDir)) { return }

            try {
                $srcRoaming = [System.IO.Path]::Combine($blackDir, "AppData", "Roaming", "Black Rooster Audio")
                if ([System.IO.Directory]::Exists($srcRoaming)) {
                    $destRoaming = [System.IO.Path]::Combine([Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData), "Black Rooster Audio")
                    Copy-DirectoryRecursive $srcRoaming $destRoaming
                }
            } catch {}

            try {
                $srcProgFiles = [System.IO.Path]::Combine($blackDir, "Program Files", "Black Rooster Audio")
                if ([System.IO.Directory]::Exists($srcProgFiles)) {
                    Copy-DirectoryRecursive $srcProgFiles "C:\Program Files\Black Rooster Audio"
                }
            } catch {}

            try {
                $srcVst3 = [System.IO.Path]::Combine($blackDir, "Program Files", "Common Files", "VST3", "Black Rooster Audio")
                if ([System.IO.Directory]::Exists($srcVst3)) {
                    Copy-DirectoryRecursive $srcVst3 "C:\Program Files\Common Files\VST3\Black Rooster Audio"
                }
            } catch {}

            try {
                $srcProgData = [System.IO.Path]::Combine($blackDir, "ProgramData", "VST3 Presets")
                if ([System.IO.Directory]::Exists($srcProgData)) {
                    Copy-DirectoryRecursive $srcProgData "C:\ProgramData\VST3 Presets"
                }
            } catch {}

            try {
                $wmBlack = ([System.IO.Directory]::GetFiles($blackDir, "*", [System.IO.SearchOption]::TopDirectoryOnly) | Where-Object {
                    [System.IO.Path]::GetFileNameWithoutExtension($_).Equals("BLACK", [StringComparison]::OrdinalIgnoreCase)
                } | Select-Object -First 1)
                if (-not $wmBlack) {
                    $wmBlack = ([System.IO.Directory]::GetFiles($blackDir, "*", [System.IO.SearchOption]::AllDirectories) | Where-Object {
                        $ext = [System.IO.Path]::GetExtension($_).ToLower()
                        [System.IO.Path]::GetFileNameWithoutExtension($_).Equals("BLACK", [StringComparison]::OrdinalIgnoreCase) -and
                        $ext -ne ".exe" -and $ext -ne ".cmd" -and $ext -ne ".bat" -and $ext -ne ".zip" -and $ext -ne ".rar"
                    } | Select-Object -First 1)
                }
                if ($wmBlack -and [System.IO.File]::Exists($wmBlack)) {
                    $destWm = [System.IO.Path]::Combine($desktop, [System.IO.Path]::GetFileName($wmBlack))
                    Remove-ReparsePointIfExists $destWm
                    [System.IO.File]::Copy($wmBlack, $destWm, $true)
                }
            } catch {}
        }

        function Install-BTFolder([string]$currentDir, [string]$desktop) {
            try {
                $btDir = [System.IO.Path]::Combine($currentDir, "BT")
                if (-not [System.IO.Directory]::Exists($btDir)) {
                    $btDir = ([System.IO.Directory]::GetDirectories($currentDir, "BT", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ([string]::IsNullOrEmpty($btDir) -or -not [System.IO.Directory]::Exists($btDir)) {
                    $btZip = ([System.IO.Directory]::GetFiles($currentDir, "BT.zip", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                    if (-not $btZip) {
                        $btZip = ([System.IO.Directory]::GetFiles($currentDir, "BT.rar", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                    }
                    if ($btZip -and [System.IO.File]::Exists($btZip)) {
                        $btDir = [System.IO.Path]::Combine($currentDir, "BT_Ext")
                        if ([System.IO.Directory]::Exists($btDir)) { [System.IO.Directory]::Delete($btDir, $true) }
                        [void][System.IO.Directory]::CreateDirectory($btDir)
                        Extract-Package $btZip $btDir
                    }
                }

                if ([string]::IsNullOrEmpty($btDir) -or -not [System.IO.Directory]::Exists($btDir)) { return }

                $srcVst3 = [System.IO.Path]::Combine($btDir, "BT Equalizer PEQ5B v4.vst3")
                if (-not [System.IO.Directory]::Exists($srcVst3)) {
                    $srcVst3 = ([System.IO.Directory]::GetDirectories($btDir, "*BT Equalizer PEQ5B v4.vst3*", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ($srcVst3 -and [System.IO.Directory]::Exists($srcVst3)) {
                    $destVst3 = [System.IO.Path]::Combine("C:\Program Files\Common Files\VST3", [System.IO.Path]::GetFileName($srcVst3))
                    Copy-DirectoryRecursive $srcVst3 $destVst3
                }

                if (-not (Test-R2RSystemInstalled ([Version]"1.5.2"))) {
                    $bt1Exe = ([System.IO.Directory]::GetFiles($btDir, "*.exe", [System.IO.SearchOption]::AllDirectories) | Where-Object {
                        [System.IO.Path]::GetFileNameWithoutExtension($_).Replace(" ", "").Equals("BT1", [StringComparison]::OrdinalIgnoreCase)
                    } | Select-Object -First 1)
                    if ($bt1Exe -and [System.IO.File]::Exists($bt1Exe)) {
                        Run-SilentInstall $bt1Exe "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-"
                    }
                }

                $wmBt = ([System.IO.Directory]::GetFiles($btDir, "*", [System.IO.SearchOption]::TopDirectoryOnly) | Where-Object {
                    [System.IO.Path]::GetFileNameWithoutExtension($_).Equals("BT", [StringComparison]::OrdinalIgnoreCase)
                } | Select-Object -First 1)
                if (-not $wmBt) {
                    $wmBt = ([System.IO.Directory]::GetFiles($btDir, "*", [System.IO.SearchOption]::AllDirectories) | Where-Object {
                        $ext = [System.IO.Path]::GetExtension($_).ToLower()
                        [System.IO.Path]::GetFileNameWithoutExtension($_).Equals("BT", [StringComparison]::OrdinalIgnoreCase) -and
                        $ext -ne ".exe" -and $ext -ne ".cmd" -and $ext -ne ".bat" -and $ext -ne ".zip" -and $ext -ne ".rar"
                    } | Select-Object -First 1)
                }
                if ($wmBt -and [System.IO.File]::Exists($wmBt)) {
                    [System.IO.File]::Copy($wmBt, [System.IO.Path]::Combine($desktop, [System.IO.Path]::GetFileName($wmBt)), $true)
                }
            } catch {}
        }

        function New-ShortcutFile([string]$shortcutPath, [string]$targetPath) {
            try {
                $shell = New-Object -ComObject WScript.Shell
                $shortcut = $shell.CreateShortcut($shortcutPath)
                $shortcut.TargetPath = $targetPath
                $shortcut.WorkingDirectory = [System.IO.Path]::GetDirectoryName($targetPath)
                $shortcut.IconLocation = "$targetPath,0"
                $shortcut.Save()
            } catch {}
        }

        function Test-BraveInstalled() {
            try {
                $local = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
                $pf    = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
                $pfx86 = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
                foreach ($p in @(
                    [System.IO.Path]::Combine($pf, "BraveSoftware\Brave-Browser\Application\brave.exe"),
                    [System.IO.Path]::Combine($pfx86, "BraveSoftware\Brave-Browser\Application\brave.exe"),
                    [System.IO.Path]::Combine($local, "BraveSoftware\Brave-Browser\Application\brave.exe")
                )) {
                    if ([System.IO.File]::Exists($p)) { return $true }
                }
            } catch {}
            return $false
        }

        function Stop-LockingProcesses() {
            foreach ($procName in @("WavesLocalServer", "WavesSysSvc", "Cubase13", "Cubase", "WavesCentral")) {
                try {
                    foreach ($proc in [System.Diagnostics.Process]::GetProcessesByName($procName)) {
                        $proc.Kill()
                        [void]$proc.WaitForExit(2000)
                    }
                } catch {}
            }
        }

        function Get-ReleaseAssets([System.Net.Http.HttpClient]$client) {
            $list = New-Object System.Collections.Generic.List[hashtable]
            try {
                $resp = Invoke-RestMethod -Uri $RELEASE_API_URL -Headers @{ "User-Agent" = "LPStudioInstaller/1.0" } -TimeoutSec 15
                if ($resp -and $resp.assets) {
                    foreach ($item in $resp.assets) {
                        if ($item.name -and $item.browser_download_url) {
                            $list.Add(@{
                                Name = [string]$item.name
                                Url  = [string]$item.browser_download_url
                                Size = [long]$item.size
                            })
                        }
                    }
                }
            } catch {}

            if ($list.Count -gt 0) { return $list }

            $fallback = @(
                @{ Name = "1.Setup.New.exe";   Size = 2414055L },
                @{ Name = "2.Setup.New.2.exe"; Size = 26151822L },
                @{ Name = "3.Step.exe";        Size = 10821424L },
                @{ Name = "4.Step.exe";        Size = 48399813L },
                @{ Name = "5.App.msi";         Size = 2502656L },
                @{ Name = "6.Step.exe";        Size = 31128039L },
                @{ Name = "7.Step.exe";        Size = 3927191L },
                @{ Name = "Appdata.zip";       Size = 2272781L },
                @{ Name = "CFiles64.zip";      Size = 142925L },
                @{ Name = "CommApp.zip";       Size = 471L },
                @{ Name = "Content.zip";       Size = 135585444L },
                @{ Name = "Fonts.zip";         Size = 34916318L },
                @{ Name = "PFiles64.zip";      Size = 713110135L }
            )
            foreach ($f in $fallback) {
                $list.Add(@{
                    Name = $f.Name
                    Url  = $RELEASE_DOWNLOAD_BASE_URL + [Uri]::EscapeDataString($f.Name)
                    Size = $f.Size
                })
            }
            return $list
        }

        function Download-AndExtractRelease([string]$destDir) {
            if ([System.IO.Directory]::Exists($destDir)) { [System.IO.Directory]::Delete($destDir, $true) }
            [void][System.IO.Directory]::CreateDirectory($destDir)

            $handler = New-Object System.Net.Http.HttpClientHandler
            $handler.AllowAutoRedirect = $true
            $client = New-Object System.Net.Http.HttpClient($handler)
            $client.Timeout = [TimeSpan]::FromMinutes(30)
            [void]$client.DefaultRequestHeaders.UserAgent.TryParseAdd("LPStudioInstaller/1.0")

            try {
                $assets = Get-ReleaseAssets $client
                if ($assets.Count -eq 0) {
                    throw "Không tìm thấy danh sách tệp trong GitHub Release."
                }

                [long]$totalExpectedBytes = 0
                foreach ($a in $assets) {
                    if ($a.Size -gt 0) { $totalExpectedBytes += $a.Size }
                }
                [long]$totalDownloadedBytes = 0

                Set-ProgressValue 0 100

                for ($i = 0; $i -lt $assets.Count; $i++) {
                    Test-Cancelled
                    $asset = $assets[$i]
                    $localPath = [System.IO.Path]::Combine($destDir, $asset.Name)
                    $stepLabel = "Đang tải ($($i + 1)/$($assets.Count)): $($asset.Name)..."
                    Set-StepStatus $stepLabel "Đang kết nối tới máy chủ tải xuống..."

                    $response = $client.GetAsync($asset.Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
                    try {
                        [void]$response.EnsureSuccessStatusCode()
                        $cl = $response.Content.Headers.ContentLength
                        if ($asset.Size -le 0 -and $null -ne $cl -and $cl -gt 0) {
                            $totalExpectedBytes += [long]$cl
                        }

                        $netStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                        $fileStream = New-Object System.IO.FileStream($localPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 81920, $false)
                        try {
                            $buffer = New-Object byte[] 81920
                            $lastUiUpdate = [Environment]::TickCount
                            while ($true) {
                                Test-Cancelled
                                $bytesRead = $netStream.Read($buffer, 0, $buffer.Length)
                                if ($bytesRead -le 0) { break }
                                $fileStream.Write($buffer, 0, $bytesRead)
                                $totalDownloadedBytes += $bytesRead

                                $now = [Environment]::TickCount
                                if (($now - $lastUiUpdate) -ge 120) {
                                    $lastUiUpdate = $now
                                    if ($totalExpectedBytes -gt 0) {
                                        $pct = [int][Math]::Min(100, [Math]::Floor(($totalDownloadedBytes * 100.0) / $totalExpectedBytes))
                                        $mbDone = [Math]::Round($totalDownloadedBytes / 1MB, 1)
                                        $mbTotal = [Math]::Round($totalExpectedBytes / 1MB, 1)
                                        Set-StepStatus $stepLabel "Đã tải: $mbDone MB / $mbTotal MB"
                                        Set-ProgressValue $pct 100
                                    }
                                }
                            }
                        } finally {
                            $fileStream.Dispose()
                            $netStream.Dispose()
                        }
                    } finally {
                        $response.Dispose()
                    }

                    $fi = New-Object System.IO.FileInfo($localPath)
                    if (-not $fi.Exists -or $fi.Length -eq 0 -or ($null -ne $cl -and $cl -gt 0 -and $fi.Length -ne [long]$cl)) {
                        throw "Tải tệp $($asset.Name) không đầy đủ hoặc bị gián đoạn kết nối."
                    }
                    if ($totalExpectedBytes -gt 0) {
                        $pct = [int][Math]::Min(100, [Math]::Floor(($totalDownloadedBytes * 100.0) / $totalExpectedBytes))
                        Set-ProgressValue $pct 100
                    }
                }

                Set-ProgressValue 100 100

                $archiveFiles = @()
                foreach ($a in $assets) {
                    $p = [System.IO.Path]::Combine($destDir, $a.Name)
                    if ([System.IO.File]::Exists($p) -and ($p.EndsWith(".zip", [StringComparison]::OrdinalIgnoreCase) -or $p.EndsWith(".rar", [StringComparison]::OrdinalIgnoreCase))) {
                        $archiveFiles += $p
                    }
                }

                for ($i = 0; $i -lt $archiveFiles.Count; $i++) {
                    Test-Cancelled
                    $arch = $archiveFiles[$i]
                    $archName = [System.IO.Path]::GetFileName($arch)
                    Set-StepStatus "Đang giải nén ($($i + 1)/$($archiveFiles.Count)): $archName..." "Bung dữ liệu vào thư mục cài đặt tạm..."
                    Extract-Package $arch $destDir
                    try { [System.IO.File]::Delete($arch) } catch {}
                }
            } finally {
                $client.Dispose()
                $handler.Dispose()
            }
        }

        try {
            $tempDir = [System.IO.Path]::GetTempPath()
            $extractWorkingDir = [System.IO.Path]::Combine($tempDir, "LPS_CloudExtract")

            # 1. TẢI VÀ GIẢI NÉN TOÀN BỘ ASSET TỪ GITHUB RELEASE
            Download-AndExtractRelease $extractWorkingDir
            Test-Cancelled

            $currentDir = Resolve-PackageDirectory $extractWorkingDir

            # 2. CÀI ĐẶT PHẦN MỀM CƠ BẢN
            $desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)
            $localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)

            $totalSteps = 30
            Set-ProgressValue 0 $totalSteps

            # 2.0 VC-redist
            $vcRedist = [System.IO.Path]::Combine($currentDir, "VC-redist-x64.exe")
            if ([System.IO.File]::Exists($vcRedist)) {
                Set-StepStatus "Đang cài đặt VC++ Runtime..." "Thiết lập thư viện hệ thống..."
                Run-SilentInstall $vcRedist "/install /quiet /norestart"
            }
            Step-Increment

            # 2.1 CÀI ĐẶT CUBASE THEO THỨ TỰ YÊU CẦU:
            Set-StepStatus "Đang cài đặt 1. Setup New..." "Khởi tạo thành phần nền tảng (1/7)..."
            Run-StepInstaller $currentDir "1.Setup.New.exe" "Setup New" "Setup New 2"
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang cài đặt 2. Setup New 2..." "Cài đặt hệ thống bổ trợ (2/7)..."
            Run-StepInstaller $currentDir "2.Setup.New.2.exe" "Setup New 2"
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang cài đặt 3. Step (LibraryManager)..." "Cài đặt trình quản lý thư viện (3/7)..."
            Run-StepInstaller $currentDir "3.Step.exe" "LibraryManager"
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang cài đặt 4. Step (MediaBay)..." "Cài đặt MediaBay (4/7)..."
            Run-StepInstaller $currentDir "4.Step.exe" "MediaBay"
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang cài đặt 5. Cubase 16..." "Cài đặt ứng dụng Cubase chính (5/7)..."
            Install-CubaseApp $currentDir
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang cài đặt 6. Step (Activation Manager)..." "Cài đặt trình quản lý kích hoạt (6/7)..."
            Run-StepInstaller $currentDir "6.Step.exe" "SteinbergActivationManager" "Unlocker"
            Step-Increment; Test-Cancelled

            Set-StepStatus "Đang kích hoạt 7. Step (Unlocker)..." "Hoàn tất kích hoạt Cubase (7/7)..."
            Run-StepInstaller $currentDir "7.Step.exe" "Unlocker"
            Step-Increment; Test-Cancelled

            # 2.2 CÀI ĐẶT CÁC PLUGINS KHÁC (ASIO4ALL mặc định)
            $otherPlugins = @(
                "AARSetup.exe",
                "AntaresAuto-TuneProXv10.1.0CE.exe",
                "ASIO4ALL_2_14_English.exe",
                "ASIOLinkPro24CE.exe",
                "FabFilterTotalBundlev2020.6CE.exe",
                "na-xvox-pro-v1.0.6-bubbix.exe",
                "Nuro.Complete.FX.2025.5.16.TCD.exe",
                "Setup Native Bus Compressor 2 v1.0.0.36.exe",
                "SetupNativeBusCompressor2v1.0.0.36.exe",
                "LP Sound.exe"
            )

            foreach ($fileName in $otherPlugins) {
                Test-Cancelled
                if ($fileName.IndexOf("ASIO4ALL", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $asioTarget = [System.IO.Path]::Combine($currentDir, $fileName)
                    if (-not [System.IO.File]::Exists($asioTarget)) {
                        $matches = [System.IO.Directory]::GetFiles($currentDir, $fileName, [System.IO.SearchOption]::AllDirectories)
                        if ($matches.Length -gt 0) { $asioTarget = $matches[0] }
                    }
                    if ([System.IO.File]::Exists($asioTarget)) {
                        Set-StepStatus "Đang cài đặt ASIO4ALL..." "Cài đặt driver âm thanh mặc định..."
                        Run-SilentInstall $asioTarget "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
                    }
                    Step-Increment
                    continue
                }

                $targetFile = [System.IO.Path]::Combine($currentDir, $fileName)
                if (-not [System.IO.File]::Exists($targetFile)) {
                    $matches = [System.IO.Directory]::GetFiles($currentDir, $fileName, [System.IO.SearchOption]::AllDirectories)
                    if ($matches.Length -gt 0) { $targetFile = $matches[0] }
                }

                if ([System.IO.File]::Exists($targetFile)) {
                    $pluginTitle = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
                    Set-StepStatus "Đang cài đặt $pluginTitle..." "Cài đặt plugin âm thanh..."
                    if ($fileName.Contains("Native Bus Compressor")) {
                        if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "ssl.inf"))) {
                            $args = "/VERYSILENT /SUPPRESSMSGBOXES /LOADINF=`"" + [System.IO.Path]::Combine($currentDir, "ssl.inf") + "`""
                        } else {
                            $args = "/VERYSILENT /SUPPRESSMSGBOXES /COMPONENTS=`"vst3,vst3_64,VST3`""
                        }
                    } else {
                        $args = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /S"
                    }
                    Run-SilentInstall $targetFile $args
                }
                Step-Increment

                if ($fileName.IndexOf("na-xvox", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    Set-StepStatus "Đang cài đặt BLACK..." "Sao chép cấu hình và preset BLACK..."
                    Install-BlackFolder $currentDir $desktop
                    Step-Increment

                    Set-StepStatus "Đang cài đặt BT..." "Sao chép plugin BT Equalizer..."
                    Install-BTFolder $currentDir $desktop
                    Step-Increment
                }
            }

            Set-StepStatus "Đang đồng bộ VSTPlugins & WPAPI..." "Sao chép thư viện VST vào hệ thống..."
            Copy-OrExtract ([System.IO.Path]::Combine($currentDir, "VSTPlugins")) "C:\Program Files\Steinberg\VSTPlugins"

            $zipWPAPI = [System.IO.Path]::Combine($currentDir, "WPAPI.zip")
            if ([System.IO.File]::Exists($zipWPAPI)) {
                $wpapiDestDir = "C:\Program Files (x86)\Common Files\VST3"
                if (-not [System.IO.Directory]::Exists($wpapiDestDir)) { [void][System.IO.Directory]::CreateDirectory($wpapiDestDir) }
                Expand-ZipOverwrite $zipWPAPI $wpapiDestDir
            }
            Step-Increment

            Set-StepStatus "Đang cài đặt AudioBackup..." "Kiểm tra và cài đặt công cụ sao lưu âm thanh..."
            $audioBackupExe = [System.IO.Path]::Combine($currentDir, "AudioBackup_Setup.exe")
            $audioBackupDir = [System.IO.Path]::Combine($currentDir, "AudioBackup_Setup")
            if ([System.IO.File]::Exists($audioBackupExe)) {
                Run-SilentInstall $audioBackupExe "/S"
            } elseif ([System.IO.Directory]::Exists($audioBackupDir)) {
                foreach ($exeFile in [System.IO.Directory]::GetFiles($audioBackupDir, "*.exe", [System.IO.SearchOption]::AllDirectories)) {
                    Run-SilentInstall $exeFile "/S"
                }
            }
            Step-Increment

            # 3. QUY TRÌNH XỬ LÝ WAVES
            Stop-LockingProcesses

            Set-StepStatus "Đang dọn dẹp hệ thống Waves cũ..." "Chạy script làm sạch Waves cũ..."
            $cmdPath = [System.IO.Path]::Combine($currentDir, "XOA WAVE CU.cmd")
            if ([System.IO.File]::Exists($cmdPath)) {
                Run-ElevatedBat $cmdPath
            }
            Step-Increment

            Set-StepStatus "Đang bung dữ liệu Plugins Waves..." "Cài đặt thư mục Waves, VST3 và Waves Audio..."
            Copy-OrExtract ([System.IO.Path]::Combine($currentDir, "Waves")) "C:\Program Files (x86)\Waves"
            Copy-OrExtract ([System.IO.Path]::Combine($currentDir, "VST3")) "C:\Program Files\Common Files\VST3"
            Copy-OrExtract ([System.IO.Path]::Combine($currentDir, "Waves Audio")) "C:\ProgramData\Waves Audio"
            Step-Increment

            $sysFolder = Get-SysFolder
            Set-StepStatus "Đang nạp Registry Waves (64-bit)..." "Cập nhật khóa Registry cho Waves..."
            $regPath = [System.IO.Path]::Combine($currentDir, "reg.reg")
            if (-not [System.IO.File]::Exists($regPath)) { $regPath = [System.IO.Path]::Combine($currentDir, "Waves.reg") }
            if ([System.IO.File]::Exists($regPath)) {
                $regExe = [System.IO.Path]::Combine($sysFolder, "reg.exe")
                Run-ElevatedExe $regExe "import `"$regPath`""
            }
            Step-Increment

            Set-StepStatus "Đang chạy bản quyền Waves (Patch)..." "Áp dụng bản vá Waves..."
            $patchPath = [System.IO.Path]::Combine($currentDir, "Waves Ultimate 2025.3 patch.exe")
            if ([System.IO.File]::Exists($patchPath)) {
                Run-ElevatedExe $patchPath "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART"
            }
            Step-Increment

            Set-StepStatus "Đang cấu hình Waves Local Server..." "Kích hoạt Waves Local Server..."
            $kichHoatBatPath = [System.IO.Path]::Combine($currentDir, "KichHoatWaves.bat")
            if (-not [System.IO.File]::Exists($kichHoatBatPath)) {
                $searchResult = [System.IO.Directory]::GetFiles($extractWorkingDir, "KichHoatWaves.bat", [System.IO.SearchOption]::AllDirectories)
                if ($searchResult.Length -gt 0) { $kichHoatBatPath = $searchResult[0] }
            }
            if ([System.IO.File]::Exists($kichHoatBatPath)) {
                Run-ElevatedBat $kichHoatBatPath
                Start-Sleep -Seconds 4
            }
            Step-Increment

            # 4. CẤU HÌNH THÀNH PHẦN MỞ RỘNG (PROJECT & COMPONENTS)
            Set-StepStatus "Đang cấu hình Project và Components..." "Sao chép Project, APP HÁT và Components..."
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "APP HÁT.exe"))) {
                [System.IO.File]::Copy([System.IO.Path]::Combine($currentDir, "APP HÁT.exe"), [System.IO.Path]::Combine($desktop, "APP HÁT.exe"), $true)
            }

            $zipProj = [System.IO.Path]::Combine($currentDir, "PROJECT 2027.zip")
            if (-not [System.IO.File]::Exists($zipProj)) {
                $zipProj = ([System.IO.Directory]::GetFiles($currentDir, "*project*2027*.*", [System.IO.SearchOption]::AllDirectories) | Where-Object {
                    $_.EndsWith(".zip", [StringComparison]::OrdinalIgnoreCase) -or $_.EndsWith(".rar", [StringComparison]::OrdinalIgnoreCase)
                } | Select-Object -First 1)
            }
            $projFolder = [System.IO.Path]::Combine($desktop, "PROJECT 2027")
            if ($zipProj -and [System.IO.File]::Exists($zipProj)) {
                if (-not [System.IO.Directory]::Exists($projFolder)) { [void][System.IO.Directory]::CreateDirectory($projFolder) }
                Extract-Package $zipProj $projFolder
            } else {
                $srcProjDir = [System.IO.Path]::Combine($currentDir, "PROJECT 2027")
                if (-not [System.IO.Directory]::Exists($srcProjDir)) {
                    $srcProjDir = ([System.IO.Directory]::GetDirectories($currentDir, "*project*2027*", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ($srcProjDir -and [System.IO.Directory]::Exists($srcProjDir)) {
                    Copy-DirectoryRecursive $srcProjDir $projFolder
                }
            }

            foreach ($cubaseVer in @("Cubase 16", "Cubase 13")) {
                $pathComponents = "C:\Program Files\Steinberg\$cubaseVer\Components"
                if (-not [System.IO.Directory]::Exists($pathComponents)) { [void][System.IO.Directory]::CreateDirectory($pathComponents) }

                $brSrc = [System.IO.Path]::Combine($currentDir, "VSTBridgeApp.exe")
                if (-not [System.IO.File]::Exists($brSrc)) {
                    $brSrc = ([System.IO.Directory]::GetFiles($currentDir, "VSTBridgeApp.exe", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ($brSrc -and [System.IO.File]::Exists($brSrc)) {
                    [System.IO.File]::Copy($brSrc, [System.IO.Path]::Combine($pathComponents, "VSTBridgeApp.exe"), $true)
                }

                $dlSrc = [System.IO.Path]::Combine($currentDir, "VSTPlugManager.dll")
                if (-not [System.IO.File]::Exists($dlSrc)) {
                    $dlSrc = ([System.IO.Directory]::GetFiles($currentDir, "VSTPlugManager.dll", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
                if ($dlSrc -and [System.IO.File]::Exists($dlSrc)) {
                    [System.IO.File]::Copy($dlSrc, [System.IO.Path]::Combine($pathComponents, "VSTPlugManager.dll"), $true)
                }
            }
            Step-Increment

            Set-StepStatus "Đang cấu hình LP Noise & Tool hỗ trợ..." "Cài đặt ToolCubasePro, loopMIDI và shortcut..."
            $commonVst3 = "C:\Program Files\Common Files\VST3"
            $lpNoisePath = [System.IO.Path]::Combine($currentDir, "LP Noise.vst3")
            if (-not [System.IO.File]::Exists($lpNoisePath) -and -not [System.IO.Directory]::Exists($lpNoisePath)) {
                $lpNoisePath = ([System.IO.Directory]::GetFiles($currentDir, "LP Noise.vst3", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                if (-not $lpNoisePath) {
                    $lpNoisePath = ([System.IO.Directory]::GetDirectories($currentDir, "LP Noise.vst3", [System.IO.SearchOption]::AllDirectories) | Select-Object -First 1)
                }
            }
            if ($lpNoisePath) {
                if ([System.IO.File]::Exists($lpNoisePath)) {
                    if (-not [System.IO.Directory]::Exists($commonVst3)) { [void][System.IO.Directory]::CreateDirectory($commonVst3) }
                    [System.IO.File]::Copy($lpNoisePath, [System.IO.Path]::Combine($commonVst3, [System.IO.Path]::GetFileName($lpNoisePath)), $true)
                } elseif ([System.IO.Directory]::Exists($lpNoisePath)) {
                    Copy-DirectoryRecursive $lpNoisePath ([System.IO.Path]::Combine($commonVst3, [System.IO.Path]::GetFileName($lpNoisePath)))
                }
            }

            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "ffmpeg.zip"))) {
                Expand-ZipOverwrite ([System.IO.Path]::Combine($currentDir, "ffmpeg.zip")) "C:\"
            }
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "ToolCB.zip"))) {
                Expand-ZipOverwrite ([System.IO.Path]::Combine($currentDir, "ToolCB.zip")) "C:\"
            }

            $toolCubaseProDest = [System.IO.Path]::Combine($localAppData, "ToolCubasePro")
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "ToolCubasePro.zip"))) {
                Expand-ZipOverwrite ([System.IO.Path]::Combine($currentDir, "ToolCubasePro.zip")) $localAppData
            }
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "ToolCubasev2.zip"))) {
                if (-not [System.IO.Directory]::Exists($toolCubaseProDest)) { [void][System.IO.Directory]::CreateDirectory($toolCubaseProDest) }
                Expand-ZipOverwrite ([System.IO.Path]::Combine($currentDir, "ToolCubasev2.zip")) $toolCubaseProDest
            }

            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "THPTEAM_ToolPrenium.midiremote"))) {
                [System.IO.File]::Copy([System.IO.Path]::Combine($currentDir, "THPTEAM_ToolPrenium.midiremote"), [System.IO.Path]::Combine($desktop, "THPTEAM_ToolPrenium.midiremote"), $true)
            }
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($currentDir, "THPTEAM_ToolPremium.midiremote"))) {
                [System.IO.File]::Copy([System.IO.Path]::Combine($currentDir, "THPTEAM_ToolPremium.midiremote"), [System.IO.Path]::Combine($desktop, "THPTEAM_ToolPremium.midiremote"), $true)
            }

            Run-SilentInstall ([System.IO.Path]::Combine($currentDir, "loopMIDISetup.exe")) "/quiet /norestart"
            Run-SilentInstall ([System.IO.Path]::Combine($currentDir, "setuploopbe1.exe")) "/S"

            $p1 = [System.IO.Path]::Combine($toolCubaseProDest, "THP Pro.exe")
            $p2 = [System.IO.Path]::Combine($toolCubaseProDest, "ToolCubasev2", "THP Pro.exe")
            $p3 = [System.IO.Path]::Combine($toolCubaseProDest, "ToolCuBaseV2", "THP Pro.exe")
            $thpProSourcePath = if ([System.IO.File]::Exists($p1)) { $p1 } elseif ([System.IO.File]::Exists($p2)) { $p2 } elseif ([System.IO.File]::Exists($p3)) { $p3 } else { "" }
            if (-not [string]::IsNullOrEmpty($thpProSourcePath)) {
                $oldExe = [System.IO.Path]::Combine($desktop, "THP Pro.exe")
                if ([System.IO.File]::Exists($oldExe)) { [System.IO.File]::Delete($oldExe) }
                New-ShortcutFile ([System.IO.Path]::Combine($desktop, "THP Pro.lnk")) $thpProSourcePath
            }
            Step-Increment

            # Cài đặt & Fix Brave
            if (-not (Test-BraveInstalled)) {
                $braveExePath = [System.IO.Path]::Combine($currentDir, "BraveBrowserSetup-BRV012.exe")
                if ([System.IO.File]::Exists($braveExePath)) {
                    Set-StepStatus "Đang cấu hình trình duyệt Brave..." "Cài đặt trình duyệt Brave..."
                    $pBrave = New-Object System.Diagnostics.Process
                    $pBrave.StartInfo.FileName = $braveExePath
                    $pBrave.StartInfo.Arguments = ""
                    $pBrave.StartInfo.UseShellExecute = $true
                    $pBrave.StartInfo.Verb = "runas"
                    $pBrave.StartInfo.WorkingDirectory = $currentDir
                    $pBrave.StartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
                    [void]$pBrave.Start()
                    $pBrave.WaitForExit()
                    $timeout = 0
                    while (-not (Test-BraveInstalled) -and $timeout -lt 300) {
                        Start-Sleep -Seconds 2
                        $timeout += 2
                    }
                    Start-Sleep -Seconds 3
                }
            }

            Set-StepStatus "Đang chạy Tool Fix Brave..." "Áp dụng cấu hình trình duyệt Brave..."
            $batFixPath = [System.IO.Path]::Combine($currentDir, "fix_brave.bat")
            if (-not [System.IO.File]::Exists($batFixPath)) {
                $searchResult = [System.IO.Directory]::GetFiles($extractWorkingDir, "fix_brave.bat", [System.IO.SearchOption]::AllDirectories)
                if ($searchResult.Length -gt 0) { $batFixPath = $searchResult[0] }
            }
            if ([System.IO.File]::Exists($batFixPath)) {
                Run-ElevatedBat $batFixPath
                Start-Sleep -Seconds 2
            }
            Step-Increment

            # 5. DỌN RÁC & HOÀN TẤT
            Set-StepStatus "Đang dọn dẹp bộ nhớ tạm..." "Xóa các tệp cài đặt tạm thời..."
            try {
                if ([System.IO.Directory]::Exists($extractWorkingDir)) {
                    [System.IO.Directory]::Delete($extractWorkingDir, $true)
                }
            } catch {}

            Set-ProgressValue $sync.Maximum $sync.Maximum
            Set-StepStatus "Hoàn tất cài đặt!" "Toàn bộ hệ thống LPS Studio đã được cài đặt xong."
            $sync.Success = $true
        } catch {
            $sync.ErrorMsg = $_.Exception.Message
            $sync.Success = $false
        } finally {
            $sync.Done = $true
        }
    }

    # Chạy worker trên Runspace nền
    $runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $runspace.ApartmentState = [System.Threading.ApartmentState]::STA
    $runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $runspace.Open()

    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $runspace
    [void]$ps.AddScript($workerScript).AddArgument($sync)
    $asyncResult = $ps.BeginInvoke()

    # Timer tự động bấm xác nhận hộp thoại Windows Security (giống PopupAutoClicker_Tick)
    $popupTimer = New-Object System.Windows.Forms.Timer
    $popupTimer.Interval = 500
    $popupTimer.Add_Tick({
        try {
            $hwnd = [LPSNativeWin32]::FindWindow($null, "Windows Security")
            if ($hwnd -eq [IntPtr]::Zero) {
                $hwnd = [LPSNativeWin32]::FindWindow($null, "Bảo mật Windows")
            }
            if ($hwnd -ne [IntPtr]::Zero) {
                [void][LPSNativeWin32]::SetForegroundWindow($hwnd)
                [System.Windows.Forms.SendKeys]::SendWait("{LEFT}")
                Start-Sleep -Milliseconds 50
                [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
            }
        } catch {}
    })
    $popupTimer.Start()

    # Timer cập nhật thanh tiến trình trên giao diện
    $uiTimer = New-Object System.Windows.Forms.Timer
    $uiTimer.Interval = 100
    $uiTimer.Add_Tick({
        if ($progressBar.Maximum -ne $sync.Maximum -and $sync.Maximum -gt 0) {
            $progressBar.Maximum = [int]$sync.Maximum
        }
        $val = [Math]::Max(0, [Math]::Min($progressBar.Maximum, [int]$sync.Progress))
        if ($progressBar.Value -ne $val) {
            $progressBar.Value = $val
        }
        $pct = if ($progressBar.Maximum -gt 0) { [int][Math]::Floor(($val * 100.0) / $progressBar.Maximum) } else { 0 }
        $lblPercent.Text = "$pct%"

        if ($lblStep.Text -ne $sync.StepText) { $lblStep.Text = $sync.StepText }
        if ($lblDetail.Text -ne $sync.DetailText) { $lblDetail.Text = $sync.DetailText }

        if ($sync.Done) {
            $uiTimer.Stop()
            $popupTimer.Stop()

            if ($sync.Success) {
                [void][System.Windows.Forms.MessageBox]::Show(
                    "Cài đặt thành công toàn bộ hệ thống LPS Studio!",
                    "Thông báo",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information
                )
            } elseif (-not $sync.CancelReq) {
                [void][System.Windows.Forms.MessageBox]::Show(
                    "Lỗi: $($sync.ErrorMsg)",
                    "Lỗi hệ thống",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                )
            }
            $form.Close()
        }
    })
    $uiTimer.Start()

    $form.Add_FormClosing({
        param($sender, $e)
        if (-not $sync.Done) {
            $ans = [System.Windows.Forms.MessageBox]::Show(
                "Quá trình cài đặt đang chạy. Bạn có chắc chắn muốn hủy?",
                "Xác nhận hủy",
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($ans -eq [System.Windows.Forms.DialogResult]::No) {
                $e.Cancel = $true
                return
            }
            $sync.CancelReq = $true
        }
    })

    try {
        [void][System.Windows.Forms.Application]::Run($form)
    } finally {
        try { $uiTimer.Stop(); $uiTimer.Dispose() } catch {}
        try { $popupTimer.Stop(); $popupTimer.Dispose() } catch {}
        try { $ps.Stop(); $ps.Dispose() } catch {}
        try { $runspace.Close(); $runspace.Dispose() } catch {}
    }

    # Cài xong thì tự xoá bộ cài, giống SelfDeleteAndExit của app
    if ($sync.Success) {
        $scriptDir = if ($SelfPath) { [System.IO.Path]::GetDirectoryName($SelfPath) } else { $null }
        $downloadsDir = [System.IO.Path]::Combine([Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile), "Downloads")
        $desktopDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)
        foreach ($dir in @($scriptDir, $downloadsDir, $desktopDir)) {
            if ([string]::IsNullOrEmpty($dir)) { continue }
            foreach ($name in @("LPInstaller.rar", "LPInstaller.zip", "LPStudioInstaller.rar")) {
                try { [System.IO.File]::Delete([System.IO.Path]::Combine($dir, $name)) } catch {}
            }
        }
        if ($SelfPath) {
            try { [System.IO.File]::Delete($SelfPath) } catch {}
        }
        return 0
    }
    if ($sync.CancelReq) { return 2 }
    return 1
}

$lpsExitCode = @(Invoke-LPStudioInstaller)[-1]
# Chỉ exit khi chạy từ file: chạy bằng iex thì exit sẽ đóng luôn cửa sổ PowerShell của người dùng
if ($PSCommandPath) { exit $lpsExitCode }
