<h1 align="center">Curfew</h1>

<p align="center">
  <b>Block distracting websites.</b><br>
  A modern, native take on <a href="https://selfcontrolapp.com">SelfControl</a>.
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Add block in light and dark mode: the Social and Video groups are chosen, Social is open with twitter.com left out of this block, and a duration of 1 hour 30 minutes" width="860">
</p>

Blocked websites won't be accessible, even if you quit Curfew or restart your Mac. There's no way to end a block early.

## Features

### Ad-hoc blocking

Press **Add block**, choose groups of websites or type your own, pick a duration, and press **Block**. Open a group to leave a website out of this one block: the group keeps it for next time.

Click a running block to add websites to it or make it longer. A block never gets shorter and never loses a website.

### Scheduled blocking

Block websites automatically: you can set up a schedule, so specific websites will be inaccessible at specific times during the week. Its websites are chosen as in Add block, and a schedule follows later changes to its groups. While a block is on, the Active tab also lists the schedules that start blocking within the hour.

<p align="center">
  <img src="docs/images/schedules.png" alt="The Schedules tab with a nightly Social schedule that is blocking, a weekday Deep work schedule and a paused Weekend mornings schedule" width="420">
  <img src="docs/images/schedule-editor.png" alt="Editing a schedule: name, the Social and Video groups and two more websites, days of the week and a from and to time" width="390">
</p>

### Keyboard

Everything above works without a mouse:

- **⌘1**, **⌘2** and **⌘3** switch between Active, Schedules and Groups. **⌘N** adds a block, schedule or group.
- **Tab** moves between fields. In a row of choices, such as the days of a schedule or the groups, the arrow keys move and **Space** chooses.
- In a list of websites, press **Return** to change the selected one and **Delete** to remove it. In Add block and in a schedule, **→** and **←** open and close a group.
- **Return** saves a schedule or group, and on the duration starts a block. In the list of running blocks, it opens the one the arrow keys are on. **Escape** cancels.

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

## Good to know

- **A block can't be ended early.** That's the point. Start with a short one to test it out.
- Blocks apply to every browser and app on the Mac.
- Blocking works by IP address, so other websites hosted on the same server can inadvertently become unreachable too.

## Credits

Curfew is inspired by [SelfControl](https://github.com/SelfControlApp/selfcontrol). SelfControl's approach of combining the hosts file with firewall rules is the foundation of how Curfew blocks websites. Curfew is a separate implementation in Swift and contains no SelfControl code.

## License

Curfew is released under the [MIT License](LICENSE).
