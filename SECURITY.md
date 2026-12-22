# Security policy

## Reporting a vulnerability

Use GitHub's private vulnerability reporting: [Security → Report a vulnerability](https://github.com/ThorFuchs/Swift-JSON-Macros/security/advisories/new). Do not put exploit details, credentials or real customer data in public issues. Include the package versions from your `Package.resolved`, your platform and `swift --version`, and a minimal generated reproducer.

Reports get best-effort review; there is no guaranteed response time.

If the problem is in Swift-JSON's parser or writer rather than in the generated code, report it to [Swift-JSON](https://github.com/ThorFuchs/Swift-JSON/security) instead.

## Supported versions

Only the latest release gets fixes.

## Scope

The macros run inside the compiler and read only the source they are attached to. The code they generate decodes under Swift-JSON's finite limits. These are logical limits, not a CPU, memory or rate limit, and they do not prevent every denial-of-service attack. Decoding a value successfully does not make its content safe to use in HTML, SQL or a shell.
