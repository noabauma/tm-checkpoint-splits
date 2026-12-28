# Checkpoint Splits for Maniaplanet

An [Openplanet](https://openplanet.dev) plugin for **Trackmania² Canyon** (Maniaplanet 4). At every checkpoint it briefly shows your time and how far ahead or behind you are compared with your own record. It can also hide the rest of the HUD.

```
┌──────────┬──────────┐
│ 0:09.700 │  -0.055  │   blue = faster, red = slower
├──────────┴──────────┤
│  vs local 1:00.328  │   the time you are compared against
└─────────────────────┘
```

This is a version for my friends and me. It is based on the Trackmania (2020) plugin [Checkpoint Time Overlay](https://openplanet.dev/plugin/checkpointsplits) by Blackfeather. You won't find it on the Openplanet site, [here is why](#why-it-is-not-on-openplanetdev).

## Install

You need Maniaplanet 4 with [Openplanet](https://openplanet.dev/download/v4).

1. [Download the ZIP](https://github.com/noabauma/tm-checkpoint-splits/archive/refs/heads/maniaplanet-canyon.zip) and unpack it.
2. Rename the folder that contains `info.toml` to `CheckpointSplits` and move it to `C:\Users\<you>\Openplanet4\Plugins\`. This file must exist afterwards:
   `C:\Users\<you>\Openplanet4\Plugins\CheckpointSplits\info.toml`
3. Start the game, press F3 and choose **Openplanet → Signature Mode → Developer**.

To update, download it again and replace the folder. Your settings and saved runs are stored elsewhere and are kept.

### Developer mode

Openplanet only loads plugins that its team has signed, unless developer mode is on. This plugin isn't signed, so it needs developer mode, and normally you have to switch that on again after every start of the game.

To start the game with developer mode on, make a second shortcut to `ManiaPlanet.exe` and add two options to its target:

```
"C:\Program Files (x86)\ManiaPlanet\ManiaPlanet.exe" /config=Default /openplanet:developer
```

`Default` is the name of the configuration in the Maniaplanet launcher. If you use another one there, put its name instead. Openplanet's [documentation](https://openplanet.dev/docs/tutorials/writing-plugins) also mentions an option in its settings that turns developer mode on at every start.

- Developer mode loads **every** plugin in that folder, signed or not. Only put plugins there that you trust.
- Playing online and setting Dedimania records has worked for us with developer mode on. A server can detect it, though, and could refuse it.

## What you are compared against

**On a server:** your local record or your Dedimania record, whichever is faster. If you only have one of them, that one. If you have neither, your best run since the map was loaded, and until you have finished once, your personal best.

**In solo:** the ghost you loaded (the fastest one if there are several), otherwise your personal best.

The small label says which one it is: `local`, `dedi`, `session` (since the map was loaded), `ghost` or `PB`. On maps with several laps it also shows your lap time.

Records lists only contain finish times. The checkpoint times come from your own runs: from the replays the game saves when you beat your best, and from runs you finished with this plugin. If you set a record on another PC, its checkpoint times are not known on this one, and your personal best is used instead.

## Settings

Press F3, open Openplanet's settings and choose **CheckpointSplits**.

| Tab | What you find there |
| --- | --- |
| Pop-up | Height, left/right and size (the pop-up is shown while you drag), the small label, and whether it replaces the game's own checkpoint time |
| Clean HUD | Hides the HUD but keeps the checkpoint times, with a switch for every element. 3-2-1-Go, notices and chat stay visible unless you tick them |
| General | "Compare against", if you always want the same kind of time instead of the automatic choice above |
| Comparison | What the plugin knows about you on this map. In solo you can pick a ghost here |

The overlay and the Clean HUD can also be switched on and off in Openplanet's **Plugins** menu.

## What it reads, saves and sends

- It reads the game's own replays in `Replays\Autosaves` to get your best run. It never changes them.
- It saves your runs in `C:\Users\<you>\Openplanet4\PluginStorage\CheckpointSplits`.
- With "Save the server's widgets for debugging" in the General tab it also saves a few text files with what a server shows on screen, in the folder `server_widgets` next to your runs. This is off unless you need it. The files contain your login and stay on your PC. Up to version 1.6.0 it was on, so you may have some; you can delete them.
- It asks Dedimania for the map's records if the server doesn't show a Dedimania time of yours, or when you open the Comparison tab. That happens at most once each time a map loads. The request contains the map's ID, not your name or login.

## Limits

- Made for Canyon and only tested there, in solo and on a Time Attack server, with Openplanet 1.29.20. It may work in Stadium, Valley and Lagoon, but nobody has tried.
- It finds your records by looking for your name in the lists a server shows on screen, in a list with "Local" or "Dedi" in its title. Servers look different, so this may not work everywhere. The Comparison tab shows what was found.

## Why it is not on openplanet.dev

Most of the Maniaplanet code was written with AI (Claude). Openplanet's [plugin terms](https://openplanet.dev/docs/plugin-tos) don't allow such plugins on their site, so please don't submit it there. It also means that it can't be signed and will always need developer mode.

## The code

| File in `src` | What it does |
| --- | --- |
| `Main.as` | Starts everything, adds the menu entries |
| `Splits.as` | Follows your run, chooses what to compare against, saves your runs |
| `Popup.as` | Draws the pop-up and moves the game's own out of view |
| `CleanHud.as` | Hides the HUD |
| `PbReplay.as` | Reads your best run from the game's replays |
| `ServerRecords.as` | Finds your records in the lists a server shows |
| `Dedi.as` | Asks Dedimania for your record |
| `ServerWidgets.as` | Saves what a server shows, for debugging |
| `GUI.as`, `Checkpoints.as` | The original Trackmania (2020) version, not used in Maniaplanet |

## Credits

- The original plugin is [tm-checkpoint-splits](https://github.com/jhett12321/tm-checkpoint-splits) by Blackfeather (jhett12321). If you play Trackmania (2020), use that one. Please don't report problems with this version there.
- The original has no license. This fork is meant for personal use, so please don't republish it.
- `Checkpoints.as` is based on [tm-checkpoint-counter](https://github.com/Phlarx/tm-checkpoint-counter) by Phlarx, and `GUI.as` on [tm-split-speeds](https://github.com/RuurdBijlsma/tm-split-speeds) by Ruurd Bijlsma. Both are under the GPL-3.0.
- The font is [Oswald](https://github.com/googlefonts/OswaldFont), under the SIL Open Font License 1.1.
