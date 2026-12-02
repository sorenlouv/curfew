# Curfew

Curfew is a macOS app that blocks distracting websites, ad hoc or on a schedule. It started as a Swift rewrite of [SelfControl](https://github.com/SelfControlApp/selfcontrol) for the maintainer's own use, mostly to keep Reddit and X out of their evenings, and is now open source. These notes explain what the product is for, so that when you add a feature you can make the calls the maintainer would make.

## Product intent

- **A block is a commitment.** Once it starts it runs to the end: there is no stop button, and it survives quitting the app and restarting the Mac. Editing, pausing or deleting a schedule takes effect at its next start, so it never weakens a block that is running. Ask the maintainer before adding anything that would end, shorten or loosen a running block. Pausing a schedule just before it starts is still easy; whether to add friction there is undecided.
- **The opponent is the user's own impulse, not a determined attacker.** Blocking must be at least as hard to get around as SelfControl's (hosts file plus firewall, repaired when tampered with), so that undoing a block costs more effort than the urge is worth. Traffic through a VPN, a proxy or iCloud Private Relay is an accepted gap, and so is blocking other sites that share an address. [docs/how-it-works.md](docs/how-it-works.md) explains the mechanism.
- **Why Curfew over SelfControl:** schedules are built in, website groups live in the app (no blocklist files, no import or export), and the UI is modern and native. New features should strengthen these three.
- **Safe without reading anything.** A fresh install blocks nothing, and the app must make clear what will happen without the README.

## UI

The maintainer cares about how Curfew looks and feels as much as how well it blocks.

- Each screen has one primary action where possible, and its label states the result ("Block for 1 h").
- The common path stays short: on the Now tab, pick groups or type a website, set a duration, press Block. Management, such as editing groups, lives in its own tab so the Now tab stays clean. Groups are for ad hoc blocks; a schedule keeps its own list of websites.
- Prefer native macOS controls. A custom control is fine when it is clearly better, like the non-linear duration slider or the day track, but it then needs keyboard and VoiceOver support.
- The main flows work from the keyboard alone: Tab moves through the fields and Return submits.
- Spacing and alignment are deliberate, nothing is cluttered, and changes of state animate smoothly, in light and dark mode.
- Copy is short, plain and literal ("Block websites", "Add website"). When a screen is unclear, fix the screen instead of adding text that explains it.

## Working in this repo

- For a new screen or control, the maintainer usually wants to pick from rendered options with your recommendation. When they have already described the design, build it.
- To see the UI, render it with `SCREENSHOT_DIR=/path swift test --filter Screenshot` and look at the PNGs. After a visible change, re-render the README images with `README_IMAGES=1 swift test --filter testRenderReadmeImages`.
- The helper trusts only the build it was installed with, so every rebuild must be reinstalled from `dist/Curfew.pkg`. Installing needs an administrator password, so give the maintainer the command to run.
- The README is for users: short, with screenshots. Implementation detail goes in [docs/how-it-works.md](docs/how-it-works.md).
- Every public release gets a new version. Before publishing a release, bump the version with `scripts/bump-version.sh` and follow [docs/releasing.md](docs/releasing.md). Never publish a package whose version has been released before.
- The repository gate is `scripts/verify.sh`: tests, the installer package build, and `git diff --check`.
