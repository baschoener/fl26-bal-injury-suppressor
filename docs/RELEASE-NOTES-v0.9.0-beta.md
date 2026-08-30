# Football Life 26 BAL Injury Suppressor v0.9.0-beta

This first public beta reduces the two observed in-match injury-commit paths to a configurable random pass chance. The default allows 10% of intercepted commits through and suppresses 90%.

## Compatibility

- SP Football Life 2026
- `FL_2026.exe` version `26.2.0.3`
- `FL_2026.exe` SHA-256: `9EE0C30651E5E3C37E3D308FB8224F5FEA135CD8E929DEE2CDDCA6E041836281`
- Sider `7.3.3` (`7.3.3.0` file version)
- Windows x64, local/offline play only

The installer intentionally refuses other executable hashes or Sider versions. Standalone PES 2021 compatibility is not claimed.

The packaged module is verified inside a Sider 7.3.3-compatible restricted Lua environment. Its two hook sites are written together in one preserved same-page copy; it does not depend on sandboxed-out `pcall` or `xpcall` globals.

## Important beta limitations

- The hooks are match-wide, not limited to the BAL player.
- Only two observed in-match injury setters are covered.
- All affected players and both hook types share one RNG sequence.
- Suppressing a player's first injury may leave that player immune for the remainder of the match, making the observed injury rate lower than the configured percentage.
- The exact fixed runtime has been installed on the supported setup and its Sider initialization and overlay were confirmed live. The full serious/recoverable path and endpoint matrix remains ongoing beta validation.

Download `FL26-BAL-Injury-Suppressor-v0.9.0-beta.zip` and verify it with the accompanying `.zip.sha256` file. Do not use GitHub's automatically generated source-code archive as the installer package.
