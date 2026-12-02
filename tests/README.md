# Tests

Not part of the addon (`addon.json` ignores this folder).

## Offline (no game needed)

Python 3 with [lupa](https://pypi.org/project/lupa/) (`pip install lupa`). They run the addon's real
Lua code with stubs:

| Script | Checks |
|---|---|
| `offline/syntax.py` | every Lua file of the addon compiles |
| `offline/net_items.py` | items survive the network format (IDs, rounds, classes, attachments) |
| `offline/carry_rules.py` | carry mode rules: zones, gear blocking zones, the planner, refusals |
| `offline/languages.py` | every language has the keys and placeholders of English |

## GLuaTest (in the real engine, no game window)

`ingame/*.lua` are [GLuaTest](https://github.com/CFC-Servers/GLuaTest) files, run on a dedicated
DarkRP server with GLuaTest and the addon installed. Prefer them to checks in the game: they run in
seconds and can be run again after every change. Cases about another addon are skipped when that
addon isn't installed on the server.

| File | Checks |
|---|---|
| `ingame/jmod_dayz.lua` | JMod + JMOD DayZ Equipment: every DayZ piece put on, worn by JMod at its own colour, its state kept off and on, storage, ground item; JMod's own Use; deaths with JMod's corpses off and on, gear on the body or kept, nothing twice |
| `ingame/zcity.lua` | Z-City's systems (any gamemode but its own): every old piece and every newer piece put on, worn once, its wear kept, Z-City's own drop and pickup; deaths (on the body, kept), looted with the inventory's window and Z-City's menu; guns at a death; knocked down and standing up (a rifle on Z-City's sling back in its slot), looted while knocked out with Z-City's menu (gear and guns); silent death; class armour; a piece Z-City puts over another; the inventory emptied while alive; Z-City's forced drop; parts already covered refused; attachments and medicine charges; munitions at a death in each mode; saved and loaded again with their wear; killed while knocked down; a death in mode 2; leaving the server (Z-City kills him: the gear exists once); material, skin and a mask's disguise kept; the load slowdown |
| `ingame/covered_slots.lua` | Gear covering other slots (`ENT.BlocksSlots`): the closed marine helmet refuses a gas mask, night vision and a headset under it and goes on over none of them (the message names the piece to take off), nor on a playermodel whose own mask is built in (taken off when such a model is taken); a save with both worn (an older server) loads the helmet and the other into the pockets; Use on a covered piece on the ground stores it without a message; bent pieces get no bone correction on their own playermodel; the marine chest piece's thickness on the back |
| `ingame/limb_slots.lua` | The Arms and Legs slots (the Fallout 4 marine extension's arm and leg guards): network IDs and names, each piece in its own slot, the armour of each covering its own limbs only, a save and a load keeping them with their wear, death in mode 3 (on the body, once, emptied by a looter) and mode 1 (kept by the player) |
| `ingame/tacrp.lua` | TacRP: all its weapons equipped, taken off and back (slot, magazine, state, no free rounds); attachments, fire mode and a bigger magazine through storage, saving, the ground and a looter; a smaller magazine and a munition change (rounds become boxes); the player's autosaved loadout not over the item's; quick grenades (thrown only with an item); its ammo bag and grenade boxes; surplus refunds; a thrown knife's bolt; a pair's second magazine; an engine pickup; DarkRP's /drop; a grenade in hand thrown and dropped with TacRP's drop; deaths in modes 3 (both hook orders), 1 and 0 with a primed grenade; TacRP's weapon limit on (its drop on and off); attachments not free (never twice); C4 from its boxes; the RPG's refund that doesn't fit the pockets (at his feet, not also in the reserve); the police biocode; DarkRP's pocket. Skipped with Z-City's code loaded; job items bound, a job's M4 that is no inventory item: a smaller magazine gives the job's rounds back to the loadout reserve, his own as boxes |
| `ingame/cw2_death.lua` | CW 2.0: a quick grenade being thrown when the player dies drops live, one item less, in both orders of the death hooks |
| `ingame/crunchy.lua` | Always (imitations): rounds an entity hands out become boxes (kept by the next sync; a control without), a reserve set to a level (filled, never lowered), nested calls, full pockets (a box at his feet, not also in the reserve), a consumable running its entity's own Use (effect, refusal at full health, no entity left), taken with Use into the pockets. With Crunchy's Ultimate Item Pickups (2690914262): its 126 items registered and named, each taken with Use, each of the 115 used from the inventory with the same effect as where it lies (low and full health/armour), every ammunition pile (boxes, a second one adds, kept by the sync), its touched cases, its resupply crate (top-up, nothing taken; with room for one box: that box, nothing on the ground, use after use), all 12 of its recipes with the ingredients dropped from the inventory on one spot, advinv_pickup_entities 0 (used where they lie, piles still boxes), loot crates broken (their items taken with Use), its second resupply crate, drop and take back (no copy), death in mode 3 (on the body); always: whitelisted entities on the ground as a stack (taken one at a time, none lost), one entity each when they react to touch or with advinv_pickup_entities 0; its resupply crate with a frag in hand (grenade items that fit, none on the ground, none taken from more than it sets); an ammo pile made before its class was wrapped. Run it with the addon linked (ws_2690914262): without it those cases are skipped, and skipped cases count as passed |
| `ingame/loadout_rounds.lua` | Loose rounds (a loadout's) kept as the loadout reserve (no item, no room), counted once whatever brings the first box (an HL2 box taken with Use, a converted gain, the game's way, an unloaded magazine, a CW 2.0 caliber kit, a Crunchy pile); a later loadout's rounds of a type in boxes kept (respawn after a strip); rounds from nowhere outside a loadout still taken back; fired before the boxes; job items bound: counted only with a weapon the job gives, not a personal one even of the job's class in a slot; not saved, gone at a job change (the reserve at once) and at death (not on the body); a real DarkRP job change with and without keepPickedUp (the job's amount, his own boxes never eaten); a loadout tops up (several gives, a respawn without a death, DarkRP's /sleep wake-up with two weapons of one type); a crate lowering the loose reserve then a pile (counted once); a magazine taken out of a job weapon that is no inventory item (his own rounds back as boxes, shots spending the job's first, the rest to the loadout reserve); inside the loadout, DarkRP's /sleep wake-up takes nothing, a job's own PlayerLoadout setting less takes no box, and a weapon loading its magazine (even to exactly the job's amount) pays as usual; the first magazine a job weapon gives back keeps his loose rounds (and a grenade never joins the loadout reserve); a job's later SetAmmo below its weapon's give (a real job change: the last value); keepPickedUp with more of his own than the job gives (none eaten); /sleep with the job changed meanwhile; a character load clearing it. The suite runs with job items free (DarkRP's default binds them) and puts the server's values back; another player's weapon running his loadout (a cop's unarrest stick) takes none of his boxes; a job weapon's underbarrel round becomes a job box when it is taken off |
| `ingame/first_copy_ammo.lua` | Bases that give munition with each new copy of a weapon (ArcCW and ARC9 at the first draw, FA:S 2 when equipped), imitated by test guns through the same fields: six trips out of the slot and back with and without boxes of that munition, drawn inside Give and later, make no munition; a copy given by code keeps the gift. Needs no Workshop addon |
| `ingame/zcity_gamemode.lua` | Z-City's gamemode: its pieces are items, rounds empty inventories (or not, `advinv_zcity_round_reset 0`), weapons given back at the spawn, munitions handed out become boxes, coop saves across a map change |

Z-City needs its content (Workshop 3657294321) on the server for its models.

To run them: put the folder in a test addon's `lua/tests/` (for instance as a link) and run
`gluatest_run_tests` in the server console (`gluatest_server_enable 1` also runs them at startup).

## On a server (bots)

`server/*.lua` run on a dedicated server: **DarkRP on gm_construct**, with the addon installed
(and CW 2.0 for `cw2.lua`). Each file spawns bots, does things through the addon's real code and
returns a table of results to compare with the expected behaviour (the file's comments say what
each value means).

They expect a global `ASYNC(seconds)` that returns the function to call with the results. The
simplest one, in the server console:

```
lua_run ASYNC = function() return function(r) print(util.TableToJSON(r, true)) end end
```

then copy the files to `garrysmod/lua/advinv_tests/` and run one:

```
lua_openscript advinv_tests/body.lua
```

`modelgear_packs.lua` checks every installed gear extension (`addons/advinv-ext-*`, with their
addons' models on the server): each item registered, on the ground with its physics, worn by a
citizen, saved by class, shown and locked by its bodygroup on the pack's own playermodel;
`modelgear_items.lua` (WW1) and `modelgear_items_vn.lua` (Vietnam) check one pack in detail.

They kick bots, empty inventories, change settings for a moment and spawn entities: **never run
them on a server with players.** Run `generic.lua` on a freshly loaded map (it spawns weapons where
other tests leave things). Loot tables are random: `storage.lua` and `perm.lua` give other items
at every run.

Three files continue another one: run `darkrp2.lua` right after `darkrp.lua` and `unload2.lua`
right after `use.lua` (same server, they use its bot); run `perm.lua` after `storage.lua` and a
server restart, once a bot has joined (an empty server hibernates and doesn't load the permanent
storages).

| File | Feature |
|---|---|
| `generic.lua` | taking any weapon or entity with Use, generic items, saving and loading |
| `chars.lua` | the calls a character system makes (records, previews, respawn, deletion) |
| `body.lua` | lootable bodies |
| `admin.lua` | admin actions and settings |
| `use.lua`, `unload2.lua` | using items, unloading weapons |
| `search.lua` | searching players |
| `storage.lua`, `perm.lua` | crates, shared and personal stores, banks, locks, loot, permanence |
| `stacks.lua` | amounts, ground stacks |
| `bases.lua`, `cw2.lua` | other weapon bases, attachments, CW 2.0 |
| `darkrp.lua`, `darkrp2.lua` | DarkRP purchases, shipments, /drop, death |
| `small.lua` | crafting, tool, chat commands, armour... |
| `ui.lua` | spawn menu categories, crafting switch, ground items disappearing |
| `compat.lua` | items of the compatible Workshop addons (needs some of them installed) |
| `grenades.lua` | grenades as items: pickup, throws, job loadouts, strips, respawn (needs CW 2.0) |
| `audit.lua` | ammo strips, slots freed by drops, unknown items, corrupt saves, loadouts |
| `jail.lua` | DarkRP arrest, respawn in jail, what an arrested player may do, release |
| `isolation.lua` | job isolation: every job, listed jobs, AdvInvIsolated, the hook |
| `modelgear.lua` | playermodels with gear of their own: headgear off under a helmet, the model's own Adrian, backpack, restored on take off (needs the National Guard and WW1 playermodels and the compat addons; skips without them) |
| `jobchange.lua` | DarkRP job changes in its three ways (inventory kept), job weapons in the inventory |
| `security.lua` | ammo pickups, gm_giveswep, arrest spawns, empty bodies, line of sight, drop rules, limits |

## Fuzzers

`fuzz/`: random real actions with every item counted before and after (duplication, loss, rules
bypassed); see `fuzz/README.md`.
