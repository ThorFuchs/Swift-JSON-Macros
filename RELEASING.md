# Releasing

Releases are tagged by the maintainer. CI never creates tags or releases.

1. **Prepare.** In a pull request: move the changelog's "Unreleased" entries under the new version and date, and update the version in README.md and in the DocC "Getting started" guide.
2. **Merge.** Merge the pull request after CI is green: Linux on x86_64, arm64 and Swift 6.2.3, and Documentation / build.
3. **Tag.** Create an annotated tag on the merge commit, without a `v` prefix:

   ```sh
   git fetch origin
   git tag -a <version> origin/main -m "Swift-JSON-Macros <version>"
   git push origin <version>
   ```

4. **Publish.** Create the GitHub release with the changelog entry as its notes. Mark betas as pre-releases.
5. **Website.** Publishing the release starts the Documentation workflow on `main`, which moves the [website](https://thorfuchs.github.io/Swift-JSON-Macros/) to the new version. Until then the last site stays online.
6. **Verify.** Resolve the tag from a fresh SwiftPM package with `from: "<version>"` and build it.

The major version follows Swift-JSON: `2.x` works with Swift-JSON 2.
