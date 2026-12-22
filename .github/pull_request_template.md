## What this adds or fixes

<!-- One or two sentences. -->

## Evidence

<!-- For a game fact: measured / static / untested; the game patch and CET version (and other frameworks); the Lua that
     ran and what it returned. For a source pin, a review or a build script: the commit it covers and what you ran. -->

## Checklist

- [ ] Facts are tagged measured, static or untested, with patch and CET version
- [ ] cetmod changed: `python -m unittest discover -s tests -v` passes with Lua 5.4 and `lupa` installed
- [ ] A new CET handler is in `cetbridge_fixes.lua` and in `cetmod/handlers.py` (`READS` or `CHANGES`), with a test
- [ ] A new reference file has a row in `skills/cp2077-vibe-modding/SKILL.md`'s routing table
- [ ] Generic engine behaviour only, no one mod's tuned values or design
- [ ] No game files, extracted assets, executable strings, story spoilers, machine names, user names or local paths
- [ ] `refs.toml` and `refs.lock.json` change together, if a pin changed
