# ClipItTo

*Clip It Like You Mean It*

A menu bar button for macOS that saves whatever is on your clipboard as a Markdown file, in one click, however long it is.

## The problem

Pasting a long text into an AI is unreliable. In a terminal session, a big paste gets collapsed into a placeholder or cut. In a chat window in the browser or an app, long pastes get truncated or silently turned into an attachment you can't check. What always works is a file in a folder the AI can read.

So: copy, click the icon, and the clipboard lands in your folder as `2026-01-31-142501.md`. Byte for byte, with every diacritic, emoji, table and code block intact. Images from web pages and notes are saved next to the text.

## Two ways to get it

| | Shortcut | App |
|---|---|---|
| For | everyone | people who don't mind building from source |
| Time | 1 minute | about 5 minutes, with an AI assistant |
| Saves | plain text as `.md` only | everything in the table below, with a check |
| Lives in | the Shortcuts menu bar | its own menu bar icon |

Not using AI in a terminal? See [docs/ai-apps.md](docs/ai-apps.md) for getting the file into Claude, ChatGPT and others.

### Shortcut (1 minute)

Build it once in the Shortcuts app:

1. Open **Shortcuts**, click **+**, name the shortcut "ClipItTo".
2. Add **Get Clipboard**, then **Get Text from Input**. (Without the second action you would get `.rtf` or `.html` files instead of plain text.)
3. Add **Current Date**, then **Format Date** on it: set *Date Format* to **Custom** and the format to `yyyy-MM-dd-HHmmss`.
4. Add **Text** and put the *Formatted Date* variable in it, followed by `.md` (the result looks like `2026-01-31-142501.md`).
5. Add **Set Name** of the text from step 2 to that *Text*, then **Save File** to **Downloads** with **Ask Where to Save** switched off.
6. In the shortcut's details, switch on **Pin in Menu Bar**. Optionally give it a keyboard shortcut.

<!-- screenshot zkratky doplní autor -->

The Shortcut handles text only. If the clipboard holds just an image, or a page with images, use the app: it keeps the images next to the text.

### App (5 minutes with an AI assistant)

Open this folder in an AI coding assistant (Claude Code, Codex, Cursor...) and say:

> Build and set up this app for me, following AGENTS.md.

The assistant checks your developer tools, builds the app, asks where files should go and turns on launch at login. [AGENTS.md](AGENTS.md) has the exact steps, so you can also follow them yourself.

## What gets saved

Files are named by the time of saving, `YYYY-MM-DD-HHMMSS`. If the name is taken, `-2`, `-3`... is added. Nothing is ever overwritten.

| Clipboard | Result |
|---|---|
| text, including Markdown from the Copy button in ChatGPT or Claude | `<time>.md`, byte for byte the same as the clipboard |
| a web page, note or document **with images** (Safari, Chrome, Notes, Word, Pages) | folder `<time>/` with `text.md` and `img-01.<ext>`, `img-02.<ext>`..., each image linked as `![](img-01.<ext>)` where it was in the text; images that are only online (`https://`) are downloaded, or taken from the clipboard when Safari put them there |
| a web page whose images can't be downloaded (offline, blocked, too big) | the same, but those images stay `![](https://...)` links; if none could be downloaded, just `<time>.md` |
| formatted text **without images** | `<time>.md` from the plain text |
| only an image (screenshot to clipboard, Copy Image) | `<time>.png` |
| files copied in Finder | nothing yet, you get a message |
| empty clipboard | nothing, you get a message |

Images keep their original format, so `<ext>` is `jpg`, `png`, `gif`, `webp` or `svg` as found. Only formats that most Markdown viewers can't show (TIFF, HEIC and similar) are converted to `png`. An image-only clipboard is always saved as `<time>.png`. When the original file name is known and meaningful (RTFD attachment, local `file://` image, the last part of a web address without `?...`), it is kept: `img-01-Graf-tržeb-Q3.png`. Spaces become `-`, `/ : \ ? * " < > | ( ) [ ] # %` are dropped, the name is cut to 60 characters. Meaningless names (`clip_image001`, `image2`, `Pasted Graphic 2`, numbers only, UUIDs and hashes, CDN hashes like `3f9a…-1200x800`) and `data:` images get plain `img-01.<ext>`. The alt text in Markdown is unchanged. The same web image used twice on a page is saved once.

HTML that points to a local image on your Mac (`file://`, which Word does) gets that image copied into the folder.

Images from a web page come from the clipboard in Safari and from the web in Chrome. Safari copies the images of the selection along with the text (as a web archive), so the app writes those bytes and makes no request for them. Chrome copies only their addresses, so they are downloaded. An image Safari didn't include is downloaded the same way. The browser copies every image in the selection, ads included: for a clean clip, select just the article.

Images behind `https://` (and `http://`) are downloaded when you click, with these rules:

