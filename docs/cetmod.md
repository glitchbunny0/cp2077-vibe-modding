# cetmod

`cetmod` drives a running Cyberpunk 2077 through [Cyber Engine Tweaks](https://github.com/maximegmd/CyberEngineTweaks)
(CET), the game's Lua mod loader, and VibeBridge, a small CET mod it installs. Setting it up: the
[quick start](../README.md#quick-start). `cetmod help` lists every command and setting.

```sh
cetmod status                 # VibeBridge: running (v0.1.0, CET v1.38.1, 35 CETBridge handlers)
cetmod lua 'Game.GetPlayer():GetWorldPosition()'
cetmod run probe.lua          # a file, or - for stdin
cetmod query overview         # {"district": "Rancho Coronado", "eddies": 340925, "quest": {...}, ...}
cetmod query                  # the game handlers: inventory, equipment, TweakDB, quest facts, teleport, ...
cetmod log 50 'error'         # CET's scripting.log, filtered
cetmod shot                   # the game's window, as the player sees it
cetmod crash                  # why the game died
```

`cetmod mcp` is the same as an MCP server. Its tools: `lua`, `mods`, `status`, `log`, `screenshot`, `push`, `game` and
`query`.

Code runs in VibeBridge's environment (LuaJIT) with CET's API (`Game`, `TweakDB`, `Observe`, `Override`, `NewObject`,
...). `vb.json(value)` turns anything, game objects and 64-bit numbers included, into JSON.

## Game handlers

`cetmod query HANDLER [ARGS]` (MCP tool `query`) calls one of 35 ready-made game handlers. 34 are those of
[cyber-engine-tweak-mcp](https://github.com/Y4rd13/cyber-engine-tweak-mcp)'s CETBridge, in the version
[WkMCP](https://github.com/Guikingone/WkMCP) fixed (MIT, see `cetmod/bridge/VibeBridge/LICENSE.CETBridge`), kept
unmodified in `handlers.lua`. `cetbridge_fixes.lua` replaces the twelve that fail or come back incomplete on patch 2.5
(inventory, nearby entities, teleport, TweakDB search and records, type dumps, names, health, zone) and adds `overview`
(eddies, district, wanted level, time, tracked quest). The list marks which ones change the game. Adding one:
[CONTRIBUTING.md](../CONTRIBUTING.md#a-new-cet-game-handler).

## Limits

- **A request cannot be stopped.** CET gives a mod no debug library, so `--limit` is checked and not enforced. Never send
  a loop without a bound.
- **Screenshots** copy the game's window from the screen, and only while the game is the window in front. Otherwise the
  picture would show the player's other programs.
- **`log` lags.** CET writes `scripting.log` out only when a warning flushes it.
- **Windows PowerShell 5.1** drops double quotes inside an argument it hands to a program, so the Lua arrives broken.
  Write strings inside the Lua with single quotes (`cetmod lua "return 'text'"`), or use `cetmod run file.lua`. The MCP
  server has no such problem.

## From another machine

Set `CETMOD_HOST` to reach a game on another Windows PC over SSH with key login (`CETMOD_HOST=player@192.168.1.20`);
`CETMOD_CET` is then the path on that PC. A request took about 0.9 s that way, against 30-50 ms on the game PC itself
(plus about 0.4 s of Python start-up for each command line call). These were measured with uvmod 0.2.0, before cetmod
became a tool of its own; as cetmod it has passed its tests and not yet run in the game.

## How it talks to the game

VibeBridge speaks the [LuaRepl protocol](https://github.com/glitchbunny0/unreal-vibe-modding/blob/main/docs/protocol.md),
version 1, with the delivery described there for VibeBridge: files in a folder, no network listener. Anything that can
write to that folder can run Lua in the game. What differs under CET:

- CET lets a mod read and write only inside its own folder, so the folder is `<cet>/mods/VibeBridge/LuaRepl`.
- `bridge.json` carries two more fields: `cet` (CET's version) and `handlers` (how many game handlers it offers).
- `mod` must be `VibeBridge`: CET gives every mod its own environment, and the bridge runs code only in its own.
- `timeout_ms` is checked (1 to 5000) but not enforced, and errors carry no traceback: CET gives mods no debug library.

The client is built on `uvmod.core`, the engine-neutral half of
[unreal-vibe-modding](https://github.com/glitchbunny0/unreal-vibe-modding), which is why pip installs that too. cetmod
uses nothing else of it and refuses to start on a core with another `CORE_API`.

## Coming from uvmod 0.2.0

Cyberpunk support was part of `uvmod` in 0.2.0. The code moved here and the names changed:

| uvmod 0.2.0 | cetmod |
|---|---|
| `pip install git+https://github.com/glitchbunny0/unreal-vibe-modding` | `pip install git+https://github.com/glitchbunny0/cp2077-vibe-modding` |
| `UVMOD_CET`, `UVMOD_HOST`, `UVMOD_...` in `~/.config/uvmod/config` | `CETMOD_CET`, `CETMOD_HOST`, `CETMOD_...` in `~/.config/cetmod/config` |
| `UVMOD_CONFIG` | `CETMOD_CONFIG` |
| `uvmod lua`, `uvmod status`, ... | `cetmod lua`, `cetmod status`, ... |
| `uvmod cet HANDLER`, MCP tool `cet` | `cetmod query HANDLER`, MCP tool `query` |
| MCP server `uvmod mcp` | `cetmod mcp`; remove the old entry from your agent |
| the skills `cet-vibe-modding` (from uvmod) and `cp2077-vibe-modding` | both from [`skills/`](../skills) here; replace the old copies, they still name `uvmod` |

`uvmod input key`, `uvmod ps` and `uvmod notes`, which 0.2.0 also accepted for Cyberpunk, have no cetmod counterpart.
VibeBridge in the game stays as it is; it needs no new install. The request journal starts fresh, in
`~/.local/state/cetmod/journal.jsonl`.

## Tests

```sh
pip install . lupa                         # cetmod, uvmod.core, and LuaJIT for the bridge
python -m unittest discover -s tests -v    # the bridge tests need Lua 5.4 (set LUA=/path/to/lua)
```

`tests/fake_cet.lua` stands in for CET's sandbox and runs the real bridge, under Lua 5.4 and, with `lupa`, under LuaJIT.
Without `lupa` the LuaJIT cases are skipped.
