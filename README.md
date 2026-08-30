# Football Life 26 BAL Injury Suppressor

**Short name:** FL26 BAL Injury Suppressor

**Version:** 0.9.0-beta

**Author:** [Baschoener](https://github.com/baschoener)

**Status:** Public beta for one exact Football Life 26 executable build

Football Life 26 BAL Injury Suppressor is a runtime-only Sider module for Football Life 26's PES 2021-based gameplay runtime. It is designed to intercept the two in-match injury-commit paths identified during Be a Legend testing: the recoverable/continue-playing path and the serious/forced-substitution path.

The module temporarily patches the running game process. It does **not** modify the `FL_2026.exe` file, EDIT data, or a BAL save on disk.

## Important scope warning

Despite the BAL name, the hooks are **match-wide**, not restricted to the created BAL player. Any player or game mode that reaches either intercepted setter can be affected. BAL behavior has been tested most closely; AI-player and other-mode behavior is not comprehensively validated.

The module covers two observed in-match injury paths. It does not claim to control every possible injury source, including training, scheduled, or other non-match injuries.

## How the probability works

Each intercepted setter call advances one shared xorshift32 pseudorandom state and produces a draw from `0` to `99`. The state is initialized from the CPU timestamp counter on the first intercepted call, so a newly started game process receives a newly seeded sequence.

With the default `pass_percent = 10`:

- rolls `0` through `9` allow the stock injury commit;
- rolls `10` through `99` suppress that commit.

This is a nominal 10% pass chance per intercepted call. It is **not** an every-tenth-event counter, has no pity rule, and does not guarantee an exact 1-in-10 ratio in a short session. Both hook types and all affected players share the same pseudorandom sequence.

In limited BAL testing, suppressing a player's first injury commit sometimes left that player effectively immune to later injury commits for the rest of the match. The engine-side cause is not fully proven, so the observed injury rate can be lower than the configured pass percentage.

## Compatibility

| Component | Tested requirement |
|---|---|
| Game | SP Football Life 2026 |
| Executable version | `FL_2026.exe` `26.2.0.3` |
| Executable SHA-256 | `9EE0C30651E5E3C37E3D308FB8224F5FEA135CD8E929DEE2CDDCA6E041836281` |
| Platform | Windows x64 |
| Sider | `7.3.3` (`7.3.3.0` file version) |

The SHA-256 is the authoritative build identifier; the version label alone is not sufficient. Other Football Life executables and all other Sider versions are untested. The installer refuses any executable hash or Sider file version other than the exact combination above. The module also validates wider byte signatures at both hook sites and fails closed if either does not match.

PES 2021 is mentioned only to describe Football Life 26's technical foundation. This beta does not claim standalone PES 2021 compatibility.

## Download

Use the named ZIP from the [GitHub Releases page](https://github.com/baschoener/fl26-bal-injury-suppressor/releases), not GitHub's automatically generated source-code archive. The release asset is named like:

`FL26-BAL-Injury-Suppressor-v0.9.0-beta.zip`

The release also provides a separate `.zip.sha256` file so the downloaded archive can be verified before installation.

## Automatic installation

1. Fully exit Football Life, Sider, and Cheat Engine.
2. Extract the complete release folder.
3. Right-click `Install.ps1` and choose **Run with PowerShell**, or run:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1
   ```

If auto-detection cannot find a unique compatible installation, supply the game root explicitly:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -GameRoot "C:\Program Files (x86)\SP Football Life 2026"
```

The installer:

- verifies the packaged module hashes;
- verifies the exact supported `FL_2026.exe` hash and Sider 7.3.3 files;
- backs up `SiderAddons\sider.ini` under `SiderAddons\_mod_backups`;
- stages and verifies the module files before enabling them;
- migrates one active legacy `BAL-Injury-Governor` entry if present;
- refuses conflicting, duplicate, or modified target files.

It never scans an entire drive. Unless `-NoElevation` is supplied for controlled testing, a non-administrator launch requests administrative permission before changing the Sider installation.

## Manual installation

1. Fully exit Football Life, Sider, and Cheat Engine.
2. Back up `SiderAddons\sider.ini`.
3. Copy this folder:

   `modules\FL26-BAL-Injury-Suppressor`

   into:

   `Football Life 2026\SiderAddons\modules\FL26-BAL-Injury-Suppressor`

4. Add exactly one active line to the Lua module block in `SiderAddons\sider.ini`:

   ```ini
   lua.module = "FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.lua"
   ```

5. Confirm the active `[sider]` section also contains these prerequisites:

   ```ini
   exe.name = "\FL_2026.exe"
   lua.enabled = 1
   luajit.ext.enabled = 1
   ```

6. Start Football Life normally through its Sider-enabled launcher.

Do not keep the legacy Governor line active beside this module.

## Configuration

Edit:

`SiderAddons\modules\FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.ini`

```ini
enabled = 1
pass_percent = 10
show_overlay = 1
```

- `enabled`: `1` enables the hooks; `0` leaves stock behavior on a fresh process start.
- `pass_percent`: integer from `0` to `100`. `0` suppresses every intercepted commit; `100` passes every intercepted commit to the stock game.
- `show_overlay`: `1` registers the Sider overlay line; `0` hides it.

If the configuration file is missing, the module uses `enabled = 1`, `pass_percent = 10`, and `show_overlay = 1`. Invalid booleans, non-integer percentages, `NaN`, infinity, and percentages outside `0` to `100` cause initialization to fail closed; values are not rounded or clamped.

Fully restart the game after every configuration change. Sider hot reload (`Shift+R`) is unsupported: resident native hooks cannot be safely updated, disabled, or removed until the game process exits. Reloading an already active module intentionally fails its signature guard rather than pretending the old hooks disappeared. A fresh process started with `enabled = 0` can technically install the hooks if the file is changed to `1` and hot-reloaded, but that one-way transition is unsupported and unvalidated; use a full process restart only.

## Overlay

The overlay reports:

- `events`: intercepted setter calls;
- `passed`: stock injury commits allowed;
- `suppressed`: injury commits blocked;
- `last-roll`: most recent pseudorandom value from `0` to `99`.

Counters are shared across both hook types and all affected players, and reset when the game process exits.

## Validation status

| Check | Status |
|---|---|
| Two injury setter locations identified on the supported executable | Confirmed in live Cheat Engine investigation |
| Recoverable and forced-substitution setter intervention | Confirmed with the live prototype |
| Sider 7.3.3 module initialization and overlay | Confirmed on the exact fixed runtime installed from the release package |
| Default 10% live recoverable path: one passed roll and one suppressed roll | Confirmed on the earlier equivalent test build; the passed event produced a 5-day injury |
| Lua syntax, fresh/disabled initialization, signature guard | Passed offline on this package source inside a Sider 7.3.3-compatible restricted environment |
| Absolute x64 trampolines and displaced-instruction replay | Passed offline disassembly verification |
| Single-copy same-page two-hook installation | Passed Sider-faithful protection-failure and ownership-checked rollback simulations |
| Restricted-global compatibility (`pcall`/`xpcall` unavailable) | Passed regression simulation matching Sider 7.3.3 |
| 1,000,000-roll distribution sanity check | Passed: 9.9763% at a 10% gate |
| Recoverable pass/suppress injury outcomes through this exact packaged source | Pending beta test |
| Serious path through this exact packaged source | Pending beta test |
| Live `pass_percent = 0` and `100` endpoints | Pending beta test |
| AI players, other game modes, later Sider versions | Not comprehensively tested |

This is a beta. Before [reporting an issue](https://github.com/baschoener/fl26-bal-injury-suppressor/issues), record the exact game hash, Sider version, configuration, and relevant `SiderAddons\sider.log` lines.

## Troubleshooting

### Signature mismatch

The game executable changed, another tool already patched a guarded area, or an old copy of this module remains resident after hot reload. Fully exit the game first. Confirm the exact supported hash and disable other injury-memory patches. Do not run a Cheat Engine injury script concurrently.

### No overlay

Confirm `show_overlay = 1`, open Sider's overlay, and inspect `SiderAddons\sider.log` for `FL26 BAL Injury Suppressor`.

### Installer refuses the target folder

The installer will not overwrite unknown or modified files. Move the conflicting folder aside manually after reviewing it, then retry.

## Uninstall or disable

Fully exit Football Life, Sider, and Cheat Engine, then run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall.ps1
```

The conservative uninstaller removes every recognized active Sider entry for this module and retains dormant module files. To remove those files completely, verify the game is closed and manually delete only:

`SiderAddons\modules\FL26-BAL-Injury-Suppressor`

You can also restore a recorded `sider.ini.before` file from the timestamped folder under `SiderAddons\_mod_backups`.

## Local/offline use only

This module performs runtime memory patching and is intended only for local, offline Football Life play. Do not use it in online or competitive environments.

## Credits and affiliation

Created and maintained by [Baschoener](https://github.com/baschoener). See `CREDITS.md` for dependency credit.

Sider is required but not included. Sider is by **juce and nesa24**; obtain it from its official distribution.

Football Life, PES, eFootball, and related names and trademarks belong to their respective owners. This is an unofficial community modification and is not affiliated with, endorsed by, or sponsored by Konami, SmokePatch/Football Life, the Sider authors, or their licensors.

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 Baschoener.