- Only a plain `GET` over HTTPS. `http://` addresses are fetched as `https://`, as browsers do on secure pages; a site that has no HTTPS keeps the link. No cookies, no saved logins, no cache, nothing is kept between saves.
- Addresses written as a local IP (`127.x`, `10.x`, `192.168.x`, `172.16–31.x`, `169.254.x`, IPv6 local ranges, and any IP in octal, hex or shortened form), local names (`localhost`, `*.local`, `*.internal`) and addresses with a user name or password are never contacted, not even after a redirect; a public name whose DNS points to a local IP is not caught. At most 5 redirects.
- At most 20 MB per image, 200 MB and 200 images per save, 20 seconds per image and 60 seconds for the whole save. Whatever doesn't fit stays a link.
- The bytes must really be an image (PNG, JPEG, GIF, WebP by their first bytes; SVG only when the server says SVG and the file starts like one; HEIC, AVIF and similar are converted to `png`). A login page or an error page is never saved as an image. The extension comes from the real format, not from the address.
- An image that fails never stops the text: it stays a `![](https://...)` link and the notification says how many.
- Images taken from Safari's clipboard follow the same limits and the same image check, and count toward the same 200 images and 200 MB.
- Tracking pixels and spacers are left out. An image the HTML sizes at 2×2 px or less (`width`/`height` attribute or inline `style`; one side given is enough) is never requested. An image that turns out to be 2×2 px or less after downloading is thrown away. Either way it disappears from the text (its alt text stays), so no Markdown viewer loads it later, and it isn't counted as not downloaded. Images without a size in the HTML are downloaded as usual.

While images download, the icon shows an arrow; the menu bar stays responsive; a second click during that time only beeps.

Downloading is on by default. Switch it off with **Download Web Images** in the menu, or `defaults write cz.tomsebesta.clip-to-inbox downloadImages -bool false`. Then images behind `https://` stay links, as in a mail client that blocks remote images, and the app makes no network request at all. Off also means no web images from Safari's clipboard: the result is the same in every browser. Worth it if you often clip e-mails: their images can be tracking pixels that tell the sender you opened the mail.

### Source header

Switch on **Add Source Header** in the menu, or `defaults write cz.tomsebesta.clip-to-inbox sourceHeader -bool true`, and every Markdown file (`<time>.md` or `text.md`) starts with where it came from and when:

```
---
source: "https://example.com/article"
saved: "2026-01-31T14:25:01+01:00"
---
```

`source` is the address of the page: Chrome puts it on the clipboard, Safari has it in its web archive. When the clipboard doesn't say (Word, Notes, a chat app), the line is left out and only `saved` stays. There is no title: browsers don't copy it. Images (`<time>.png`) get no header. Off by default; then the file is exactly what it was before, byte for byte the clipboard for plain text.

After writing, the app reads the file back and compares it with what it meant to write. The icon shows the result for two seconds: a check mark when saved, a warning triangle when not. If you allow notifications, you also get the file name, the number of characters and images, and how many web images stayed links.

The app connects only to the image addresses in what you copied that weren't on the clipboard already, only when you click (never with Download Web Images off), and collects nothing.

## Using the app

- **Click** the icon: save the clipboard.
- **Right-click** (or Control-click): a header with the claw icon and **ClipItTo**, the tagline *Clip It Like You Mean It* (both not clickable) and **by tomsebesta.cz**, which opens [tomsebesta.cz](https://tomsebesta.cz) · Save Clipboard · Open Folder · Change Folder… · Saving to: *folder name* (a gray info line, hover for the full path) · Download Web Images (on/off) · Add Source Header (on/off) · Launch at Login · About ClipItTo · Quit.

The default folder is `~/Downloads`. The first time the app writes there, macOS asks whether it may access the folder.

## Install by hand

You need macOS 13 or later and the Command Line Tools (`xcode-select --install`, no full Xcode needed).

```sh
git clone https://github.com/tomsebesta/clip-to-inbox.git
cd clip-to-inbox
./test.sh       # optional: runs the tests, does not touch your clipboard
./build.sh      # builds "ClipItTo.app" into ~/Applications
open ~/Applications/"ClipItTo.app"
```

Settings from the command line:

```sh
defaults write cz.tomsebesta.clip-to-inbox folder ~/Documents/clips      # target folder (restart the app)
defaults write cz.tomsebesta.clip-to-inbox downloadImages -bool false    # keep web images as links, no network
defaults write cz.tomsebesta.clip-to-inbox sourceHeader -bool true       # start files with source address and time
~/Applications/"ClipItTo.app"/Contents/MacOS/ClipItTo --enable-login         # launch at login
~/Applications/"ClipItTo.app"/Contents/MacOS/ClipItTo --help                 # all options
```

## Tip: AI in the terminal can read the clipboard itself

If you work with an AI in the terminal (Claude Code, Codex), you can also just ask it to run `pbpaste`. The button is for the moments when no session is running yet, when you want to keep the text, or when you work in a chat window that can't read your clipboard.

## FAQ

**Why does macOS ask for folder access again?**
The app is signed ad hoc on your own Mac, not with a paid Apple certificate. Every new build looks like a new app to macOS, so after each `./build.sh` it asks once more for access to the folder. Click Allow.

**Why does Login Items say "unidentified developer"?**
Same reason: the app is built and signed on your Mac, not by a registered Apple developer. It is the app you just built from this source code.

**Why not the App Store or a download?**
That needs a paid Apple developer account and notarization, and an unsigned app to download looks suspicious, rightly so. Building from source keeps it free and lets you read every line before you run it.

**Does it keep a clipboard history?**
No. It saves only when you click, only to your folder.

## Renaming your copy

The name lives in one place, [config.env](config.env): display name, tagline, author line and its link (`APP_AUTHOR`, `APP_AUTHOR_URL`; leave `APP_AUTHOR` empty to hide it), repository name (also the end of the bundle ID), GitHub account and bundle ID prefix. Change it there, replace the old name in `README.md` and `AGENTS.md`, and run `./build.sh` again. A new bundle ID starts with fresh settings, so set the folder and launch at login again.

## License

MIT, see [LICENSE](LICENSE). Made by Tomáš Šebesta.
