# Working in Swift-JSON-Macros

Macros for [Swift-JSON](https://github.com/ThorFuchs/Swift-JSON): `@JSONCodable` and `@JSONName` generate `JSONDecodable`/`JSONEncodable` conformances, `@JSONSchema` describes types as JSON Schema, `#json` checks JSON literals and `#jsonPath` checks JSONPath queries while compiling.

## Build and test

```sh
swift test
Scripts/build_site.py      # website, examples and DocC; warnings are errors
```

A change is done when its tests exist, both commands pass and CI is green. Do not create evidence folders, dossiers, receipts or manifests; CI and tests are the evidence.

## Rules

- **Package boundary:** three library products, `JSONMacros`, `JSONPathMacros` and `JSONSchemaMacros`; direct dependencies are Swift-JSON and swift-syntax only. swift-syntax stays out of Swift-JSON itself; that is why this package exists.
- **Versions:** depend on version ranges, not exact pins. Keep the swift-syntax range wide, so that applications can use other macro packages too.
- **Same as Codable:** accepted input, errors, coding paths and written bytes match Swift-JSON's `Codable` path. Every difference is a compile error or is listed in the "Coming from Codable" guide.
- **Generated code:** explicit types, no force unwraps on input, no retroactive conformances. Macro `names:` must list exact names.
- **Underscored names** such as `_JSONMacroSupport` are public only for generated code and are not API.
- **Documentation:** every public symbol has a doc comment. The website and its checked programs are described in [Documentation/Site](Documentation/Site/README.md); its shared files are the same in Swift-JSON-Vapor and Swift-JSON-Hummingbird.
- **Versioning:** SemVer tags without `v` prefix; the major follows Swift-JSON.
- **Owner approval:** don't push to `main`, tag or publish without the owner's approval.
