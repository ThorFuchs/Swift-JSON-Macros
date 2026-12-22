# Contributing

Thank you for helping. Bug reports, documentation fixes and focused improvements to the macros are welcome. Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md); for questions, see [SUPPORT.md](SUPPORT.md).

## Report a problem

Open a [GitHub issue](https://github.com/ThorFuchs/Swift-JSON-Macros/issues/new/choose). The form asks for the package versions from `Package.resolved`, your platform and `swift --version`, and the smallest type or literal that shows the problem. Never include credentials or real customer data. Report security issues privately; see [SECURITY.md](SECURITY.md).

## Make a change

1. Branch from `main` and open a pull request; the template lists the checks below.
2. Add or update a Swift Testing test for any behavior change. A change to generated code needs an expansion test, and a test that compares it with synthesized `Codable` where that exists.
3. Run `swift test` and `Scripts/build_site.py` (website, examples and DocC; warnings are errors).
4. Update the doc comments, the DocC guides and the README when behavior changes.
5. Update `CHANGELOG.md` under "Unreleased".

The maintainer tags releases; see [RELEASING.md](RELEASING.md).
