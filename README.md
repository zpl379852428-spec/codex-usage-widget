# Codex Usage Widget

Track Codex quota on Windows or macOS. The widget automatically switches between the Pro weekly view and the Plus five-hour and weekly view. Switch to Antigravity Desktop to check five-hour and weekly limits for Gemini or Claude / GPT.

**[Windows ZIP](https://github.com/zpl379852428-spec/codex-usage-widget/releases/download/v1.9.0/CodexUsageWidget-v1.9.0-Windows.zip)**  ·  **[macOS ZIP (Apple silicon + Intel)](https://github.com/zpl379852428-spec/codex-usage-widget/releases/download/v1.9.0/CodexUsageWidget-v1.9.0-macOS.zip)**  ·  [SHA-256 checksums](https://github.com/zpl379852428-spec/codex-usage-widget/releases/download/v1.9.0/SHA256SUMS.txt)

[v1.9.0 release notes](https://github.com/zpl379852428-spec/codex-usage-widget/releases/tag/v1.9.0) · [Previous release](https://github.com/zpl379852428-spec/codex-usage-widget/releases/tag/v1.8.0) · [Mac source](macos)

### Codex · Pro

<p align="center">
  <img src="assets/codex-en.png" width="28%" alt="English Codex widget with 68% of the weekly quota remaining">
  <img src="assets/codex-20.png" width="28%" alt="Chinese Codex widget with an amber ring and 20% remaining">
  <img src="assets/codex-07.png" width="28%" alt="Chinese Codex widget with a red ring and 7% remaining">
</p>

<p align="center"><em>Windows previews with sample data. The ring turns amber at 25% remaining and red at 10%.</em></p>

### Codex · Plus

<p align="center">
  <img src="assets/codex-plus-en.png" width="28%" alt="Codex Plus showing 83% left for five hours and 68% left for the week">
  <img src="assets/codex-plus-zh.png" width="28%" alt="The same Codex Plus allowances in Simplified Chinese">
</p>

<p align="center"><em>Five-hour quota above, weekly quota below. Sample readings in English and Simplified Chinese.</em></p>

### Antigravity Desktop

<p align="center">
  <img src="assets/gemini-en.png" width="28%" alt="English Gemini view with 87% remaining for five hours and 64% for the week">
  <img src="assets/claude-zh.png" width="28%" alt="Chinese Claude / GPT view with 72% remaining for five hours and 36% for the week">
</p>

<p align="center"><em>Gemini (left) and Claude / GPT (right). The five-hour allowance appears above the weekly allowance.</em></p>

## Getting started

Choose the **Windows ZIP** or **macOS ZIP** above. GitHub's automatic source archives are for development.

| | Windows | macOS |
| --- | --- | --- |
| Requirements | Windows 10 or 11 with .NET Framework 4.8 | macOS 13 or later, Apple silicon or Intel |
| Launch | Extract the ZIP and run `CodexUsageWidget.exe`. | Unzip and move **Codex Usage Widget.app** into Applications. |
| Switch languages | Right-click → **语言 / Language** → **English** or **简体中文**. | Right-click or use the menu bar icon → **English** or **简体中文**. |
| Switch providers | Click the name at the top, then pick a model group from the same menu. | Click the top label or menu bar icon and choose a provider and model group. |

Both apps remember your language. Fresh installs use the system language where available. Windows upgrades from v1.7 keep the original Chinese interface until you change it.

The Windows executable is unsigned. The Mac app has an ad hoc signature and is not notarized by Apple. macOS may request approval on first launch. You can also build the Mac app from the source below.

## Using the widget

- **Codex** — Sign in to Codex. The widget checks your allowance every 30 seconds through the local Codex app server. Reset times are local. A dash means that period was not returned. A reading of 0% means it is exhausted.
- **Antigravity Desktop** — Open the model menu → **View Usage** or **Settings → Models & Usage** and keep the percentages visible for a few seconds. The widget reads the displayed values only. Closing the usage view marks the last reading as stale. Refreshing the widget rereads that view without requesting new data from Antigravity.
- **Controls** — Drag to move, click the circular arrow to refresh, or right-click to pin, reposition or quit. Hover for status details.

### Choose the Codex layout

Click **CODEX** at the top of the widget on either platform. The selection is saved between launches and applies only to Codex.

| Menu option | What you see |
| --- | --- |
| **Auto by plan** (default) | Pro shows weekly quota and its reset time. Plus shows five-hour and weekly quotas. For an unrecognized plan, a five-hour reading enables the dual view. |
| **Weekly only** | Weekly ring and next reset time. |
| **5h + weekly** | Five-hour allowance on top, weekly allowance below. Missing values stay blank (—). |

To follow plan changes after choosing a manual layout, select **Auto by plan** again. Use the refresh button after switching accounts.

### Windows setup

The app looks for `codex.exe` in the local Codex desktop installation or on PATH. Antigravity support expects the default per-user installation of the desktop app.

To follow supported desktop windows, create a shortcut to the executable. In **Properties → Target**, append a space and `--watch-codex` after the closing quote.

```text
"D:\Tools\CodexUsageWidget.exe" --watch-codex
```

Run the shortcut once. To start the watcher at sign-in, press **Win + R**, enter `shell:startup` and place the shortcut there. The watcher stays in the background. Remove the shortcut and sign out to stop automatic launch.

### Mac setup

Use the Codex app in Applications or a signed-in Codex CLI in a standard installation directory such as `/opt/homebrew/bin` or `/usr/local/bin`. Only the Antigravity provider needs **System Settings → Privacy & Security → Accessibility**. Select that provider to request access, then reopen the usage view. Detection depends on the labels Antigravity exposes to macOS.

Enable **Follow app windows** to show the panel while a supported app is running. The menu bar icon stays available when the panel is hidden. To start the widget at sign-in, add it to Login Items in System Settings.

The Mac build is tested in GitHub Actions using sample data, a simulated Pro-to-Plus account change and eight AppKit renders. Live sign-in and Antigravity access have not been verified on an end user's Mac.

## Verify and remove

Compare your download with [SHA256SUMS.txt](https://github.com/zpl379852428-spec/codex-usage-widget/releases/download/v1.9.0/SHA256SUMS.txt). Run the appropriate command from the download directory.

**Windows PowerShell**

```powershell
Get-FileHash .\CodexUsageWidget-v1.9.0-Windows.zip -Algorithm SHA256
```

**macOS Terminal**

```sh
shasum -a 256 CodexUsageWidget-v1.9.0-macOS.zip
```

To uninstall, remove any startup shortcut or login item, quit the widget and remove the extracted app. Windows preferences are in `%LOCALAPPDATA%\CodexUsageWidget\widget.txt`. macOS uses standard app preferences.

## Build the Mac app

On macOS with Xcode installed, run `bash macos/build.sh` from the repository root. It builds both architectures, runs the checks, signs the bundle locally and writes the ZIP to `dist/`. Windows is distributed as a binary.

Independent utility. Not affiliated with or endorsed by OpenAI or Google.
