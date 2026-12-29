# Mero Player

A media player for Windows 11 built by Amr Hassan. It plays local files and streams with libmpv, and it is built on [OpenPlayer](https://github.com/AreChen/OpenPlayer).

- Windows 10/11, 64-bit.
- One setup program, installed for the current user, no administrator rights needed.
- Contact: Amr Hassan, amrhassan23@yahoo.com, [@AmrHassanESL](https://github.com/AmrHassanESL)

## Licence and credit

Mero Player is a fork of OpenPlayer by AreChen and the OpenPlayer contributors, and it stays under the **GNU General Public License v3.0 only**. See [LICENSE](LICENSE) and [NOTICE](NOTICE). The source for every build published here is this repository, so anyone who receives a build can get the matching source.

The player bundles libmpv (LGPL-3.0-or-later, see `docs/native-deps/`) and links the Rust crates listed in `Cargo.lock`. The setup program ships those licence texts in `%LOCALAPPDATA%\Programs\Mero Player\licenses`.

## Building

Windows builds are made on GitHub's Windows runners by `.github/workflows/mero-build.yml`:

1. `apps/desktop/scripts/restore-windows-mpv.ps1` fetches and verifies the libmpv runtime.
2. `choco install nsis` provides the installer compiler.
3. `apps/desktop/scripts/build-windows.ps1` builds the player, the MCP bridge, the Explorer thumbnail provider and the plugin preview handler, then compiles `apps/desktop/scripts/openplayer-windows.nsi` into `MeroPlayer_<version>_x64-setup.exe`.

The rest of the upstream documentation is in `docs/`, including `docs/windows-gpui.md` and `docs/native-deps/`.
