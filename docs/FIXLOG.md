# Fix log

## Snapshot runs stalled for minutes
Symptom: `tools/snap.sh` sat 9+ minutes between pages, or wrote nothing.
Cause: startup ran only from the menu bar label's `.task`, which never runs if the
menu bar has no room to draw the item. App Nap also stretched a background
app's `Task.sleep`. (The Mac's load average was also 47 from system daemons, which
made it worse.)
Fix: test runs (APP_STORE set) open the Dashboard, whose `.task` also calls
`Startup.run` (once). Snapshot mode holds a `beginActivity(.userInitiated, .latencyCritical)`.
Rule: never start app work only from a menu bar label; give test modes a window that always appears.

## Snapshots caught the wrong window or a thumbnail
Symptom: settings-*.png showed the Dashboard; some PNGs were Stage Manager's small tilted thumbnail.
Cause: windows were found by title, but the Dashboard's title follows its page ("Projects").
Stage Manager sometimes hands screencapture its strip thumbnail.
Fix: find windows by their SwiftUI identifier (scene id prefix, "Settings" for Settings), and
retry a capture narrower than the window's backing width.
Rule: never find a SwiftUI window by title; check each capture's pixel width.

## The Dashboard flashed "No Claude Code Activity Yet"
Symptom: the Overview showed its empty state for a moment before the charts.
Cause: the empty state checked "logs were read" (service-wide) while the page's own data had not loaded yet.
Fix: `DashboardData.loaded`; the empty state needs loaded && no activity.
Rule: decide an empty state from the view's own loaded data, never from a global "has read" flag.

## Summarize said "Claude Code gave no answer" instead of the real error
Symptom: when Claude Code failed (limit reached, not logged in), the row showed a generic message.
Cause: an empty stdout was parsed into a generic error, which won over stderr's first line.
Fix: `SummaryReply.parse` returns no error for empty output; the caller then uses stderr.
Rule: when a CLI fails, show stderr's own words unless stdout carries a structured error.

## The first test Alert was refused
Symptom: `--test-alert` printed "not allowed"; `requestAuthorization` failed with "Notifications are not allowed for this application".
Cause: the first permission prompt was dismissed or declined, so macOS marked Kakeibo as denied and never asks again.
Fix: the user turned on "Allow notifications" for Kakeibo in System Settings > Notifications; Settings > Alerts shows
"Open Notifications…" when permission is denied, and "Send Test Alert" checks the path end to end.
Rule: after a denied notification prompt, send people to System Settings; the app can't ask again.

## Reset times read 4:52 PM as "04:52"
Symptom: "Resets Thu 04:52" for a weekly reset at 4:52 PM, in the popover, Dashboard, Alerts, and CLI.
Cause: `ResetText.short` formatted the hour as two digits with AM/PM omitted, which is a 12-hour clock.
Fix: use the Mac's own time style (`.hour().minute()`), so it reads "Thu 4:52 PM" (or "Thu 16:52").
Rule: never omit AM/PM from a 12-hour time; use the locale's time style instead of a fixed pattern.

## The popover opened with a focus ring on "+2 more"
Symptom: a blue focus ring around the first button in the popover as soon as it opened (seen in the README hero).
Cause: the popover's window made its first focusable control key on open.
Fix: `.noInitialFocus()` on `PopoverView`, like every other window; Tab still moves focus.
Rule: every window and popover opens with no initial focus.

## "Your Claude Code login expired. Run claude in Terminal…" after every quiet stretch
Symptom: after hours without Claude Code (overnight), the popover said the login expired and offered Open Terminal.
Cause: Claude Code's access token lasts about 8 hours and only Claude Code renews it, when it runs. Kakeibo read
an expired token as a lost login. The login itself was fine; signing in again was never needed.
Fix: on an expired token (or a 401), Kakeibo runs `claude auth status` (no tokens spent, at most every 10 minutes)
and reads the Keychain again. Until it is renewed it keeps the last reading and says limits update when Claude Code
runs; Open Terminal is only for a real sign-out. Settings shows "Waiting for Claude Code".
Rule: tell an expired token apart from a sign-out; never send people to sign in when the app that owns the login renews it.

