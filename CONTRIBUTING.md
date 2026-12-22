# Contributing

Thanks for helping. This kit grows the way it was built: someone's agent measures something in the running game, and
it becomes a rule every other agent can use. Pull requests are welcome; so are issues when you found something but
can't open a PR.

## Where things go

| You have | It goes | In |
|---|---|---|
| A fact about the game or a framework, measured in the running game | the matching file in `skills/cp2077-vibe-modding/references/` (a new topic gets a new file and a row in `SKILL.md`'s routing table) | this repo |
| A rule that keeps the game alive (a call that crashes or freezes it) | `references/runtime-safety.md`, and the short list in `SKILL.md` if it is easy to hit | this repo |
| A crash or hang you isolated | a row in `docs/crash-probing.md`'s incident table, plus the rule above | this repo |
| An upstream source worth mirroring (repo or GitBook space) | `refs.toml`, then `tools/fetch_refs.py update --only NAME`; commit `refs.toml` and `refs.lock.json` together | this repo |
| A source review | a row in `docs/reviews.md` (brief: `docs/review-brief.md`) | this repo |
| A build script, or a patch to make an upstream project build or run on a new patch | `tools/windows/`, `patches/`, with a row in `docs/building.md` | this repo |
| A new ready-made game call (`cetmod query NAME`) | `cetmod/`; see [A new CET game handler](#a-new-cet-game-handler) | this repo |
| A cetmod command, a bridge change, a rule for driving the game with cetmod | `cetmod/`, `skills/cet-vibe-modding/`; see [cetmod's code](#cetmods-code) | this repo |
| A change to what cetmod shares with uvmod (`uvmod.core`: transports, journal, protocol, MCP and CLI bases) | [unreal-vibe-modding](https://github.com/glitchbunny0/unreal-vibe-modding), its `CONTRIBUTING.md` | uvmod |
| A mod | your own repository; open a PR here only for the facts you learned building it | elsewhere |

## The bar for a fact

A wrong fact in the skill crashes someone else's game, so:

- **Say how you know.** Tag it **measured** (it ran in the game), **static** (read from the scripts or the RTTI dump)
  or **untested**. A measured fact names the game patch and the CET version (and other frameworks it needs).
- **Show the call.** A short Lua snippet that ran, or the exact signature, beats a description.
- **Write rules, not stories.** The rule, then why. No session narrative, no dates of when you found it.
- **Generic engine behaviour, not mod design.** "Traffic lights are device entities, `ToggleLightEvent` switches their
  bulbs" belongs here; the tuned values and choices of one particular mod do not.
- **Names are guesses.** If a function's name and its behaviour disagree, the behaviour you saw wins; say so.
- **Patches change things.** If a fact changed with a new patch, keep both with their patch numbers until the old patch
  is gone.

## cetmod's code

- Python 3.9+, standard library plus `uvmod.core`. `cetmod/` imports nothing else of uvmod;
  `tests/test_cetmod_core.py` checks that.
- VibeBridge (`cetmod/bridge/VibeBridge/`) runs under CET's LuaJIT. `tests/fake_cet.lua` stands in for CET's sandbox; the
  tests run the bridge under Lua 5.4 and, with `lupa` installed, under LuaJIT too. Install lupa before a pull request
  that touches it: CI runs both, and without it those cases are skipped.
- Run the tests: `pip install . lupa`, then `python -m unittest discover -s tests -v` (set `LUA=/path/to/lua` if Lua 5.4
  is not on the PATH).

### A new CET game handler

A handler is a ready-made call behind `cetmod query NAME` and the MCP tool `query`.

1. Write it in `cetmod/bridge/VibeBridge/cetbridge_fixes.lua` as `handlers.<name> = function(args) ... end`, beside
   `overview`. Leave `handlers.lua` unmodified: it is CETBridge's upstream file. Wrap game calls in `try`/`pcall` so a
   missing field returns `nil` instead of an error.
2. Describe it in `cetmod/handlers.py`, under `READS` if it changes nothing in the game, under `CHANGES` if it does (the
   MCP tool tells the agent to ask the player before a change). `test_catalog_matches_the_lua_handlers` fails until both
   sides agree.
3. Give `tests/fake_cet.lua` what the handler calls and add a case to `tests/test_cet_e2e.py`.
4. Say in the pull request on which patch and CET version you ran it in the game, and what it returned. A handler that
   changes the game says what it changes in the player's save.

## Reports from the game

Something does not work? Open an issue with the game patch, the CET version and the store (Steam, GOG, Epic), the output
of `cetmod status` and `cetmod log 100`, and of `cetmod crash` if the game crashed or froze.

## Checks

CI runs on every pull request: every git source in `refs.toml` is locked at a full commit, the PowerShell scripts parse,
`tools/*.sh` passes shellcheck, every skill has its front matter and links every file in its `references/`, and cetmod
installs and passes its tests on Python 3.9 and 3.13. Run `python3 tools/fetch_refs.py status` after changing a
pin.

## What does not belong here

- Game files, extracted assets, decompiled game code, anything under `refs/`, or strings copied from the game's
  executable. Names of types and functions, and how they behave, are fine.
- Machine details: host names, user names, local paths, IP addresses.
- Story or quest content beyond the names a recipe needs (others may not have finished the game).
- Anything aimed at online play, other players' sessions, or getting around anti-cheat.

Contributions are accepted under this repository's MIT license.
