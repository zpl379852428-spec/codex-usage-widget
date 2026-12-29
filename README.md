# Codex Usage Widget

A compact Windows desktop widget for checking your remaining weekly Codex allowance and the next reset time. Switch to Antigravity Desktop to see limits by model group.

**[Download v1.7.0 for Windows (ZIP)](https://github.com/zpl379852428-spec/codex-usage-widget/raw/refs/heads/main/downloads/CodexUsageWidget-v1.7.0-Windows.zip)** · [Release notes](https://github.com/zpl379852428-spec/codex-usage-widget/releases/tag/v1.7.0)

### Codex

<p align="center">
  <img src="assets/codex-68.png" width="28%" alt="Codex widget with a green ring and 68% of the weekly quota remaining">
  <img src="assets/codex-20.png" width="28%" alt="Codex widget with an amber ring and 20% remaining">
  <img src="assets/codex-07.png" width="28%" alt="Codex widget with a red ring and 7% remaining">
</p>

<p align="center">
  <em>Sample readings in the Simplified Chinese interface. The ring turns amber at 25% remaining and red at 10%.</em>
</p>

### Antigravity Desktop

<p align="center">
  <img src="assets/antigravity-gemini.png" width="28%" alt="Gemini with 87% of the five-hour quota and 64% of the weekly quota remaining">
  <img src="assets/antigravity-claude-gpt.png" width="28%" alt="Claude and GPT with 72% of the five-hour quota and 36% of the weekly quota remaining">
</p>

<p align="center">
  <em>Gemini (left) and Claude / GPT (right). Each example shows the five-hour allowance above the weekly allowance.</em>
</p>

The ZIP contains `CodexUsageWidget.exe` and an English quick-start guide. The executable is unsigned. This repository distributes the Windows application and documentation. Use the download link above for the ready-to-run package.

## Getting started

1. Extract the ZIP to a folder you want to keep. No installer is required.
2. Open Codex and sign in. The widget needs a compatible `codex.exe` in the desktop app's local installation or on your Windows PATH.
3. Run `CodexUsageWidget.exe`. The widget opens near the lower-right corner of your desktop on first launch.

**Requirements** — Windows 10 or 11 with .NET Framework 4.8. The widget interface is in Simplified Chinese. This guide is in English.

## Using the widget

- **Codex** — The ring shows the percentage of your weekly allowance **remaining**. The time below it is the next reset in your local time zone. The widget checks every 30 seconds. Click the circular arrow for an immediate check.
- **Antigravity Desktop** — Click the name at the top to switch providers. Open the model menu in Antigravity and keep **View Usage** visible for a few seconds, or open **Settings → Models & Usage**. Once loaded, use the widget's top menu to switch model groups. The widget reads the percentages visible in the desktop app. Closing the usage view leaves the last reading marked as stale. The refresh button reads the view again without requesting new data from Antigravity.
- **Window controls** — Drag the widget to move it. Right-click for refresh, always on top, return to the lower-right corner, and exit, in that order. Hover over the status for the last sync time or an error message.

## Optional automatic launch

Running the executable directly opens the widget immediately. To have it follow supported desktop windows, create a Windows shortcut to the executable. In **Properties → Target**, append a space and `--watch-codex` after the closing quote. For example, if you extracted it to a folder named Tools on drive D, use

```text
"D:\Tools\CodexUsageWidget.exe" --watch-codex
```

Run the shortcut once to start the watcher. It opens the widget when it detects a supported Codex or Antigravity Desktop window and closes it after the last supported window closes. The watcher stays in the background. For automatic launch at sign-in, press **Win + R**, enter `shell:startup`, and place the shortcut there. Remove the shortcut and sign out to stop automatic launch.

## If a reading is missing

- A dash means no value was returned. A weekly reading of **0%** means the allowance is exhausted. A short-term limit is never substituted for the weekly limit.
- For Codex, check that you are signed in and that the local Codex client supports account rate limits. Some accounts may not return a weekly window.
- For Antigravity, use the desktop app in its default per-user installation, not the IDE. Changes to the app's labels or layout may affect detection.

## Local data and removal

Codex reads use the local Codex app server and your existing sign-in. Antigravity readings use Windows accessibility controls. The widget saves window position, pin state and provider preference in `%LOCALAPPDATA%\CodexUsageWidget\widget.txt`.

To remove the widget, stop the watcher if enabled, exit the widget and delete the extracted folder. You can also delete the settings file above to clear your preferences.

This is an independent utility. It is not affiliated with or endorsed by OpenAI or Google.

## Verify the download

Run this command in PowerShell from the download folder and compare the result with the SHA-256 value below.

```powershell
Get-FileHash .\CodexUsageWidget-v1.7.0-Windows.zip -Algorithm SHA256
```

```text
144d298299ae1aabf7b5b7efbbfaa32a024ddc0984b1aafb724b35ca7a93ab15
```
