# Glint configuration and integrations

[Installation](../README.md#installation) · [Türkçe](../README.tr.md) · [Privacy](../PRIVACY.md)

## Settings

Open the gear in the panel or right-click the notch and choose **Glint Ayarları**. Use the four tabs at the top of the matte settings window. The power button in the upper right quits Glint.

- In **Görünüm**, choose one of ten effects in the **Çentik efekti** menu or step through them with the arrows. Select an app icon to preview its colors. The preview uses a sample percentage. The compact notch shows either the logo alone or the lowest valid remaining percentage across that service's quota windows. A dash indicates unavailable data. **Liquid Glass** controls the expanded notch panel.
- The notch effect accelerates while an agent works. It turns orange for permission requests, green for success and red for failure. **Görünüm** previews the selected effect without overriding live task activity.
- **Servisler** lets you rescan the Mac, grant access and revoke each group. Earlier automatic selections do not count as consent. Disabled services are excluded from the notch and future quota checks.
- In **Bildirimler**, the **Kota bildirimleri** switch saves your preference without requesting or changing macOS permission. Quota alerts require both the switch and system permission. Choose **İzin ver** for the first request or **Ayarları aç** if access is off. Enable **Bildirimlere izin ver** for the installed copy of Glint. In **Önizleme**, switch between **Limit doldu** and **Kota yenilendi** to preview both messages locally. **Test gönder** sends a sample independently of the quota switch. If you open System Settings from a blocked test, return to the same tab after granting permission to complete the test. While Glint is running, each eligible provider has a separate refresh schedule. It normally checks about every five minutes and near known resets. Failed reads back off. Claude Code pushes updates when available. It reports a depleted quota and confirms replenishment from a fresh reading. A timer alone cannot trigger a renewal notice. Delivery requires system permission and a supported data source.

The app remembers the effect, compact layout, panel appearance, service permissions and notification preference. Right-click the notch to choose a display or temporarily preview a service. The compact notch extracts transparent marks from installed app icons. All quota bars use the same light blue and animate continuously inside the remaining portion while the panel is visible. Reduce Motion and Low Power Mode pause effect motion and quota waves.

## Background tasks

Choose **Görevler → Bağla** for an agent. Glint asks for any missing service permission first, then separately asks to add task commands to the provider’s user settings. You can decline task access and keep the quota connection. The settings page explains what stays on this Mac.

- For [Codex](https://learn.chatgpt.com/docs/hooks), review the exact command and events in Glint and choose **Bağla ve izin ver**. **Toplu onay** opens the same review for a pending installation. Glint uses the [Codex app-server batch operation](https://github.com/openai/codex/blob/main/codex-rs/tui/src/hooks_rpc.rs) to approve only new, matching entries and checks the result. Modified, disabled, ambiguous or unsupported entries require review in Codex. Use **Settings → Hooks** or the CLI’s `/hooks` for that fallback.
- [Antigravity](https://antigravity.google/docs/hooks/) loads the global `glint-activity` group for the app and CLI. Its `PreInvocation` and `Stop` handlers are enabled by default. Start a new task after connecting. The CLI lists loaded groups in `/hooks`.
- For Claude Code and Cursor, start a new agent task. Use **Aç** if the desktop app is available. Accept any provider prompts after review. Restart the provider if it has not picked up the settings.
- **Kontrol et** verifies the local configuration without sending a prompt. Use **Onar** to restore missing commands. **Bağlandı** means a task event reached Glint in this run. Standard user profiles are supported. Custom directories and managed policies can override these settings.

| Agent | User settings | Signals used |
| --- | --- | --- |
| [Codex](https://developers.openai.com/codex/hooks/) | `~/.codex/hooks.json` | Start, approval, resumed work, stop, interruption and subagents |
| [Claude Code](https://code.claude.com/docs/en/hooks) | `~/.claude/settings.json` | Turn and subagent activity, approval, completion, error and interruption |
| [Cursor / Grok Build](https://docs.grok.com/build/agents-window/hooks) | `~/.cursor/hooks.json` | Prompt submission, completion, failure and cancellation |
| [Antigravity](https://antigravity.google/docs/hooks/) | `~/.gemini/config/hooks.json` | Model invocation and terminal status |

Glint follows events received while running. A pending approval takes priority over working tasks. Other work remains visible when one task ends. When no work remains, a reported completion or error appears for three seconds. A task without another signal expires after an hour. A stop is only as specific as the agent’s event. General ChatGPT conversations and Grok Bot chats do not gain task events through the shared quota groups. Cursor task tracking does not require a Grok quota.

The local helper receives agent hook payloads that can include private text. Only an event type and temporary identifier digests go to Glint. No screenshot, Accessibility permission, transcript file or provider session token is needed. To remove commands before moving or deleting Glint, choose **Görevler → … → Bağlantıyı kaldır**. Disabling a service revokes processing and clears its tasks. Removal of provider settings is a separate action.

## Data sources

| Service | Quota source |
| --- | --- |
| ChatGPT | Signed Codex app-server, including the helper bundled with ChatGPT for Mac. Uses account/rateLimits/read. |
| Antigravity | Local Desktop quota summary, with optional fallback to the signed agy usage --json tool |
| Grok | Signed agent-host usage --json, with optional fallback to Grok Bot’s local weekly usage record. |
| Claude | Claude Desktop usage cache, Claude Code status line, or optional online `/usage` fallback |

Glint shows one quota per group and tracks focus separately. [OpenAI shared usage](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits) depends on the plan and rollout. [Cursor and Grok](https://cursor.com/en-US/pricing) share included Grok usage on eligible plans. The panel shows the quota from the selected source. A different desktop account, separate model limit or third-party charge can differ. Glint never adds the two percentages together.

If quota data is unavailable, open the provider's usage page from the panel or **Servisler**. This opens the default browser on request. Glint does not read browser cookies or pages. If only foreground detection was enabled previously, choose **Kota izni** to allow the quota check.

In **Servisler → Grok → Kaynak**, **Otomatik** tries the signed agent-host first, then Grok Bot’s local weekly quota. **Yalnızca CLI** and **Yalnızca Desktop** restrict access to a single source. Previous permissions remain CLI-only. Glint never starts a sign-in flow. Desktop works without a CLI if Grok Bot has saved a compatible record. It cannot refresh that record itself. Multiple account or team records disable the fallback. A saved measurement can outlive the session that created it. The panel labels the last known quota with its source and time until reset, or for up to 15 minutes without a reset time. Stale readings never drive alerts or the compact percentage.

For Antigravity choose **Servisler → Antigravity → Kaynak**. **Otomatik** asks the running desktop app for its grouped quota first. If unavailable it tries [Google’s signed CLI](https://antigravity.google/docs/cli/commands/usage/) if installed and signed in. **Yalnızca Desktop** works without a CLI and **Yalnızca CLI** skips desktop access. Existing CLI permissions stay CLI-only until you opt in. No installation or sign-in happens automatically.

The Desktop integration uses the app’s local quota service, which can change between releases. Glint checks the registered process and its loopback listener, and does not follow redirects. The panel labels the responding source. Accounts may differ between Desktop and CLI. If both sources are unavailable, the panel shows the last in-memory reading with its time until each known reset. Unknown reset times expire after 15 minutes. Only fresh readings can trigger quota alerts.

Under **Servisler → Claude → Kaynak**, choose **Otomatik**, **Yalnızca Desktop**, **Yalnızca Claude Code** or **Desktop + /usage**. Existing permissions retain their original scope.

- **Otomatik** uses a fresh Desktop record first, then a fresh Claude Code reading if available. The panel names the selected source. Values from the two sources are never added together.
- **Desktop + /usage** requires separate consent. When neither local source is fresh, Glint runs the signed native Claude Code CLI (2.1.340 or later in the 2.1 series) at most once every five minutes while running. The CLI contacts Anthropic using its own login, which may differ from Desktop. Glint reads only session and weekly totals and reset times. No status-line installation is required. Switch sources to stop online checks.
- **Desktop** watches for local cache changes. Glint cannot force Claude to refresh. An absent date, multiple recent workspaces or an incompatible record may leave no usable reading. A single cached reading may still reflect the previous account for up to 15 minutes.
- **Claude Code** uses the [status line](https://code.claude.com/docs/en/statusline). Choose **Servisler → Claude Code bağlantısı → Bağla** to add a command to `~/.claude/settings.json`. An existing status line is preserved. Use **Komutu kopyala** to forward a copy of the input from a custom script and discard Glint’s output. Restart Claude Code in a trusted directory. Availability depends on plan and response data. The same sheet can remove this installation’s command. Task tracking and quotas have independent controls.

## Diagnostics

A live reading expires after 15 minutes or when its quota window ends, whichever comes first. Some sources can show older readings with a timestamp. They do not contribute to the compact percentage or trigger alerts.

Run checks using the installed executable so they use the same permissions as your app. The quota commands can invoke the enabled provider tools. Choose the check you need.

```sh
glint="$HOME/Applications/Glint.app/Contents/MacOS/Glint"
"$glint" --check-limits           # Current windows for ChatGPT, Grok and Antigravity
"$glint" --check-claude-desktop   # Local Claude cache availability
"$glint" --check-grok             # Includes a separate cache check in automatic mode
"$glint" --check-antigravity      # Selected source and current windows
"$glint" --check-tasks            # Configuration for permitted task integrations
"$glint" --check-notifications    # macOS authorization status
```

A count of zero windows means there is no readable current period. A period with zero remaining usage still counts as a window. If a command prints nothing, check the service permissions in **Servisler**.

## Privacy and distribution

See the [privacy note](../PRIVACY.md). Glint has no telemetry, server or account. Provider tools can contact their own services. Glint checks code signatures, signing teams and tool identifiers offline, so unsigned wrappers and unsupported builds may be unavailable. The child environment has a fixed system search path and excludes inherited credentials.

The GitHub source build uses local ad hoc signing with Hardened Runtime. No paid Apple Developer account is needed to build locally. App Sandbox is off. [macOS may block downloaded app bundles](https://support.apple.com/en-us/102445) that lack a verified developer signature or notarization. The community DMG uses the same ad hoc signing as a source build. For a notarized release, sign with Developer ID Application, notarize and staple the ticket. Run `bash script/check_release.sh` against the final app. This preflight never uploads a build. See [Apple’s notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/).
