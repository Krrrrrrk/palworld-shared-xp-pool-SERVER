# Shared XP Pool for Palworld dedicated servers

This fork of [JonasSeifried’s Shared XP Pool](https://github.com/JonasSeifried/palworld-shared-xp-pool) lets a group split up and keep pace with its highest-XP **online** player. The server runs the mod. Players join with their usual clients.

## What's new in 1.0.2

The pool could mistake a mount's XP for its rider's and start leveling everyone toward the Pal's total. It now checks the player character, its owner and the server's XP curve before trusting a reading. If the game hands control to a mount, the rider sits out until they're back on foot and their XP has settled. Other eligible players can keep sharing.

**Upgrading from 1.0.1?** Back up your world and check everyone's levels before you turn sharing back on. The fix won't undo XP already saved. If someone gained levels by mistake, their saved total can still pull the rest of the group up.

The packaged scripts passed simulated tests, including mounting and dismounting. Live testing of 1.0.2 is still pending.

## How it behaves

- All connected players share progress, across guilds and distances. Use on a private co-op server where everyone wants this.
- Once at least two players are in play, each needs about ten seconds of stable XP readings. Continuous XP gains during that initial wait can delay sharing.
- Each second, the pool requests a quarter of the remaining difference, with a minimum step of 25 XP capped at the gap. At 2,000 and 1,000 XP, the first request is 250 XP for the player behind. The game handles the final award.
- XP gains do not add together. A player joining alone cannot catch up to someone offline. There is no stored global XP record.
- The mod uses Palworld’s targeted party XP function. Party Pals can also gain XP. This does not change expedition rewards.
- The dedicated package omits keyboard controls, probe scripts and the save editor. It can start without a local player.

## Install on HostForge

**Back up the world first.** Removing the mod stops future grants. It cannot undo XP already saved. Use just one installation route and disable the original Shared XP Pool and any other XP synchronizer. Leave [UE4SS](https://steamcommunity.com/sharedfiles/filedetails/?id=3625223587) enabled.

1. **Direct review** — If your panel offers **Mods → Upload a mod ZIP**, submit `SharedXPPoolServer-1.0.2-HostForge.zip` intact. If approved, upload the identical file again, enable it and restart. This ZIP contains a single UE4SS mod folder. Approval and archive recognition are up to HostForge.
2. **Workshop** — Once published, add the new server item by its own ID and restart. The original item 3804953411 does not point to this fork. The Workshop ZIP is the uploader payload. See [publishing](mod/PUBLISHING.md).

HostForge documents both routes in its [mod guide](https://www.hostforge.pro/wiki/palworld/server-mods). The Workshop package declares `UE4SSExperimentalPW` and a server-only Lua install rule. PalSchema is not required for this mod.

## Verify on a test world

1. Start with no players. Look for `[SharedXPPoolServer] 1.0.2 player class and XP/level checks enabled` and `[SharedXPPool] sharing active` in the UE4SS log.
2. Have two characters with different XP totals join away from working bases and stand idle, far apart, for 30–60 seconds. Check for `2 player(s) in play`, then `paying via AddExpValue_forPlayerParty_Server`. The lower total should approach the higher one without moving the leader.
3. Let the leader earn XP at a distance. Confirm the other player catches up. Have everyone leave and rejoin to check the initial wait starts over. Restart and check the saved totals.
4. Once the totals match, ride a Pal for 15 seconds and dismount. If the game switches pawns, expect `skipped unverified or non-player pawn`. The mount should never set the target. Stand still for about ten seconds after dismounting and check that ordinary catch-up resumes.
5. If the panel says **Not loaded on the server**, verify the new package and dependency. If sharing stalls, check for `unreadable`, `waiting for GameState`, XP curve warnings or payout failures. Stop the test if the leader gains XP while everyone is idle.

For a read-only check, set `audit_only = true` in [server/config.lua](server/config.lua) and build a separate copy with `python tools/build_release.py 1.0.2-audit`. Look for `AUDIT ONLY` at startup. The log shows player levels, totals and verification status as they change. Restore `audit_only = false` before building the normal package. Install only one copy at a time.

## Build and test

From the repository root with Python 3.10+ and Lua 5.4 on PATH, run

```sh
lua5.4 mod/tests/test_pool.lua
python tools/test_server.py
python tools/build_release.py
```

The second command checks both archives and tests the extracted Workshop scripts. Set the environment variable `LUA` if the Lua interpreter has another name. The build writes both ZIPs to `dist/`. Change the version in [server/Info.json](server/Info.json) before publishing an update.

[server/](server/) holds dedicated settings and startup code. The build takes the player, scheduler and pool modules from [mod/SharedXPPool/Scripts/](mod/SharedXPPool/Scripts/). The original co-op entry point and [offline save editor](save-editor/) remain for reference and are excluded from both packages.

[MIT license](LICENSE) · Original code and artwork by JonasSeifried. Dedicated server fork and [Workshop thumbnail](server/thumbnail.png) by Krrrrrrk.
