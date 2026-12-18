![Glint showing sample five-hour and weekly ChatGPT quotas in the expanded notch](docs/images/glint.png)

<p align="center">
  <strong>macOS 14+ · Swift &amp; AppKit · MIT</strong><br>
  <a href="README.tr.md">Türkçe</a> ·
  <a href="#installation">Install</a> ·
  <a href="#supported-services">Services</a> ·
  <a href="docs/integrations.md">User guide</a> ·
  <a href="PRIVACY.md">Privacy</a>
</p>

# Glint

Glint puts **remaining AI usage, reset times and agent activity** at the top of your Mac’s display. It works with or without a camera notch. Click to compare quota windows, then press Escape to get back to work.

If you have 72% left for the next five hours and 46% for the week, the compact view shows **46%**. Click it to see both windows and their reset times. A dash means Glint has no fresh reading.

**v0.2.1** · Build with Command Line Tools and update the Homebrew Formula from Glint. [Release notes](https://github.com/Aetherixdevtr/Glint/releases/tag/v0.2.1)

macOS 14+ · Apple Silicon and Intel · Turkish interface

## Installation

### Homebrew

Homebrew and ZIP installs work without Xcode.

```sh
brew install --cask aetherixdevtr/tap/glint
open -a Glint
```

### ZIP

[Download Glint 0.2.1](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip) · [SHA-256](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip.sha256) · [Signature](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip.sig)

Extract the ZIP and move Glint.app to `/Applications` or `~/Applications`. Launch Glint and look at the top center of the screen.

**Upgrading from v0.1** requires one manual install. Quit Glint and replace the old app in place. Remove the old copy before switching to Homebrew. If the path changes, check your connections under **AI Hub → Görevler**.

> This ad hoc build has no Apple Developer ID signature or notarization. If macOS cannot verify the developer, use **System Settings → Privacy & Security → Open Anyway** only if you trust the source. Stop if macOS reports malware or damage.

Save the ZIP and checksum to Downloads and verify the download.

```sh
cd ~/Downloads
shasum -a 256 -c Glint-0.2.1.zip.sha256
```

### Homebrew source build

`./install.sh --homebrew` checks the tools before starting Homebrew. Run it from a Glint source checkout. With up-to-date tools, you can also run `brew install --formula aetherixdevtr/tap/glint-source` directly, then launch with `glint`. The Cask is a separate installation. Keep only one copy.

In an official Formula installation, choose **Ayarlar → Güncellemeler → Güncelle** to rebuild and relaunch Glint. Local test taps are never migrated automatically.

### Build from source

The app targets macOS 14 or later. Use current Apple Command Line Tools with Swift 6. If the installer opens Apple’s tools dialog, approve it and run the same command again once installation finishes. The first build needs internet access to fetch [Zstandard 1.5.7](https://github.com/facebook/zstd/tree/v1.5.7).

```sh
git clone https://github.com/Aetherixdevtr/Glint.git
cd Glint
./install.sh
```

You can also [download the source ZIP](https://github.com/Aetherixdevtr/Glint/archive/refs/heads/main.zip), extract it, open Terminal in the extracted folder and run `bash install.sh`.

The installer uses `script/build_and_run.sh --stage` to build and sign the app locally. It stops if a copy already exists. Open `~/Applications/Glint.app` after installation. No paid Apple Developer account is required. Look at the **top center of the screen**. Glint runs without a Dock icon. See [updating or removing Glint](#updating-or-removing-glint).

### First launch

On a new Mac, all providers and background connections start disabled. Glint reads preferences from the current macOS account. Reinstalling on the same account can retain previous settings.

1. Right-click the notch and choose **Glint Ayarları**. You can also change displays from the right-click menu.
2. In **Servisler**, enable the providers you want and review each permission. Use **Yeniden tara** to rescan after installing a provider app.
3. Click the notch and choose a logo. Each bar shows the percentage **remaining**. The date next to it is the next reset when the provider supplies one.
4. Optionally connect a background agent under **Görevler** or turn on quota alerts under **Bildirimler**.

## Supported services

A separate CLI is optional when a supported desktop source is available. Sign in through the provider’s own app or tool. Availability varies by account, plan and app version.

| Quota group | Desktop source | Other supported source | Task events |
| --- | --- | --- | --- |
| ChatGPT | Compatible Codex helper bundled with ChatGPT for Mac | Signed Codex app-server | Codex |
| Claude | Recent local usage record from Claude Desktop | Claude Code status line or opt-in `Desktop + /usage` (online) | Claude Code |
| Antigravity | Local quota service while the desktop app is running | Signed `agy` CLI | Antigravity |
| Grok | Saved weekly usage from Grok Bot | Signed `agent-host` | Cursor / Grok Build |

**Cursor alone can report tasks without providing a Grok quota.** Glint displays one reading per group. It never adds percentages from different accounts. Desktop caches can be missing or stale, and Glint cannot force the provider to update them. [Source selection, account differences and fallback rules](docs/integrations.md#data-sources).

## Inside Glint

| Appearance · Görünüm | Services · Servisler |
| --- | --- |
| ![Preview of an aurora effect around the ChatGPT logo](docs/images/appearance.png) | ![Individual quota permissions and source selection](docs/images/services.png) |
| Preview ten effects in provider colors. Choose a logo or logo with percentage, and optionally enable Liquid Glass for the expanded panel. | Connect each group separately. Revoking access stops checks and clears that group’s in-memory readings. |
| **Notifications · Bildirimler** | **Background tasks · Görevler** |
| ![Preview of a weekly quota renewal notification](docs/images/notifications.png) | ![Connection status for four coding agents](docs/images/tasks.png) |
| Preview exhaustion and renewal alerts. **Test gönder** sends a sample through macOS. | Connect agents individually, check their configuration and remove Glint’s commands. |

### Background tasks

Without task events the icon follows the last enabled app you focused. Connect an agent through **Görevler → Bağla** to keep its activity visible when you switch apps. Review the proposed changes to the agent’s settings, then start a new task.

| Effect | What happened |
| --- | --- |
| Faster motion in the provider’s color | A task is running |
| Orange | An agent needs your approval |
| Green or red for three seconds | The last active task reported success or failure |

Pending approvals take priority. Ordinary ChatGPT and Grok Bot chats do not produce these events. [Connection steps, hook files and troubleshooting](docs/integrations.md#background-tasks).

### Quota alerts

In v0.2, the notch also shows time until reset. Optional low-quota alerts cover Claude Desktop and Grok Desktop when remaining quota drops below 20% within the same verified account and quota period.

Enable **Kota bildirimleri** and grant macOS notification permission under **Bildirimler**. Keep Glint running. It normally checks eligible sources about every five minutes and near known resets. **Renewal requires fresh data** confirming that usage is available again. A reset time alone cannot trigger a notification.

## Privacy

Glint has no account, backend or telemetry. It detects installed apps locally and asks for permission before reading quotas. Provider tools may contact their own services. Glint runs outside App Sandbox and requires neither screen recording nor Accessibility access.

Task tracking is optional. A local helper can receive private text in agent events. It forwards only event types and temporary identifier digests to Glint. Glint does not save prompts, responses or session tokens. Preferences and approved provider configuration changes persist on this Mac. [Privacy details in Turkish](PRIVACY.md) · [Integration details in English](docs/integrations.md).

## Updating or removing Glint

v0.1.0 requires a manual upgrade. In v0.2, **Ayarlar → Güncellemeler** can check GitHub for releases. In-app installation requires a supported app location and an installed release public key. A ZIP or Cask copy downloads and verifies a signed ZIP, then updates in place. A source copy verifies a signed Git tag before building locally. [Update verification and packaging](docs/packaging.md).

Before moving or removing Glint, disconnect task commands under **Görevler → … → Bağlantıyı kaldır** and remove any Glint status line under **Servisler → Claude Code bağlantısı**. Quit Glint, then move the app to its new location or to the Trash. Look in `/Applications` or `~/Applications`. For a Cask installation, use `brew uninstall --cask aetherixdevtr/tap/glint` to remove the app and its Homebrew installation record. Reconnect your agents after moving the app.

## Development

```sh
swift test -c release
CONFIGURATION=release ./script/build_and_run.sh --verify
```

Verification launches a development copy in `dist/Glint.app` with separate preferences and notification permission. Quit the installed copy first. Keep hooks pointed at the installation you intend to use. A local build uses ad hoc signing. See [packaging](docs/packaging.md) for ZIP, Cask, source and legacy DMG workflows.

[Diagnostics](docs/integrations.md#diagnostics) · [Distribution checks](docs/integrations.md#privacy-and-distribution)

## License

[MIT](LICENSE). Provider marks belong to their respective owners. Glint reads icons from locally installed apps. The app bundle includes the BSD license for Zstandard.
