# Curfew

Curfew blocks distracting websites on a Mac, ad hoc or on a schedule. It is a modern, native take on SelfControl. Keep these in mind when you add a feature:

- **A block is a commitment.** Once a block starts, nothing can end, shorten or loosen it. That is the point, so ask the maintainer before changing it.
- **The opponent is impulse, not an attacker.** Blocking should be as hard to get around as SelfControl's, but perfect security is not the goal.
- **Simpler than SelfControl.** Schedules and website groups are built into the app. A fresh install blocks nothing, and nobody should need the README to use it.
- **Clean and native.** Each screen has one primary action, the copy is short and plain, and the main flows work from the keyboard.

Every public release gets a new version: bump it with `scripts/bump-version.sh` and follow [docs/releasing.md](docs/releasing.md). The repository gate is `scripts/verify.sh`.

Install every change that lands on `main`, so the Curfew on this Mac is always the latest. Once it has landed, build the package in a clean worktree at `main` with `bash scripts/package.sh` and open `dist/Curfew.pkg`. Only the user can enter the administrator password the installer asks for. The install is done when `plutil -extract CurfewRevision raw /Applications/Curfew.app/Contents/Info.plist` prints the commit of `main`.
