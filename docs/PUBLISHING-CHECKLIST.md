# Publishing checklist

This checklist separates the confirmed public-beta baseline from follow-up testing required before a stable release. Unchecked live-behavior items remain disclosed beta limitations.

## Identity and rights

- [x] Choose the public author/maintainer name or handle: Baschoener.
- [x] Choose the public source and redistribution license: MIT.
- [x] Replace the pre-publication license notice with the MIT License.
- [x] Confirm the final credit wording and GitHub Issues support channel.
- [x] Confirm that no game, Sider, or third-party binary is included.

## Live behavior

- [x] Confirm Sider initialization and overlay on the exact fixed runtime installed from the release package.
- [ ] Test one recoverable event that passes on the exact packaged source.
- [ ] Test one recoverable event that is suppressed on the exact packaged source.
- [ ] Test the serious/forced-substitution path on the exact packaged source.
- [ ] Test `pass_percent = 0` in a fresh game process.
- [ ] Test `pass_percent = 100` in a fresh game process.
- [ ] Confirm the post-match unavailable-days result for a passed injury.
- [ ] Confirm no unavailable-days result for a suppressed injury.
- [ ] Record whether first suppression still produces rest-of-match immunity.

## Installation and rollback

- [x] Install the rebuilt, Sider-compatible `v0.9.0-beta` release archive on the supported live setup; upgrade the recognized candidate and preserve its configuration byte-for-byte.
- [x] Run a fresh automatic install against a clean fixture backed by the exact supported FL26 executable and Sider files.
- [x] Run the installer a second time and confirm it is an idempotent no-op.
- [x] Run `Uninstall.ps1` and confirm only the active entry is removed.
- [ ] Restore `sider.ini.before` from the generated backup once.
- [ ] Test the documented manual installation and removal steps.
- [x] Confirm unsupported executable hashes fail before changing files.
- [x] Confirm a duplicate or conflicting injury module fails closed.

## Release truth

- [x] Update only validation rows actually confirmed by the final archive.
- [x] Keep the match-wide scope warning prominent.
- [x] Keep standalone PES 2021 compatibility explicitly unclaimed.
- [x] Keep the exact executable SHA-256 in the release page.
- [x] Keep other modes and AI-player effects as beta limitations.
- [ ] Add screenshots of the Sider overlay and a clean install result if useful.
- [x] Verify `SHA256SUMS.txt` against the final archive contents.
- [ ] Rebuild and retest after any runtime-file change; increment the version if an already-published artifact changes.
