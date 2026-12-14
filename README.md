# Vivaldi Dual Panels

[![Download for Windows](https://img.shields.io/badge/Download_for_Windows-Install_ZIP-673ab7?style=for-the-badge)](https://github.com/XeiDaMoKa/vivaldi-dual-panels/releases/latest/download/Vivaldi-Dual-Panels-Windows.zip)

A Vivaldi mod for keeping the built-in panels on one side and extension buttons visible on the other. Tested on **Windows with Vivaldi 8.3.4191.57**.

## Install

1. Download and extract the ZIP, then fully quit Vivaldi.
2. Right-click **Install Vivaldi Dual Panels.ps1** and choose **Run with PowerShell**. If you don’t see it, try **Show more options**.
3. Enter **I**. Reopen Vivaldi and enable **Both** under **Settings → Panel → Panel Position**.
4. Click **+** on the side you want to use. Check **Extensions** under **Available panels** to place Vivaldi’s extension group there.

## What it adds

- **Both** adds a second rail that starts with **+**. Use **Left Side** or **Right Side** to place the original rail.
- Vivaldi’s sidebar editor labels both sides. Use the existing drag handles to move things across the divider. Each side can have its own separators and spacers.
- The second panel resizes from its inner edge. Both rails accept buttons from **Customize Toolbar**.
- **Manage Extensions** in the second rail’s extension group opens the manager in that panel.

## Updates and restore

A browser update replaces the patched UI. Run the same script and choose **I** to try reapplying it. The script reports skipped optional hooks and stops before writing if it can’t apply a required hook. To restore Vivaldi’s original UI file, fully quit Vivaldi and choose **R**.

The installer runs locally in Windows PowerShell. Its file operations and patch rules are plain text. [Read the installer source](Install-Vivaldi-Dual-Panels.ps1)

Testing focused on keeping the extension buttons visible on their own rail, along with the install and restore flow. Other Vivaldi settings and combinations are untested.

## Build from source

With the original bundle from the tested Vivaldi release, run this from the repository root.

```powershell
node .\src\patch.mjs "<path to original bundle.js>" .\bundle.patched.js ".\Install Vivaldi Dual Panels.ps1"
```
