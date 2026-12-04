# Coin Forge: notes for Claude

World of Warcraft addon (Lua 5.1) for **WoW Forever** (interface 16001). Gold-making companion: AH scanning,
deals, mob/node loot values, vendor flips, crafting, tooltips. Published on CurseForge.

Read these before changing code. They are kept up to date and are the source of truth:

- `docs/ARCHITECTURE.md`: the three layers, every module's job, saved data, data flow, UI principles
- `CONTRIBUTING.md`: setup, test-first workflow, where code goes, conventions
- `docs/RELEASING.md`: how a release reaches CurseForge
- `CHANGELOG.md`: what shipped, and the tone to write new entries in

## How we work

1. **Claude makes the change** on `main` (no PRs unless asked), test-first.
2. **Claude bumps the version, commits and pushes** to `main`.
3. **Claude tells the user the release version** (e.g. `0.9.0`).
4. **The user publishes the GitHub release** with that tag. That runs `.github/workflows/release.yml`, which
   tests, packages and uploads to CurseForge. Claude does not create releases or tags.

## Every change

- Write the failing test first (`spec/core/` for logic, `spec/wow/` for adapters and UI), watch it fail, then fix.
- Before committing: `busted && luacheck .` must both be clean.
- New file? Add it to `CoinForge.toc` in load order: the test loader reads the `.toc`.
- User-visible change? Update `README.md` (feature table, settings table, commands) and the relevant
  table in `docs/ARCHITECTURE.md`.
- New setting? Add it to the `schema` in `src/Core/Settings.lua` and the README settings table.

## Releasing a version

Bump all three together, or the release workflow refuses the tag:

1. `## Version:` in `CoinForge.toc`
2. `ns.version` in `src/Core/Namespace.lua`
3. A new `## x.y.z (YYYY-MM-DD)` entry at the top of `CHANGELOG.md`. It becomes the release notes on GitHub
   and CurseForge, so write it for players: a bold headline, what they'll see, an in-game example, and how
   to change it (`/cforge config ...`). No internals.

Versioning: new feature → minor (`0.8.0` → `0.9.0`); fix only → patch (`0.7.2` → `0.7.3`).

## Setup in a fresh environment

```sh
sudo apt-get install -y lua5.1 luarocks lua-busted
sudo luarocks --lua-version 5.1 install luacheck
busted && luacheck .
```

## Things that bite

- `src/Core` must not touch WoW globals. Game API calls belong in `src/WoW`, frames in `src/UI`.
- Money is integer copper everywhere; format only at the edge with `ns.Money`.
- Feature-detect APIs with `ns.Api.has`. In instances some unit values are "secret": check with
  `ns.isSecret` / `type()` before using them (see the 0.7.3 fix in `src/WoW/Tooltip.lua`).
- Tooltip hooks are wrapped in `Tooltip.safely`, so one error pauses those lines instead of spamming.
- Never automate buying or posting: Blizzard requires a hardware click.
- Lines under 120 characters (luacheck enforces it).
