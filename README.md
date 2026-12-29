# FasterMP template for AMP

Create and manage a [FasterMP](https://fastermp.app) dedicated server in [CubeCoders AMP](https://cubecoders.com/AMP).

This is an unofficial community template. It isn't made or supported by FasterMP, CubeCoders or Rockstar Games.

## Install

1. In AMP's main panel (ADS), open **Configuration > Instance Deployment**.
2. Under **Configuration Repositories**, add `Curtisg890/AMP-FasterMP:main`.
3. Click **Fetch**, then refresh the page.
4. Create a new instance and choose **FasterMP**.
5. Open the instance and press **Update**. Wait for `installed build ...`.
6. Press **Start**.

To invite friends, type `invite` in the console and send them the code. If they can't connect, see FasterMP's [hosting page](https://fastermp.app/hosting).

## Requirements

- Linux on a 64-bit Intel or AMD computer. Windows and ARM aren't supported by this template.
- `curl`, `openssl` 3 or newer, `pgrep`, `flock`, `setsid` and `tar`. Most systems have them already.
- Recommended: `bubblewrap`, for the sandbox. On Debian or Ubuntu: `sudo apt install bubblewrap`

Tested on Ubuntu 26.04 with AMP 2.8. Running the instance in Docker hasn't been tested.

## What it does

- **Settings in AMP:** name, who can join, player and memory limits, time, weather, police, traffic, explosions, anti-cheat and more. Restart the server to apply changes. Anything else is in `fastermp/server/server.toml`.
- **Safe updates:** Update installs a release only if it's signed with FasterMP's key. The previous version is kept in `fastermp/update-backups` (the last 3).
- **Update notices:** while running, the server checks for a new version every 6 hours and says so in the console.
- **Sandbox:** with `bubblewrap`, the server can use the network but only change files in its own `server` folder. Without it, the server still runs, and the console says there's no sandbox.
- **Memory limit:** 6 GB unless you change it. It needs systemd; without it, there's no limit and the console says so.

## Good to know

- Back up `fastermp/server`, and keep the `sixm-server.key` and `.cert` files in it private. Your invite code depends on them.
- Settings on AMP's page override `server.toml`. If the file turns an on/off setting away from its default and AMP doesn't, the console tells you which line to remove.
- "Share Players' Explosions" is off because FasterMP hasn't confirmed that shared blasts do no damage.
- `launch.sh` and `update.sh` are downloaded from this repository on every update, so changes you make to them are lost.

## Licence

MIT, see [LICENSE](LICENSE). FasterMP itself is downloaded from fastermp.app and isn't part of this repository.
