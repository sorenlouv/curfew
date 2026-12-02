# Curfew

Curfew is a native macOS 14+ app for ad hoc and weekly website blocks. Install **Curfew.pkg**, then open **Curfew** from Applications. Installer asks for administrator authorization to set up the bundled launch daemon. Installation enables the daily Social schedule, including any remaining portion of its current window. The package builds for the Mac's architecture.

Curfew was called Site Hours until December 2, 2026. Installing Curfew over Site Hours carries the schedules, running blocks, groups and last duration over. The installer stops the Site Hours helper, moves its state to the Curfew folder, removes its firewall rules, the app and its launch files, and the Curfew helper replaces the old hosts-file section. The validation notes below predate the rename.

## Using the app

- The **Now** tab starts a block. Choose one or more groups of websites, set the duration and press the one button, which states the duration, for example **Block for 30 min**. Several groups start as one block that covers all of their websites. The app remembers the last choice and duration.
- Groups are yours to change. Social (reddit.com, x.com, twitter.com) and News (politiken.dk, berlingske.dk, dr.dk, ekstrabladet.dk, bt.dk) are only the starting set. The plus button after the groups adds one. **Edit**, beside it, is always shown and opens the list of every group, where a group is changed, deleted or added. Websites are entered one per line or separated by commas, and a pasted address such as `https://x.com/home` is reduced to its hostname. Groups are kept in the app's preferences. Editing a group does not change a running block or a schedule.
- The duration slider is finer where short blocks are chosen: 5-minute steps up to 1 hour, 15-minute steps up to 4 hours, then hourly up to 24 hours. It has no tick marks. The labels 15 min, 1 h, 4 h and 24 h mark the scale, and clicking one jumps to it. Arrow keys move one step. The end time updates as you adjust it.
- While something is blocked, Now shows each block with a countdown and its end time. **Block more websites** adds an overlapping block. A block cannot be ended early.
- In **Schedules**, click a row to edit or delete a schedule, use its switch to pause or resume it, and press **New schedule** to add one. A schedule has a name, websites, days and a From and To time. Days refer to the local start day. Each row shows the next start or the end of the running block.
- **Social** is the schedule created at installation. It runs every day from 23:00 through 07:00 local time and covers reddit.com, old.reddit.com, twitter.com, x.com and common aliases including www, mobile and the old/new Reddit interfaces.

## Scheduling and enforcement

The root launch daemon is the sole writer. It serializes requests from the SwiftUI app over XPC. Each occurrence snapshots its expanded hostnames, start and absolute expiry into an atomically replaced state file under `/private/var/db/dk.sorenlouv.Curfew`. A session survives edits, pause, deletion, GUI exit and restart. The helper reconciles the union of active snapshots before replying. An interrupted write to the hosts file is retried from committed state. The seeded schedule is created only on first initialization. If the state file cannot be decoded, the helper keeps a copy beside it as `state.json.unreadable`, continues with every schedule and session that still decodes, and reports this once.

Windows include their start and exclude their end. Calendar end times follow local civil time, including on 23- and 25-hour days. An end at or before the start belongs to the next local day. Durations use elapsed minutes. A missing clock time advances to the first valid time, and a repeated time uses its first occurrence. A window that collapses entirely inside a spring-forward gap is skipped. Creation, edits and resumption take effect at the next applicable start.

Launchd starts the helper at boot and restarts it on failure. Wall-clock deadlines track the next boundary. A reconciliation every 30 seconds also covers clock or time-zone changes. A file watcher reconciles at once when the hosts file is edited, replaced or deleted. A late start or wake computes all still-open occurrences and preserves their original expiry. Waking at 06:45 therefore enforces 15 minutes of Social. Waking after 07:00 skips the previous night's window.

Blocks are enforced in two layers, as in SelfControl.

The helper writes IPv4 and IPv6 sink entries in its own marked section of `/private/etc/hosts` and refreshes the system DNS cache on changes. Ordinary sites cover the entered hostname and its www counterpart. The Social domains have additional explicit aliases. A section whose markers were edited, duplicated or partly deleted is removed and written again, and other lines in the file are kept. A deleted hosts file is recreated during a block.

The helper also loads packet-filter rules that reject outgoing TCP and UDP to the addresses the blocked names resolve to. This ends connections that were open when the block started and covers software that skips the hosts file. Names are resolved with `dig`, which asks DNS directly, every five minutes, and the answers accumulate for the length of the block. Only public addresses are blocked. The rules live in the anchor `com.apple/dk.sorenlouv.Curfew`, which the stock `/etc/pf.conf` already evaluates, so the main ruleset is never edited or reloaded. The helper holds its own pf enable reference, reloads the rules every 30 seconds, and removes them when the last block ends. A firewall failure is shown as a warning and leaves the hosts entries in force.

