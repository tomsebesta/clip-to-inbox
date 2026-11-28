# AGENTS.md: setting up ClipItTo for a user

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

`<EXECUTABLE>` is `APP_NAME` without spaces. Launch at login is turned on from the command line with `--enable-login`. Then verify the result:

```sh
~/Applications/"<APP_NAME>.app"/Contents/MacOS/<EXECUTABLE> --login-status
```

`Launch at login: enabled` means done. If it says "waiting for approval" (state `requiresApproval`), open System Settings > General > Login Items (`--enable-login` tries to open it) and tell the user to switch the app on there, then run `--login-status` again. macOS shows it as from an unidentified developer because it was built and signed on this Mac; that is expected.

## 5. Test with the user

Do not overwrite the user's clipboard without asking, they may have something on it.

1. Ask the user to copy a long text (a chat answer, a web page) and click the new icon in the menu bar (a claw / pincer with open tips).
2. The first time, macOS asks whether the app may access the folder. Tell the user to click Allow.
3. The icon shows a check mark for two seconds. For **plain text**, check that a new `.md` file is in the folder and matches the clipboard:

```sh
ls -t "<folder>" | head -3
pbpaste | cmp - "<folder>/<newest file>.md" && echo identical
```

`pbpaste | cmp` applies only to plain text. For a **web page with images** (or Notes, Word, Pages) the expected result is a folder `<time>/` containing `text.md` and `img-01.<ext>`, `img-02.<ext>`..., and `text.md` links each image as `![](img-01.<ext>)`. Open `text.md` and check that the images are where they were on the page. Don't compare it with `pbpaste`: it is converted Markdown, not the plain clipboard text.

Images keep their original format, so `<ext>` is `jpg`, `png`, `gif`, `webp` or `svg`; TIFF and HEIC are converted to `png`. An image-only clipboard is saved as `<time>.png`. When the original file name is known and meaningful (RTFD attachment, local `file://` image, last part of a web address), it is kept: `img-01-Graf-tržeb-Q3.png`. Spaces become `-`, `/ : \ ? * " < > | ( ) [ ] # %` are dropped, the name is cut to 60 characters. Meaningless names (`clip_image001`, `image2`, `Pasted Graphic 2`, numbers only, UUIDs and hashes) and `data:` images get plain `img-01.<ext>`. The alt text in Markdown is unchanged. HTML with a local `file://` image (Word) gets the image copied into the folder. Images behind `https://` or `http://` are downloaded (HTTPS only, plain GET, no cookies; max 20 MB per image, 200 MB and 200 images per save, 20 s per image, 60 s in total; never `localhost`, `.local` or addresses written as a local IP; a public name that resolves to a local IP is not caught). An image that fails stays a `![](https://...)` link and the notification says how many were not downloaded; the text is always saved. Tracking pixels (sized 2×2 px or less in the HTML, or found to be that small after download) are not requested or are thrown away, and are dropped from the text. While images download, the icon shows a down arrow. Downloading is on by default; if the user clips e-mails and doesn't want tracking pixels loaded, switch it off in the menu (Download Web Images) or with `defaults write <BUNDLE_ID> downloadImages -bool false`. Off means no network request at all; web images stay links. Safari puts the images of the selection on the clipboard, so those are written without downloading; Chrome copies only addresses, so its images are downloaded. The browser copies every image in the selection, ads included: for a clean clip, select just the article.

## 6. Explain it to the user

- **Click** the icon: save the clipboard as a file in the folder.
- **Right-click**: menu with a header at the top: the claw icon and APP_NAME (not clickable), the tagline from APP_TAGLINE (gray italic, not clickable), "by APP_AUTHOR" (opens APP_AUTHOR_URL in the browser), then a separator, Save Clipboard, Open Folder, Change Folder…, an info line "Saving to: <folder name>" (gray, not clickable), Download Web Images (check mark = on), Add Source Header (check mark = on: each Markdown file starts with a YAML block with `source`, the page address when the clipboard has one, and `saved`, the time; `defaults write <BUNDLE_ID> sourceHeader -bool true`), Launch at Login, About <APP_NAME>, Quit.
- Check mark = saved and verified. Warning triangle = nothing saved (empty clipboard, copied files) or an error; with notifications allowed, the reason is shown. Down arrow = downloading images from the web, wait a moment.
- After every rebuild, macOS asks for folder access again. That is normal for apps built at home.

## Useful commands

```sh
<app binary> --help            # all options
<app binary> --folder          # current target folder
<app binary> --login-status    # enabled / waiting for approval (requiresApproval) / disabled
<app binary> --disable-login
<app binary> --save            # save the clipboard once, without the menu bar
```

## If you change the code

Keep the logic in `Sources/ClipCore` (no UI there) and the menu bar app in `Sources/ClipIt`. Tests in `Sources/ClipItTests` must use a named pasteboard (`NSPasteboard(name:)`) released after the test, never `NSPasteboard.general`, and write only to a temporary folder. Tests never use the internet: web images go through the `FakeWeb` URLProtocol (`WebImageFetcher(protocolClasses:)`) or `NoImageFetching`. Download limits and blocked hosts live in `Sources/ClipCore/WebImages.swift`. Run `./test.sh` before `./build.sh`.