## Limits still froze for 9 hours after the 0.3.2 fix
Symptom: "Showing limits from 8:32 AM. They update the next time Claude Code runs…" all day, while Claude Code was busy.
Cause: two wrong guesses in 0.3.2. The desktop app's Claude Code keeps its own login and never renews the Keychain
token Kakeibo reads; and `claude auth status` only reads the login, it does not renew an expired token. Kakeibo ran it
every 10 minutes for 9 hours with no effect.
Fix: renew with one tiny real call (`claude -p`, Haiku, no tools, no MCP, no session file: about 1,000 tokens), at most
every 30 minutes and only while the token is expired. Claude Code renews the token before any request.
Rule: verify a side effect (here, a renewed token) on the real failure before shipping a fix that depends on it.

## "Check for Updates" failed on the Mac that made the release
Symptom: updating to 0.3.3 from Settings > About ended in an error; the update itself was fine (checksum, EdDSA
signature, and code signature all verified).
Cause: `tools/release.sh` installs the release build over `~/Applications/Kakeibo.app` while an older Kakeibo keeps
running from the replaced bundle. That copy offered 0.3.3, but the app on disk already was 0.3.3, and Sparkle refused.
Only the release Mac can get into this state.
Fix: `release.sh` builds with `--open`, restarting Kakeibo on the new build. Quitting and reopening fixed it here.
Rule: never leave an app running on a bundle that was replaced under it; restart it after installing.

## Notifications showed a blue placeholder icon
Symptom: Alerts showed the template's blue default icon, not Kakeibo's 家 icon.
Cause: Kakeibo first got notification permission before it had its own icon, and the notification service
(`usernoted`) kept that icon in its cache.
Fix: restarted `usernoted` and `NotificationCenter` and re-registered the app with `lsregister -f`. Alerts also carry
an ensō picture now (`AlertArt`), the one part of a notification an app can style.
Rule: after an app's icon changes, restart `usernoted` once so notifications pick it up.

## Keychain password prompt every few hours
Symptom: macOS asked for the Keychain password for "Claude Code-credentials" about
every 12 hours, even after Always Allow.
Cause: Kakeibo read the item directly (`SecItemCopyMatching`), so it needed its own
entry in the item's access list. That list still named the old
`~/Applications/Kakeibo.app` after the move to /Applications, and Always Allow did
not survive Claude Code rewriting the item with each new token.
Fix: `ClaudeLogin.read()` runs `/usr/bin/security find-generic-password -w`, as Claude
Code does; the item trusts that tool, so no prompt. It runs off the main thread.
Rule: read another app's Keychain item the way that app reads it; never rely on an
access-list entry the owning app can rewrite.

## Claude Code's login was emptied and Kakeibo said "sign in"
Symptom: the popover asked to sign in to Claude Code; `claude auth status` said
`loggedIn: false` while the desktop app's Claude Code kept working.
Cause: not found. The Keychain item kept its fields but its access and refresh
tokens were emptied (2026-12-11 00:36 local), though the refresh token was valid
until 2026-12-22. Limits had already stopped updating 13 hours earlier. The desktop
app signs in on its own, so only the CLI login was gone. A suspect, unproven:
`renewLogin` terminates `claude` after 60 seconds, which could cut a token refresh
in half.
Fix: signing in again with `claude auth login` restored limits at once. Then, for the
suspect: `ClaudeCLI.renewLogin` still waits up to 60 seconds but never stops `claude`,
and never starts a second renewal while one runs (self-test check).
Rule: never kill a process that may be writing credentials; stop waiting for it instead.
When Kakeibo says "sign in", check `claude auth status` first.
