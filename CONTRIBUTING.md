# Contributing
We are always looking for new contributors! TinkerGame has a lot of parts and a lot of features, so there's always something to contribute.

## How to Contribute
TinkerGame is written in Bash. The `tinkergame` file in the repository root is a thin entry point; the actual code lives in the `lib/` modules it sources (see [Code Layout](#code-layout)). If you know any Bash, feel free to jump in and look around the code. It might seem a little daunting at first but just play around and you'll get the hang of it. I also recommend reading through the `tinkergame.log` file. The log for the most recent launch can be found in `/dev/shm/tinkergame`. This can give you a sense for the flow of the script and how all the functions connect together.

Given that TinkerGame is a Linux utility, you will probably have a smoother time developing on Linux. This includes on Steam Deck.

## Where to Contribute
You don't have to be a developer to get involed with TinkerGame! Here are some ideas on where contributions would be welcome:
- Reporting bugs and suggesting issues on the [issue tracker](https://github.com/360900/tinkergame/issues).
- Fixing bugs you encounter or bugs listed on the issue tracker.
- Helping improve existing features, especially with ModOrganizer 2 and Vortex Mod Manager integration.
- Optimisation improvements
- Suggest improvements to the wiki's documentation.
- Update any existing translations or submit a new translation.

## Submitting Pull Requests
So you've made a feature and you're ready to submit a PR - Awesome! Where applicable please outline your changes and rationale to help with the review process, please don't open blank PRs.

### Standards
A good PR will target a specific area or specific feature, and have a clear improvement on that area. If your PR addresses a specific ticket on the issue tracker, feel free to mention it so that the issue can be automatically closed upon merge.

Reviewing PRs may take time, and to help with this please consider the size and scope of your PRs before submission. There is no hard and fast rule on how to scope your PRs, but it would be slightly preferable to submit several small PRs for easier review rather than one large PR.

You are free to open draft PRs as well if your feature is still in the works but not quite ready for a full review yet. Feel free to ask for advice or review on specific elements in a draft PR.

### Naming
There are no strict rules on how to name or format your pull requests. Just try to make it descriptive, informative and keep it clean :-)

### Versioning
**Note:** Version strings don't have to be updated when submitting PRs with no code updates. You're still free to do so, but it isn't really necessary if you're not touching `tinkergame`. It is cleaner for me though! :-)

Before a Pull Request can be merged, the `PROGVERS` should be bumped. This value controls how config files are versioned, and how new data is pulled into them. TinkerGame follows [Semantic Versioning](https://semver.org) with a pre-release suffix while it is in alpha or beta: `vMAJOR.MINOR.PATCH-stage.N`, e.g. `v0.1.0-alpha.1`. Anything may change at any time while the major version is `0`.

In practice, *only the number after the stage needs to be changed by you*: bump the counter for each release (`v0.1.0-alpha.1` -> `v0.1.0-alpha.2`). The `MINOR` version is bumped (and the counter reset) by the maintainer when a batch of features lands (`v0.2.0-alpha.1`). Once the app is feature-complete, the stage moves to `beta` (`v0.2.0-beta.1`), and the suffix is dropped entirely for a stable release (`v1.0.0`). Git tags match `PROGVERS` exactly.

That means, if you're developing a bugfix on top of `v0.1.0-alpha.1`, you would set the string to `v0.1.0-alpha.2`.

During development, you can set `PROGVERS` to any value you want, but you may want to suffix it with the branch name in brackets. If your branch is called `awesomer-tinkergame`, then your version string during development might be `v0.1.0-alpha.2 (awesomer-tinkergame)`. Before merging, however, this should be cleaned up once all feedback is addressed. You may also update the string during a rebase.

When bumping `PROGVERS`, please also bump `pkgver` in `packaging/arch/PKGBUILD` to match, but note that Arch does not allow dashes in `pkgver`: drop the leading `v` and write the pre-release stage with dots (`v0.1.0-alpha.1` becomes `0.1.0.alpha.1`). CI checks that both stay in sync.

See also: **[Development Tips/Testing your Development Version](#testing-your-development-version)**.

### Commit History
You can open a Pull Request with several commits, GitHub's "Squash and Merge" option is usually used when merging PRs.

Merge commit names may be adjusted from the Pull Request title in an attempt to make the purpose clearer. Please try to name your pull requests descriptively, and if you'd _really_ prefer no rename, please mention so in your description.

### Translations
If you edit any of the language files when contributing, add the string to **all** the other language files *or* update the string in other language files too if it is untranslated. For example, if you add a string to `english.txt`, and that same string is untranslated in `dutch.txt`, just copy the English string into `dutch.txt`.

The placement of the strings does not matter but try to keep related strings grouped together where possible.

You are also free to translate the string, if you speak the language. But if not, the English string will be fine.

## Development Tips
This section has some tips and guidance to help with writing code for TinkerGame.

### Code Layout
The `tinkergame` entry point resolves the library directory (`lib/` next to the script for development, `$PREFIX/share/tinkergame/lib` when installed, overridable with `TINKERGAME_LIBDIR`), defines a few `TGSRC_*` path variables used by self-inspecting code, and sources the modules in order before calling `main`. The modules are grouped by area:

- `lib/core/` -- bootstrap, paths, logging, i18n, cleanup, VDF helpers, small utilities
- `lib/config/` -- config defaults, loading, saving, migration, management
- `lib/gui/` -- YAD menus, dialogs, window geometry, settings entries
- `lib/launch/` -- the game launch pipeline (argument parsing, Proton/Wine setup, VR, ReShade, SpecialK, gamescope, prefix handling)
- `lib/steam/` -- Steam data integration (libraries, appinfo, non-Steam games, compat tool registration)
- `lib/mods/` -- mod manager integrations (Vortex, MO2, HedgeModManager)
- `lib/tools/` -- downloads and external tool management
- `lib/cli/` -- command line dispatch, help, compatibility tool CLI
- `lib/deck/` -- Steam Deck specific handling

Modules must not be executed directly; they are sourced by the entry point. Some code greps module sources at runtime (for example the settings menu greps `lib/gui/settings-entries.sh` for its field definitions) -- the `TGSRC_*` variables in the entry point point at these files, so if you move a file containing such a `#START.../#END...` marker block, update the entry point accordingly.

### Adding a Config Option
The single source of truth for configuration options is `data/options.def`, a TSV file with one row per option: `scope<TAB>key<TAB>default<TAB>description`. The scope is one of `url`, `gui`, `global` or `default_template`; the default is the shell expression used verbatim in `lib/config/defaults.sh`; the description is a template (usually a `$DESC_*` reference) that gets expanded into the `## ` comment written above each key in config files.

When adding or changing an option:

1. Edit `data/options.def`.
2. Run `tools/gen-options.sh` to regenerate `lib/config/defaults.sh` (the generated file is committed; CI fails if it drifts from `data/options.def`). `tools/gen-options.sh --check` just verifies the committed file is up to date.
3. Add the matching `GUI_*` label and `DESC_*` description strings to **all** language files in `lang/` (see [Translations](#translations)).
4. Where the option takes effect, read it from the environment as usual (`loadCfg` exports every key). Writers and upgraders pick the option up automatically: `saveCfg` writes it into fresh configs, and `updateConfigFile` appends it to existing configs when they get upgraded to the current version (a timestamped backup of the old file is kept in `~/.config/tinkergame/backup/`).
5. Regenerate the wiki's [Configuration Options](https://github.com/360900/tinkergame/wiki/Configuration-Options) page with `tools/gen-wiki-options.sh > <wiki clone>/Configuration-Options.md`.

At runtime the schema is loaded by `lib/config/schema.sh` (functions `tgSchemaKeys`, `tgSchemaHasKey`, `tgSchemaDesc`, `tgExpandDesc`). The `tinkergame set` command uses it to validate entries.

### Adding a CLI Command
The command tree is driven by `data/commands.def`, a TSV file with one row per command: `group<TAB>verb<TAB>argstring<TAB>summary`. The group `General` holds top-level commands; every other group becomes a `tinkergame <group> <verb>` command. The argstring and summary feed the generated listing in `tinkergame help`.

When adding or changing a command:

1. Edit `data/commands.def`.
2. Add the case body to the matching `tgCmd*` function in `lib/cli/dispatch.sh` (or a new `tgCmd<Group>` function plus a route in `commandline`). Bodies read their arguments after the sub-verb (`$1`, `$2`, ...), because the group dispatcher shifts the group word away. Unknown sub-verbs should fall back to `howto`.
3. If the command needs more explanation than one summary line, add a detail block to `howto` in `lib/cli/help.sh`. Use tab-indented `echo` lines only - the smoke test fails on echo lines with leading spaces.
4. If the command is spawned by the GUI (MainMenu buttons, tray icon, generated desktop files), update those call sites too, and note the change in `MIGRATION.md`.

At runtime the registry is loaded by `lib/cli/registry.sh` (functions `tgCmdGroups`, `tgCmdGroupVerbs`, `tgCmdHas`, `tgCmdArgs`, `tgCmdSummary`). Commands used by Steam itself (`run`, `waitforexitandrun`, `lang=`) are not in the registry; they fall through the `commandline` catch-all silently and must keep doing so.

### Use ShellCheck
Run `shellcheck tinkergame lib/*/*.sh` with the ShellCheck version provided by your distribution. Note that a few checks (for example SC2153, SC2119 and SC2120) are disabled in the module headers, because variables are assigned in one module and used in another, which per-file analysis cannot see.

There is an awesome utility called [ShellCheck](http://shellcheck.net/) which helps ensure shell code is bug-free. It is strongly recommended to use this when developing for TinkerGame, it's a good way to catch bugs and write well structured code.

There may be rare instances where ShellCheck is a bit *too* helpful. In cases like that, you can add a `shellcheck disable` check to your code. In Pull Requests and/or in a comment near that section, please note the reason for disabling that ShellCheck warning.

For more information on what causes ShellCheck issues, each of its error/warning/etc has a wiki page that can give information on how to resolve the problem.

### Clearing Temp Files
Before running development builds, it can be a good idea to clear out the `/dev/shm/tinkergame` folder. Before each execution you can run `rm -rf /dev/shm/tinkergame`.

If you want to test TinkerGame from a "clean" slate, you can optionally use this Python script by [tetoNidan](https://github.com/tetoNidan) to remove any TinkerGame related files: https://gist.github.com/tetoNidan/27223269c35cb922988b6b05858d0f37/ - This may be useful to do if you want to test TinkerGame on another machine from as fresh of a state as possible.

### Testing your Development Version
There are a few ways to test features you're developing for TinkerGame. One of the first things you should do is change the `PROGVERS` at the top of the script. For development purposes you can set this to anything you like, as this will help you ensure you are definitely running the development version of TinkerGame. You could append `-dev` to the end of the `PROGVERS`, for example.

To run your development version of TinkerGame, you can simply run `./tinkergame` to execute the script. You can check the version with `./tinkergame version`.

To run your development version of TinkerGame through Steam, you can run `./tinkergame compat add` and then launch your game through Steam. You shouldn't need to restart Steam for this change to take effect, as it should just change the symlink in Steam's `compatibilitytools.d` folder to point to your development script.

Once you're done with development, you can go back to using your regular TinkerGame version in one of the following ways depending on how you installed TinkerGame:
- For package manager installations, root installs (with `sudo make install`), or if TinkerGame is otherwise on your `PATH` (like on Steam Deck with ProtonUp-Qt), you can run `tinkergame compat add` from **outside** of your TinkerGame development folder. This will point the symlink in Steam's `compatibilitytools.d` folder back to the original script and not your development script.
- For non-root installs, locale the folder where your original TinkerGame script is stored and run `./tinkergame compat add`. This will point the symlink in Steam's `compatibilitytools.d` folder to the script you are currently executing instead of the development script.

You can then verify that you are using the correct version again by running TinkerGame through Steam and checking the version on the Main Menu.

### Text Editors
You can use any text editor you like to develop TinkerGame, since it is just a Bash script and ShellCheck will do the linting work for you. If you need some recommendations, [Kate](https://apps.kde.org/kate/), [KWrite](https://apps.kde.org/kwrite/) and [Geany](https://www.geany.org/) have been tested and work very well. [VSCodium](https://vscodium.com/) has also been tested, however note that VSCodium's default Bash language server and syntax highlighting often breaks. This has not been observed in other text editors.

### Navigation and Logging
TinkerGame is a big script. Like, **really** big. To help you navigate around, you should search the language files for a string and copy the string's key (e.g., `GUI_MO2MODE`) and use your text editor's "Find" function to locate that string. It might happen that the string appears in multiple places, but this can help serve as a good starting point for finding the area of the code that you're wanting to work on.

As mentioned, using the `tinkergame.log` file in `/dev/shm/tinkergame` can be really useful when getting started. Each log statement is in the format `DATETIME STATEMENT_TYPE - FUNCNAME - LOG_STATEMENT`. Each log starts with the current date and time from your system (e.g. `Mon 31 Oct 00:00:00 UTC 2022`). After this is the type of statement, denoting whether it's a `WARN`ing, or `INFO`rming, or an `ERROR`. Then the last part of each log is the actual log message itself, such as `started TinkerGame from /path/to/script`. An example log message might look like this: `Mon 31 Oct 00:00:00 UTC 2022 initAID - Set AID from STEAM_COMPAT_APP_ID to '1454400'`.

If you want to help trace how your code is executing, you can add your own logging statements with the `WRITELOG` function. For example: `writelog "INFO" "${FUNCNAME[0]} - This is a log message"`. This will log an `INFO` that says `This is a log message`. Using `${FUNCNAME[0]}` is what puts the function name your code is executing from into the logging message.

## Translations
Any contributions related to translations are always welcome, whether it's an update for untranslated strings in an existing language, an overhaul to improve an existing translation, or a brand new translation! The current maintainer of TinkerGame only speaks English, so you are more than welcome to contribute a PR to add a translation.

To update a translation, open the translation file and start updating the strings. If you need a reference, the `english.txt` translation file is probably the most correct and up-to-date so it could be a good reference point on how to translate a given string.

To start writing a new translation, it is recommended to use `english.txt` as your base as this is the most up-to-date translation available. Duplicate this file and start translating the strings. As there are hundreds of strings you don't have to update all of them, but **don't** remove the strings you cannot or have not translated. If you run into this, just leave the string untranslated.

In future, you are always welcome to come back and improve your translation. More and more strings will be added as TinkerGame grows, and translations can quickly become outdated. Don't be afraid to keep an eye on the repository and submit PRs to update the translation strings, even if it's only one or two lines each time.

### Using Steam Client Strings
Some strings in use by TinkerGame are taken from other sources, including the Steam Client. SteamDatabase is a useful resource that contains frequently-updated information extracted from the Steam Client itself including [localisation information](https://github.com/SteamDatabase/SteamTracking/tree/master/ClientExtracted/steamui/localization). By checking the `shared_<langname>.json` files you can see the strings in use by the Steam Client.

These JSON files use a different format to what is used by TinkerGame's language files, so to bridge the gap, a Python snippet is provided below to convert strings copied and pasted from the SteamDatabase JSON files mentioned above, to the format used by TinkerGame's language files. Simply paste the strings into a file called `strings.txt` in the same directory as the Python script file, and it will print out the converted strings. These can then be used to overwrite any existing strings with these keys.

```python
# Might be more appropriate to rewrite this in Bash at some point, huh?
with open('strings.txt') as instrings:
    for s in instrings:
        keyval_split = s.split(':')

        string_key = keyval_split[0].strip()
        string_val = keyval_split[1].strip()[:-1]

        formatted_string_key = string_key.replace('"', '').upper()

        print(f'{formatted_string_key}={string_val}')
```