Blocking by address has a cost: another site served from the same address is unreachable for the length of the block. Traffic through a VPN, a proxy or iCloud Private Relay reaches neither layer, and cached content stays readable. This is a personal focus tool.

The local Installer package contains the app with its helper and places an identical helper executable in `/Library/PrivilegedHelperTools` so root never executes code from a movable GUI bundle. The root-owned launchd plist pins the exact app code hash. XPC accepts the signed build from the current console user. Rebuilding the GUI requires reinstalling the matching package. A copy of the app that is open during installation is the previous build, which the new helper refuses, so the installer closes it and opens the new build. Local builds use ad hoc signatures by default. Set `SIGNING_IDENTITY` to an available code-signing identity when building with one.

## Build and verification

Run `bash scripts/verify.sh` from the linked task worktree with Xcode or a compatible macOS Swift toolchain. This runs the isolated Swift tests, builds the release app and installer, verifies signatures, and expands the installer to check its launch configuration and helper. Build outputs are in `dist/`. The gate operates on disposable hosts files and an anonymous XPC listener.

The Copenhagen test clock exercises the following transitions on December 1–2, 2026.

| Local time | News | Social |
| --- | --- | --- |
| 22:50 | Blocked for 30 minutes | Available |
| 23:00 | Blocked | Blocked |
| 23:20 | Available | Blocked |
| 06:59:59 | Available | Blocked |
| 07:00 | Available | Available |

Tests also cover a shared hostname across sessions, edits and deletion during a block, pause and resume, both DST transitions, missed starts, independent helper restarts, invalid inputs, preservation of unrelated hosts-file content, repair of damaged markers, a deleted hosts file, the file watcher, and recovery from an unreadable state file. The firewall tests run against a recorded `pfctl` and pass the generated rules through a dry run of the real parser. `SITE_HOURS_LIVE_DNS=1 swift test --filter LiveLookup` checks the DNS lookup against the network. `SCREENSHOT_DIR=/path/to/folder swift test --filter Screenshot` renders every screen of the app to PNG files, in light and dark, without a helper or an installed build.

The firewall layer has not yet been exercised as root on an installed build. After installing, start a block and run `sudo pfctl -a com.apple/dk.sorenlouv.Curfew -s rules` to see the loaded rule. The validation below predates it.

On December 1, 2026, the installed release was tested on macOS with a two-minute Block Now session for tv2.dk and an overlapping four-minute session for reddit.com. Fresh WebKit and direct HTTPS requests failed for both during the overlap. The app was quit and its launch daemon restarted while both blocks were active. At the first expiry, TV 2 loaded in Chrome and WebKit while Reddit still refused connections. An unrelated HTTPS control remained reachable.

At the second expiry, both sites returned HTTP 200 in WebKit and the system hosts file matched its original SHA-256 checksum. Launching Curfew from Raycast showed zero active blocks and the enabled Social schedule with its next start at 23:00.

For subsequent changes, start a dedicated linked worktree, commit there, and run `~/dev/clis/hooks/dev-worktree.py land -- bash scripts/verify.sh` from that worktree to gate and fast-forward local main.

## SelfControl source review

Reviewed SelfControl commit `34774c413013f903dce00c4f5cb17bc8d3a3c273`. Its hosts-file blocker uses a marked section and dual-stack sink entries. Its block manager expands related hostnames and its packet-filter backend installs rules for resolved addresses. Its daemon watches the hosts file and re-adds rules that were removed. Curfew implements both techniques in Swift with separate markers, its own packet-filter anchor and a union of independent session snapshots. It uses no SelfControl binaries or libraries. [HostFileBlocker.m](https://github.com/SelfControlApp/selfcontrol/blob/34774c413013f903dce00c4f5cb17bc8d3a3c273/Block%20Management/HostFileBlocker.m) · [BlockManager.m](https://github.com/SelfControlApp/selfcontrol/blob/34774c413013f903dce00c4f5cb17bc8d3a3c273/Block%20Management/BlockManager.m) · [PacketFilter.m](https://github.com/SelfControlApp/selfcontrol/blob/34774c413013f903dce00c4f5cb17bc8d3a3c273/Block%20Management/PacketFilter.m)

## Removal

Pause all schedules and wait for Active blocks to empty before unloading the helper. At that point the helper has removed its hosts entries and firewall rules. Then an administrator can use `sudo launchctl bootout system/dk.sorenlouv.Curfew.helper` and remove the app, `/Library/LaunchDaemons/dk.sorenlouv.Curfew.helper.plist` and `/Library/PrivilegedHelperTools/dk.sorenlouv.Curfew.helper`. The private state directory can be retained for reinstallation or removed to reset the schedules.
