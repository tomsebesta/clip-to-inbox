# AGENTS.md: setting up Clip It for a user

You are an AI assistant (Claude Code, Codex, Cursor or similar) helping a user build and set up this menu bar app on their Mac. The user may not be a developer. Explain briefly what you do, ask before changing anything on their system, and never use `sudo`.

Names, the bundle ID and the repository URL come from `config.env`. Read it first. Below, `<APP_NAME>` is `APP_NAME` from that file and `<BUNDLE_ID>` is `BUNDLE_PREFIX.APP_SLUG` (for example `cz.tomsebesta.clip-to-inbox`).

## 1. Check the system

```sh
sw_vers -productVersion   # needs 13.0 or later
xcode-select -p           # prints a path if the Command Line Tools are installed
```

If `xcode-select -p` fails, run `xcode-select --install`. A system dialog opens; tell the user to click Install and wait. Check again with `xcode-select -p` every 30 seconds or so until it succeeds (it takes a few minutes). A full Xcode is not needed.

## 2. Build

From the repository folder:

```sh
./test.sh     # optional; uses private pasteboards, the user's clipboard is not touched
./build.sh    # builds "<APP_NAME>.app" into ~/Applications
```

If a copy of the app is already running, quit it first (right-click the icon > Quit) and start it again after the build.

## 3. Ask where files should go

Ask the user: "Where should the clipboard be saved? The default is your Downloads folder." Suggest a folder their AI tools already read, if they have one. If they choose something other than Downloads:

```sh
mkdir -p "<folder>"                                  # only if it doesn't exist and the user agrees
defaults write <BUNDLE_ID> folder "<folder>"
```

The user can change it later from the menu (right-click > Change Folder…).

## 4. Start it and turn on launch at login

```sh
open ~/Applications/"<APP_NAME>.app"
~/Applications/"<APP_NAME>.app"/Contents/MacOS/<EXECUTABLE> --enable-login
```

`<EXECUTABLE>` is `APP_NAME` without spaces. If the output says it is waiting for approval, System Settings opens at General > Login Items: tell the user to switch the app on there. macOS shows it as from an unidentified developer because it was built and signed on this Mac; that is expected.

## 5. Test with the user

Do not overwrite the user's clipboard without asking, they may have something on it.

1. Ask the user to copy a long text (a chat answer, a web page) and click the new icon in the menu bar (a speech bubble with an arrow pointing down).
2. The first time, macOS asks whether the app may access the folder. Tell the user to click Allow.
3. The icon shows a check mark for two seconds. Check that a new `.md` file is in the folder, and that it matches the clipboard:

```sh
ls -t "<folder>" | head -3
pbpaste | cmp - "<folder>/<newest file>.md" && echo identical
```

Also try a web page with an image: it becomes a folder with `text.md` and `img-01.png`.

## 6. Explain it to the user

- **Click** the icon: save the clipboard as a file in the folder.
- **Right-click**: menu with Save Clipboard, Open Folder, Change Folder…, Launch at Login, About, Quit.
- Check mark = saved and verified. Exclamation mark = nothing saved (empty clipboard, copied files) or an error; with notifications allowed, the reason is shown.
- After every rebuild, macOS asks for folder access again. That is normal for apps built at home.

## Useful commands

```sh
<app binary> --help            # all options
<app binary> --folder          # current target folder
<app binary> --login-status
<app binary> --disable-login
<app binary> --save            # save the clipboard once, without the menu bar
```

## If you change the code

Keep the logic in `Sources/ClipCore` (no UI there) and the menu bar app in `Sources/ClipIt`. Tests in `Sources/ClipItTests` must use a named pasteboard (`NSPasteboard(name:)`) released after the test, never `NSPasteboard.general`, and write only to a temporary folder. Run `./test.sh` before `./build.sh`.
