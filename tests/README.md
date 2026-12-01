# Tests

Regression tests that run the addon outside the game against a stubbed WoW API.

```sh
lua5.1 tests/run_tests.lua        # behaviour
lua5.1 tests/check_toc.lua        # TOC sanity
lua5.1 tests/check_workflows.lua  # workflow scripts and the default-branch guard
```

All three exit non-zero on failure. WoW runs Lua 5.1, so the tests do too.

## Layout

| File | Purpose |
| --- | --- |
| `wow_stub.lua` | Minimal emulation of the WoW API — frames, events, timers, `GameTooltip`, `Minimap`, the `Settings` panel registry, the cursor, the chat `print`, `GetLocale`, and the text each widget shows |
| `run_tests.lua` | Behavioural test sections |
| `check_toc.lua` | Static checks on `LootToastMover.toc` |
| `check_workflows.lua` | Static checks on `.github/workflows/`, and the default-branch guard run against a scratch git repository |

The stub models only what the addon actually touches, and it is **strict**: calling a
widget method it does not know about raises instead of quietly doing nothing. A permissive
stub cannot tell a real method from a typo, so `SetPointy` or a method Blizzard has since
removed would sail through the whole suite and only surface on someone's login screen.
Adding a method is meant to be deliberate — model it, or list it in `UNMODELLED_BUT_REAL`.

One other detail is deliberate: **`IsAddOnLoaded` is left undefined**, because the bare
global was moved into `C_AddOns` in 10.2.0 and stopped working in 11.0.2. Leaving it nil is
what makes the suite notice if the addon ever reaches for it again.

`LibStub` is left undefined for the same kind of reason: the addon bundles no libraries and
must load without one. `InstallBrokerLibs()` puts a stand-in LibStub and LibDataBroker in
place before loading, standing in for the copy a broker display embeds, so the broker
sections can test both worlds.

Files are loaded in the order the `.toc` lists them, read from the `.toc` itself, because
load order was the cause of a real bug. As in the client, each file gets the addon's name and
one table that all of them share, which is how `LootToastMover.lua` reads the strings
`Locales.lua` builds.

The stub keeps the text set on every widget, and remembers which font strings and child
frames belong to which frame. `stub.texts(frame)` then returns everything a frame shows,
which is how the translation sections check what a player would actually read. Set
`stub.locale`, or pass `locale` to `loadAddon`, to play the addon in another language.

## Running against another revision

`LTM_ADDON_DIR` points either script at a different copy of the addon, which is how to
confirm a test actually catches the bug it claims to:

```sh
git worktree add /tmp/ltm-old <some-older-commit>
LTM_ADDON_DIR=/tmp/ltm-old lua5.1 tests/run_tests.lua
```

Against 4.8.3 every section fails; against the current tree all of them pass.

`check_toc.lua` always takes the list of supported games from this checkout's
`tools/games.lua`, so an older revision is judged against what the addon supports now.

The release workflow uses the same variable to test the packaged build, which carries the
translations made on CurseForge:

```sh
LTM_ADDON_DIR=.release/LootToastMover lua5.1 tests/run_tests.lua
```

That is where a translation that drops a `%s` or rewrites a slash command gets caught, since
those never pass through the repository.

## What each section guards

