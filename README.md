# DownloadWatcher

Monitors the Downloads folder for new `.zip` and `.blend` files. ZIP archives are extracted into a same-named folder, opened in Explorer, and any contained Blender files are opened in Blender. Existing destination folders are skipped. Existing files at startup are not processed.

The watcher checks once per second and waits for a file to remain unchanged for approximately three seconds before processing it. Blender is currently configured at `C:\Program Files\Blender Foundation\Blender 5.0\blender.exe`.

Direct downloads and files extracted from regular ZIPs share a rolling limit of **3 successful Blender launches per 30 seconds**. You can leave earlier windows open for comparison. Extra files stay on disk and are logged as skipped, with no delayed launches. Each launch frees its slot after 30 seconds. Restarting the watcher resets the limit. Edit `$blendLimit` and `$blendWindow` in `DownloadWatcher.ps1` to adjust it.

PowerShell profile commands: `Start-DownloadWatcher`, `Stop-DownloadWatcher`, and `Get-DownloadWatcherStatus`. The Windows Startup entry starts the watcher at login. Logs and PID are stored in `runtime/`. Historical working copies and test artifacts are kept locally in `archive/` and `test-run/`, and excluded from Git.
