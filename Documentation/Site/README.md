# Documentation website

`Scripts/build_site.py` turns this folder, the DocC catalogs and the checked examples into the site on GitHub Pages.

| File | What it holds |
|---|---|
| `index.html` | The landing page of this package, with `{{placeholders}}` for versions, links and observed outputs |
| `site.json` | This package's name, navigation, release lines, catalogs, examples and addresses that must stay |
| `site.css`, `site.js`, `favicon.svg`, `theme-settings.json`, `family.json` and `Scripts/build_site.py` | Shared by [Swift-JSON-Macros](https://github.com/ThorFuchs/Swift-JSON-Macros), [Swift-JSON-Vapor](https://github.com/ThorFuchs/Swift-JSON-Vapor) and [Swift-JSON-Hummingbird](https://github.com/ThorFuchs/Swift-JSON-Hummingbird). Copy a change to all three. |

The design comes from the [Swift JSON](https://thorfuchs.github.io/Swift-JSON/) site.

## Build and look at it

Needs Swift 6.4, Python 3.9 or later and the release tags (`git fetch --tags`).

```sh
Scripts/build_site.py            # writes .build/site and checks it
Scripts/build_site.py --serve    # the same, then serves it on localhost:8770
Scripts/build_site.py --record   # accepts changed example outputs; review the diff
```

Every pull request keeps its site as the artifact `documentation-preview`. To look at it, unpack the tar file into an empty folder named `Swift-JSON-Macros`, run `python3 -m http.server` in the folder above it and open `http://localhost:8000/Swift-JSON-Macros/`.

## What the build checks

- Every example is compiled and run. A changed output fails the build.
- DocC warnings are errors.
- Every local link, every placeholder and every address listed under `keep` in `site.json` must exist.

## Which version it documents

The site documents the newest stable release of each release line, or the newest beta while a line has no stable release. When the code in `Package.swift` or under `Sources` differs from that release, the build is a preview: it says so on every page, and the workflow does not publish it. Changes to comments, guides, examples and the design are published with the next push to `main`. After a release the workflow runs again on `main` by itself.