| Section | Concern |
| --- | --- |
| Loads standalone with no third-party libraries | 4.8.3 listed its own file before the libraries, so `LibStub` was nil when called. The libraries are gone now, and the addon must stay dependency-free |
| Slash command survives repeated use | The handler called the removed `IsAddOnLoaded` global and re-registered a minimap icon every time |
| Addon Compartment entry points | Blizzard looks these up as globals named in the TOC, so a rename that misses one side leaves a dead entry |
| Anchor position round-trips through SavedVariables | Position must survive a relog |
| The box's position is the addon's, not the client's layout cache | Dragging with `StartMoving` made the client keep a per-character copy in `layout-local.txt` and restore it at login, over the account-wide position and out of `/ltm reset`'s reach |
| Hiding the box mid-drag saves where it was left | Escape or Edit Mode closing mid-drag skipped `OnDragStop`, so toasts followed the box but the next login put it back |
| Reset clears only the anchor position | Reset used to wipe the whole saved table |
| Upgrading from 4.8.x drops the stale minimap table | The old LibDBIcon sub-table is dead weight once the minimap button is gone |
| Slash argument parsing | A padded `reset` silently toggled instead, and unknown input gave no feedback |
| No leaked timers | A 1-second ticker retried forever for the whole session |
| Alerts stay on the anchor after Blizzard re-anchors | Blizzard calls `UpdateAnchors` on every alert; the hook has to reapply every time |
| Anchor box is the toast footprint | The box must be the real 276×96 toast size with no fudge offset, or it does not show where toasts land |
| Sample toast | `GetItemInfo` returns nil for an uncached item and Blizzard's setup function passes that nil onward, so the alert must wait for the item to load |
| A sample toast that fails once its item loads is still contained | The item-load callback ran unwrapped after the command returned, so a fault there raised from Blizzard's item loader |
| Upgrading from 4.9.x keeps toasts where they were | Pins the exact migrated offsets for each anchor point |
| The upgrade shift is geometrically correct | Proves the same thing from the two layouts rather than from the addon's own formula |
| The upgrade shift runs exactly once | A migration that re-applies every login would walk the anchor off the screen |
| Minimap button | 4.9.0 left the Addon Compartment as the only visible sign the addon had loaded, so players could not find it. The button must exist, show by default, and answer both mouse buttons |
| Minimap button position round-trips | A dragged button must come back where it was put, without resurrecting the LibDBIcon table the 4.8.x cleanup removes |
| Dragging the minimap button follows the cursor at any minimap scale | The cursor was converted with UIParent's scale, but Edit Mode sizes the minimap on its own, so the button landed in the wrong place on the ring |
| Minimap button can be hidden and stays hidden | Hiding it is a preference, not a session toggle |
| Options panel is registered with the game's settings | Nothing appeared under Options → AddOns, so players there concluded the addon had not loaded |
| Options panel callbacks | Blizzard's canvas layout drives `OnRefresh`/`OnCommit`/`OnDefault`; `OnDefault` backs the panel's Defaults button |
| Opening options uses the id the game assigned | 4.11.0 overwrote the category's numeric id with the addon name, so every way into the panel threw a Lua error. Covers all three right-click routes and the slash command |
| A broken OpenToCategory does not throw | Opening options is a convenience and must degrade to a chat line if Blizzard changes the call again, not an error popup on every right-click |
| Broker plugin | Broker bars only show addons that register a LibDataBroker object, and this one registered none |
| Broker plugin is optional | The library is looked up, never bundled, so no broker bar must mean no error and no retry loop |
| Slash command aliases | `/loottoastpos` is a lot to type for an addon nobody can find; `/ltm` has to keep working alongside it |
| Every language translates every string, and nothing else | A string added in English alone would show English to everyone else, and a mistyped key is never read at all |
| Translations keep placeholders, commands and line breaks | A lost `%s` makes `string.format` throw in game, a translated command points players at one that does not exist, and a line break would overflow the anchor box and may not survive CurseForge's translation tool |
| English clients, and any language without a table, read English | `enGB` and any locale nobody translated must get English, not blanks |
| A string a language has not translated falls back to English | The fallback is the safety net between a new string and its translations |
| The code asks only for strings that exist, and uses all of them | A typo in `L.KEY` reads nil and shows nothing; an unused string costs translators work for nothing |
| Every string the addon shows goes through the translations | Pseudo-localisation: every string comes back wrapped in markers, so any text without them was hardcoded in English where no translation can reach it. Covers the anchor box, options panel, tooltip and every chat message, failure paths included |
| Each language shows its own text | End to end, for every language: the anchor box, options panel, tooltip and chat all read the translation |
| Option buttons widen for a long translation, and stay one width | German, French and Russian labels run longer than English, and must not spill past the button edges |
| The CurseForge export reads back as exactly the strings it came from | `tools/upload_translations.sh` sends this export to CurseForge, so every phrase has to arrive intact, quotes and all |
| The addon list description is translated too | The addon list is the first place a player sees the addon |
| A damaged saved position falls back to the default instead of raising | A saved point or offset the game cannot use made `SetPoint` raise at every login and skipped the rest of the load handler |
| Saved variables are checked once, at load | They used to be re-checked and re-migrated on every read, once a frame while dragging the minimap button |
| An error inside the addon is contained, reported once and counted | Nothing was wrapped, so a fault in the layout hook raised inside Blizzard's alert code on every toast |
| Slash commands, the compartment and the minimap button do not raise | The same, for what the player triggers |
| Toasts stack upward unless asked, and the alert frames are left alone | With the option off the addon must not touch a single alert frame |
| Stacking downward mirrors every link but the first | Blizzard's queue re-adds its point on every pass without clearing, so a mirrored frame must never be left holding both |
| Turning stacking downward off puts every toast back at once | The toasts on screen must not wait for the next one to turn back |
| Stacking downward moves only frames the alert system places itself | The loot-roll container and the talking head are positioned by something else |
| The minimap button starts hidden only where there is an Addon Compartment | A new default must not take the button away from anyone who already has the addon |
| The box appears with Edit Mode and goes with it | And must leave a box the player showed themselves alone |
| Escape hides the box, and showing it says how to hide it | The box stayed until dismissed, with nothing saying how |
| The sample toast needs the item loader as well as the alert system | `/ltm test` checked for one and not the other |
| The stub rejects widget methods that do not exist | Guards the stub's own strictness; nothing else would notice it being relaxed |

`check_toc.lua` separately verifies:

- `## Interface` lists a number for every game in `tools/games.lua` — retail, Forever,
  Mists of Pandaria Classic, Titan Reforged Classic, TBC Anniversary and Classic Era — with
  retail's clearing the `120000` floor a 12.x client requires, and nothing for any other
  client. The ranges are the BigWigs packager's, since they decide which CurseForge game
  version each number is uploaded under
- the CurseForge project id is present and numeric
- every file the TOC lists actually exists, with libraries ahead of the addon's own file
- `Locales.lua` is listed before `LootToastMover.lua`, which reads its strings as it loads
- the compartment handlers named in the TOC resolve to functions in the Lua file
- `## Version` has not drifted from the banner in `LootToastMover.lua`
- `.pkgmeta` names a `manual-changelog` file that exists, and that `CHANGELOG.md` has an
  entry for the version being shipped

The last one matters because the packager falls back to a changelog generated from raw
commit messages when it cannot find the file named in `.pkgmeta`, without reporting
anything. Each of these was confirmed to fail when deliberately broken.

`check_workflows.lua` verifies:

- no `run:` script in any workflow pastes a `${{ }}` expression into the shell. A value
  pasted there becomes shell code before the shell sees it, so a release note with a
  backtick, such as `` `/ltm test` ``, ran as a command. Values go through `env:` instead
- every workflow that runs `tools/upload_translations.sh` runs
  `tools/require_default_branch.sh` first, since the English upload deletes from CurseForge
  every phrase it does not send
- the guard itself, against a scratch repository with a default and a feature branch: a run
  on the default branch, or a tag on a commit it holds, goes ahead; another branch, a tag on
  a commit only another branch holds, any other ref, or no default branch name, is stopped

Both rules failed against the 4.16.0 workflows.
