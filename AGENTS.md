# Curfew

- Every public release gets a new version. Before publishing a release, bump the version with `scripts/bump-version.sh` and follow [docs/releasing.md](docs/releasing.md). Never publish a package whose version has been released before.
- The repository gate is `scripts/verify.sh`: tests, the installer package build, and `git diff --check`.
