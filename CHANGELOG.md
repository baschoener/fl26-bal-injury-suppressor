# Changelog

## 0.9.0-beta - 2026-08-30

- Added pseudorandom pass/suppress gating for the two observed in-match injury-commit paths.
- Added `pass_percent`, `enabled`, and `show_overlay` configuration.
- Added shared event, pass, suppression, and last-roll overlay telemetry.
- Added wide exact-build signature guards and absolute x64 trampolines.
- Added protected two-site installation with verified rollback after an injected partial-write failure.
- Added strict fail-closed configuration validation for booleans and integer percentages from 0 to 100.
- Added a bounded, hash-guarded, section-aware installer, legacy-entry/configuration migration, backups, and a reversible disable script.
- Documented match-wide scope, first-suppression immunity behavior, restart requirements, and current validation limits.
- Prepared the public beta repository and release archive under the Baschoener author identity and MIT License.

This is a beta release candidate. No standalone PES 2021 compatibility is claimed.
