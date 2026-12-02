# Releasing Curfew

Every public release gets a new version, so a copy of Curfew can always be traced to its release. **About Curfew** shows the version together with the commit the app was built from, for example *Version 1.1 (21e8e5c)*.

The version is kept in one place, `Packaging/Info.plist`. The installer package takes its version from there.

## Steps

1. **Choose the version.** Raise the minor version for new features (1.0 to 1.1) and the patch version for fixes only (1.1 to 1.1.1). Check that the version hasn't been released yet:

   ```bash
   gh release list -R sorenlouv/curfew
   ```

2. **Bump it.** The script sets the version, raises the build number by one, and refuses a version that isn't newer than the current one:

   ```bash
   scripts/bump-version.sh 1.1
   ```

   Commit the change on its own, as *Release 1.1*, and land it like any other change.

3. **Build the package** from that commit, with no uncommitted changes:

   ```bash
   bash scripts/package.sh
   ```

   `dist/Curfew.pkg` is the release download. Its app shows *Version 1.1* with the release commit in **About Curfew**. A build with uncommitted changes shows the commit followed by `-dirty`, and should not be released.

4. **Publish the release.** Push the release commit to GitHub, then create the release `v1.1` at that commit with `dist/Curfew.pkg` attached. Start the notes with what changed since the previous release, and carry over its install notes: the administrator password, Apple silicon only, how to open a package that isn't notarized, and the SHA-256 of `Curfew.pkg` (`shasum -a 256 dist/Curfew.pkg`).
