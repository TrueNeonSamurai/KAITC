
# ============================================================
# KAITC DESKTOP 3.3
# Native Windows Forms + Microsoft Edge WebView2
# ============================================================

$ErrorActionPreference = "Stop"

# ---------------- CONFIGURATION ----------------

$AppName = "KAITC"
$AppUrl = "https://kaitc.netlify.app"
$PackageVer = "1.0.2903.40"

$BaseDir = Join-Path $env:LOCALAPPDATA "KAITC"
$BrowserDir = Join-Path $BaseDir "BrowserData"
$SdkDir = Join-Path $BaseDir "WebView2SDK"
$IconPath = Join-Path $BaseDir "KAITC.ico"

$PackageUrl = "https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/$PackageVer"
$IconUrl = "https://kaitc.netlify.app/favicon.ico"

New-Item -ItemType Directory -Force -Path $BaseDir, $BrowserDir, $SdkDir | Out-Null

# ---------------- LOAD WINDOWS ASSEMBLIES ----------------

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# ---------------- NATIVE WINDOWS FUNCTIONS ----------------

if (-not ("KAITC.NativeMethods" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace KAITC {
    public static class NativeMethods {

        [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
        public static extern bool SetDllDirectory(string path);

        [DllImport("user32.dll")]
        public static extern short GetAsyncKeyState(int vKey);
    }
}
"@
}

if (-not ("KAITC.DarkTitleBar" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace KAITC {
    public static class DarkTitleBar {

        [DllImport("dwmapi.dll", PreserveSig=true)]
        public static extern int DwmSetWindowAttribute(
            IntPtr hwnd,
            int attribute,
            ref int value,
            int size
        );
    }
}
"@
}

# ---------------- WEBVIEW2 SDK ----------------

$coreDll = Join-Path $SdkDir "lib\net462\Microsoft.Web.WebView2.Core.dll"
$formsDll = Join-Path $SdkDir "lib\net462\Microsoft.Web.WebView2.WinForms.dll"

if (-not (Test-Path $coreDll) -or -not (Test-Path $formsDll)) {

    Write-Host "Downloading WebView2 SDK..."

    $zipPath = Join-Path $BaseDir "webview2.nupkg"
    $extractPath = Join-Path $BaseDir "SDKExtract"

    Invoke-WebRequest `
        -Uri $PackageUrl `
        -OutFile $zipPath `
        -UseBasicParsing

    if (Test-Path $extractPath) {
        Remove-Item $extractPath -Recurse -Force
    }

    New-Item -ItemType Directory -Force -Path $extractPath | Out-Null

    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath -Force

    if (Test-Path $SdkDir) {
        Remove-Item $SdkDir -Recurse -Force
    }

    New-Item -ItemType Directory -Force -Path $SdkDir | Out-Null

    Copy-Item `
        -Path (Join-Path $extractPath "*") `
        -Destination $SdkDir `
        -Recurse `
        -Force

    Remove-Item $zipPath -Force
    Remove-Item $extractPath -Recurse -Force
}

if (-not (Test-Path $coreDll) -or -not (Test-Path $formsDll)) {
    throw "WebView2 SDK files could not be found."
}

# ---------------- NATIVE WEBVIEW DLL ----------------

if ([Environment]::Is64BitProcess) {
    $NativeDir = Join-Path $SdkDir "runtimes\win-x64\native"
}
else {
    $NativeDir = Join-Path $SdkDir "runtimes\win-x86\native"
}

$loader = Join-Path $NativeDir "WebView2Loader.dll"

if (-not (Test-Path $loader)) {
    throw "WebView2Loader.dll is missing: $loader"
}

[KAITC.NativeMethods]::SetDllDirectory($NativeDir) | Out-Null
$env:PATH = "$NativeDir;$env:PATH"

# ---------------- LOAD WEBVIEW2 ----------------

Add-Type -Path $coreDll
Add-Type -Path $formsDll

# ---------------- REMOTE FAVICON ----------------

try {
    $tempIcon = Join-Path $BaseDir "KAITC-download.ico"

    Invoke-WebRequest `
        -Uri $IconUrl `
        -OutFile $tempIcon `
        -UseBasicParsing `
        -TimeoutSec 8

    $iconTest = [System.Drawing.Icon]::new($tempIcon)
    $iconTest.Dispose()

    Move-Item -Path $tempIcon -Destination $IconPath -Force
}
catch {
    Write-Host "Using cached KAITC icon, if available."
}

# ---------------- MAIN WINDOW ----------------

$form = New-Object System.Windows.Forms.Form

$form.Text = $AppName
$form.StartPosition = "CenterScreen"
$form.Size = New-Object System.Drawing.Size(1280, 820)
$form.MinimumSize = New-Object System.Drawing.Size(850, 600)
$form.BackColor = [System.Drawing.Color]::FromArgb(2, 5, 2)
$form.AutoScaleMode = "Dpi"

if (Test-Path $IconPath) {
    try {
        $form.Icon = [System.Drawing.Icon]::new($IconPath)
    }
    catch {}
}

# ---------------- DARK TITLE BAR ----------------

$form.Add_Shown({
    try {
        $dark = 1

        $result = [KAITC.DarkTitleBar]::DwmSetWindowAttribute(
            $form.Handle,
            20,
            [ref]$dark,
            4
        )

        if ($result -ne 0) {
            [KAITC.DarkTitleBar]::DwmSetWindowAttribute(
                $form.Handle,
                19,
                [ref]$dark,
                4
            ) | Out-Null
        }
    }
    catch {}
})

# ---------------- FULLSCREEN ----------------

$script:IsFullscreen = $false
$script:PreviousBounds = $null
$script:PreviousBorder = $null
$script:PreviousWindowState = $null

function Enter-KAITCFullscreen {

    if ($script:IsFullscreen) {
        return
    }

    $screen = [System.Windows.Forms.Screen]::FromControl($form)

    $script:PreviousBounds = $form.Bounds
    $script:PreviousBorder = $form.FormBorderStyle
    $script:PreviousWindowState = $form.WindowState

    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.Bounds = $screen.Bounds

    $script:IsFullscreen = $true
}

function Exit-KAITCFullscreen {

    if (-not $script:IsFullscreen) {
        return
    }

    $form.FormBorderStyle = $script:PreviousBorder
    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $form.Bounds = $script:PreviousBounds
    $form.WindowState = $script:PreviousWindowState

    $script:IsFullscreen = $false
}

function Toggle-KAITCFullscreen {

    if ($script:IsFullscreen) {
        Exit-KAITCFullscreen
    }
    else {
        Enter-KAITCFullscreen
    }
}

# ---------------- WEBVIEW CONTROL ----------------

$web = New-Object Microsoft.Web.WebView2.WinForms.WebView2

$web.Dock = [System.Windows.Forms.DockStyle]::Fill
$web.DefaultBackgroundColor = [System.Drawing.Color]::FromArgb(2, 5, 2)

$form.Controls.Add($web)

# ---------------- KEYBOARD DETECTION ----------------

# No IMessageFilter and no AcceleratorKeyPressed event.
# Poll Windows keyboard state while KAITC has focus.

$script:F11WasDown = $false
$script:EscapeWasDown = $false

$keyboardTimer = New-Object System.Windows.Forms.Timer
$keyboardTimer.Interval = 30

$keyboardTimer.Add_Tick({

    try {
        $f11Down = (
            ([int][KAITC.NativeMethods]::GetAsyncKeyState(122) -band 0x8000) -ne 0
        )

        $escapeDown = (
            ([int][KAITC.NativeMethods]::GetAsyncKeyState(27) -band 0x8000) -ne 0
        )

        $hasFocus = $form.ContainsFocus

        if ($hasFocus) {

            if ($f11Down -and -not $script:F11WasDown) {
                Toggle-KAITCFullscreen
            }

            if (
                $escapeDown -and
                -not $script:EscapeWasDown -and
                $script:IsFullscreen
            ) {
                Exit-KAITCFullscreen
            }
        }

        $script:F11WasDown = $f11Down
        $script:EscapeWasDown = $escapeDown
    }
    catch {}
})

# ---------------- WEBVIEW2 INITIALIZATION ----------------

$script:InitStage = 0
$script:InitTask = $null
$script:WebEnvironment = $null

$initTimer = New-Object System.Windows.Forms.Timer
$initTimer.Interval = 100

$initTimer.Add_Tick({

    try {

        # Stage 0: Create environment.
        if ($script:InitStage -eq 0) {

            $initTimer.Stop()

            $script:InitTask = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync(
                $null,
                $BrowserDir
            )

            $script:InitStage = 1
            $initTimer.Start()
            return
        }

        # Stage 1: Wait for environment.
        if ($script:InitStage -eq 1) {

            if (-not $script:InitTask.IsCompleted) {
                return
            }

            if ($script:InitTask.IsFaulted) {
                throw $script:InitTask.Exception.GetBaseException()
            }

            $script:WebEnvironment = $script:InitTask.Result

            $initTimer.Stop()

            $script:InitTask = $web.EnsureCoreWebView2Async(
                $script:WebEnvironment
            )

            $script:InitStage = 2
            $initTimer.Start()
            return
        }

        # Stage 2: Wait for WebView2 initialization.
        if ($script:InitStage -eq 2) {

            if (-not $script:InitTask.IsCompleted) {
                return
            }

            if ($script:InitTask.IsFaulted) {
                throw $script:InitTask.Exception.GetBaseException()
            }

            $initTimer.Stop()

            $core = $web.CoreWebView2

            if ($null -eq $core) {
                throw "WebView2 initialized without a CoreWebView2 instance."
            }

            # Settings
            $core.Settings.AreDefaultContextMenusEnabled = $true
            $core.Settings.AreDevToolsEnabled = $false
            $core.Settings.IsStatusBarEnabled = $false
            $core.Settings.IsZoomControlEnabled = $true

            # Navigation handling
            $core.add_NavigationStarting({
                param($sender, $e)

                try {
                    $uri = [Uri]$e.Uri

                    $isKaitc = (
                        $uri.Host -eq "kaitc.netlify.app" -or
                        $uri.Host.EndsWith(".kaitc.netlify.app")
                    )

                    if (-not $isKaitc) {
                        $e.Cancel = $true
                        Start-Process $e.Uri
                    }
                }
                catch {
                    $e.Cancel = $true
                }
            })

            # New windows
            $core.add_NewWindowRequested({
                param($sender, $e)

                try {
                    $e.Handled = $true

                    if ($e.Uri -match '^https?://') {
                        Start-Process $e.Uri
                    }
                }
                catch {}
            })

            # Update native window title
            $core.add_DocumentTitleChanged({
                try {
                    $pageTitle = $web.CoreWebView2.DocumentTitle

                    if ([string]::IsNullOrWhiteSpace($pageTitle)) {
                        $form.Text = "KAITC"
                    }
                    else {
                        $form.Text = "$pageTitle - KAITC"
                    }
                }
                catch {
                    $form.Text = "KAITC"
                }
            })

            # Load website
            $web.Source = [Uri]$AppUrl

            $script:InitStage = 3
            return
        }
    }
    catch {

        $initTimer.Stop()

        $errorMessage = $_.Exception.GetBaseException().Message

        [System.Windows.Forms.MessageBox]::Show(
            "KAITC could not initialize WebView2.`r`n`r`n$errorMessage`r`n`r`nMake sure Microsoft Edge WebView2 Runtime is installed.",
            "KAITC startup error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null

        $form.Close()
    }
})

# ---------------- STARTUP AND CLEANUP ----------------

$form.Add_Shown({
    $initTimer.Start()
    $keyboardTimer.Start()
})

$form.Add_FormClosing({
    $initTimer.Stop()
    $keyboardTimer.Stop()

    $initTimer.Dispose()
    $keyboardTimer.Dispose()
})

[System.Windows.Forms.Application]::Run($form)
