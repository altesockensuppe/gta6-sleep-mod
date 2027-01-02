# GTA 6 Sleep Mod

Sleep in your car or in a motel to get rid of the "Tired" status in GTA VI.
Story mode only. Runs on the VODKA launcher with the VISE script extender.

| Place | Condition | Effect |
| --- | --- | --- |
| Car | driver's seat, standing still for 2 s (6 s if awake for less than 16 h) | no longer tired |
| Car, Jason and Lucia both in it | the same | both no longer tired, and their relationship gets better |
| Motel | on foot, within 40 m of one of nine motels (marked on the map) | costs $120, no longer tired, health and stamina restored |

Confirm the prompt, then choose the alarm like with a bed in the game:

| Button | Action |
| --- | --- |
| A | sleep until the time shown |
| X / Y | next / previous alarm: Morning 07:00, Noon 12:30, Evening 18:00, Night 00:01 |
| B | back |

## Languages

English and German. The mod follows the language of the game and uses English for all others.
To choose one yourself, set `LANG = "en"` or `LANG = "de"` in the `CFG` block at the top of `scripts/sleep_mod.luau`.

To add a language, copy a block in the `TEXT` table of that file and translate it.

## Requirements

- GTA VI **1.0.2.1 (Series X build)**. On any other build the plugin refuses to work.
- VODKA with **VISE 1.1.0** or newer

## Tested versions

GTA VI 1.0.2.1, VODKA 0.9.2, VISE 1.1.0, on Bazzite Linux (Proton).

| Mod version | Status |
| --- | --- |
| 1.0.0 | sleeping confirmed in the game: "Tired" is gone, also after saving and restarting |
| 1.3.1 | sleeping in the car and the automatic language confirmed in the game; motel positions and payment not yet |
| 1.3.2 | new: icon for "Motels" in the list of the map, not yet confirmed in the game |
| 1.4.0 (current) | sleeping in the car together confirmed in the game: both are rested; a rising relationship not yet, it was already at 100 in the test |

Windows is untested.

## Installation

1. Back up your saves.
2. Quit the game.
3. Copy the contents of `plugins` and `scripts` into the folders of the same name of your VODKA installation
   (`sleep_mod.asi`, `sleep_mod.luau` and the folder `sleep_mod` with the map icon).
4. Start the game.

For a Linux gaming PC reachable over SSH, `HOST=<pc> ./install.sh` does this including the save backup
(`--wait` waits for the game to end, `--remove` uninstalls).

## Good to know

- Sleeping is blocked while wanted, during missions, cutscenes and character switches, and with the phone open.
- Jason and Lucia get tired separately. Each of them has to sleep, unless both sit in the car: then the prompt reads
  "Sleep in car together" and counts for both. In a motel only the character you play is rested.
- The relationship boost is the event the game itself uses when the two get intimate at a safehouse. The game decides
  how much it counts and keeps to the limits of the story, so the value may stay the same. It works once every 12 game
  hours (`BOND_PAUSE_H`).
- Hunger keeps running while you sleep.
- Settings (language, price, distances, alarm times) are in the `CFG` block at the top of `scripts/sleep_mod.luau`.
- The plugin writes to game memory: only the 4-byte time of the last sleep, and only after checking that the record
  belongs to the character who sleeps. It uses no hooks, no network and no files.
- The plugin still reports version 1.2.0 in the log. It has not changed since then.
- Problems? Search `vise.log` for `sleep_mod`. VISE overwrites this file at every game start.

## Build and test

    ./build.sh                                 # needs clang, lld-link, llvm-dlltool
    LUAU=/path/to/luau tests/run.sh            # add HEAP=heap.bin to test the plugin too

`tests/dump_heap.py` creates `heap.bin` from the running game (read-only). Do not publish that file, it contains
game memory.

## License

MIT, see `LICENSE`. Uses or builds on VISE (`vise.h`), Kerosene (record layout and checks) and ViceHook (motel
positions), all MIT; their licenses are in `third_party/`.
