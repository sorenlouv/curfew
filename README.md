<h1 align="center">Curfew</h1>

<p align="center">
  <b>Block distracting websites on your Mac, right now or on a schedule.</b><br>
  A modern, native take on <a href="https://selfcontrolapp.com">SelfControl</a>.
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Curfew's Now tab in light and dark mode: pick website groups, choose a duration, press Block" width="860">
</p>

Pick the websites you want to stay away from, choose how long, and press **Block**. Until the time is up, those sites won't load in any browser, even if you quit Curfew or restart your Mac. There's no button to end a block early.

## Features

### Block in one click

Choose one or more website groups, set the slider anywhere from 5 minutes to 24 hours, and press the button. Curfew remembers your last choice, so next time it's a single click.

### Schedules

Let websites block themselves: social media every night, YouTube during work hours, the news on weekend mornings. Pick the days and a time range and Curfew handles the rest, through restarts and sleep. Pause a schedule with its switch.

<p align="center">
  <img src="docs/images/schedules.png" alt="The Schedules tab with a nightly Social schedule that is blocking, a weekday Deep work schedule and a paused Weekend mornings schedule" width="420">
  <img src="docs/images/schedule-editor.png" alt="Editing a schedule: name, websites, days of the week and a from and to time" width="390">
</p>

### Website groups

Keep websites in named groups like *Social*, *News* or *Video* and block any mix of them at once. Create and edit groups right in the app: type one site per line, or paste a link and Curfew keeps just the address. No blocklist files to import or export.

<p align="center">
  <img src="docs/images/groups.png" alt="The website groups list: Social, News, Video and Shopping" width="390">
  <img src="docs/images/blocking.png" alt="The Now tab while blocking, with a countdown for each block" width="420">
</p>

### See what's blocked

While a block runs, Curfew shows a countdown and the end time for each one. Want to block more? Add another block on top.

### At home on your Mac

Curfew is written in SwiftUI for macOS 14 and later, in light and dark mode.

## Curfew compared with SelfControl

Curfew blocks websites the same way SelfControl does, so it's just as hard to get around. What's different is everything around it:

|                   | Curfew                                        | SelfControl                                                  |
| ----------------- | --------------------------------------------- | ------------------------------------------------------------ |
| Schedules         | Built in: pick days and times                 | Not built in; needs third-party scripts                      |
| Lists of websites | Named groups, edited in the app               | One blocklist; switch lists by importing and exporting files |
| Several blocks    | Side by side, each with its own end time      | One block at a time                                          |
| Interface         | Modern SwiftUI, light and dark mode           | Classic AppKit                                               |

## Install

Curfew needs macOS 14 Sonoma or later.

**[Download Curfew.pkg](https://github.com/sorenlouv/curfew/releases/latest/download/Curfew.pkg)** (Apple silicon) and open it. The installer asks for an administrator password once, to set up the background helper that applies blocks. Then open **Curfew** from Applications.

The package isn't notarized by Apple yet, so macOS warns you the first time. The [release notes](https://github.com/sorenlouv/curfew/releases/latest) explain how to open it anyway.

### Build from source

On an Intel Mac, or if you'd rather build it yourself, you need Xcode or the Swift 5.9 toolchain:

```bash
git clone https://github.com/sorenlouv/curfew.git
cd curfew
bash scripts/package.sh
open dist/Curfew.pkg
```

### First run

Curfew comes with one schedule, **Social**, which blocks Reddit and X every night from 23:00 to 07:00. Pause or delete it in the Schedules tab.

## Good to know

- **A block can't be ended early.** That's the point. Start with a short one.
- Blocks apply to every browser and app on the Mac.
- A VPN, a proxy or iCloud Private Relay can get around a block, and pages that are already open may stay visible.
- Blocking works by address, so another website hosted at the same address can be unreachable during a block too.

Curious how it works under the hood, or want to uninstall? See [How Curfew works](docs/how-it-works.md).

## Credits

Curfew is inspired by [SelfControl](https://github.com/SelfControlApp/selfcontrol) by Charlie Stigler, Steve Lambert and contributors. SelfControl's approach of combining the hosts file with firewall rules is the foundation of how Curfew blocks websites. Curfew is a separate implementation in Swift and contains no SelfControl code. If Curfew helps you, give SelfControl a star too.

## License

Curfew is released under the [MIT License](LICENSE).
