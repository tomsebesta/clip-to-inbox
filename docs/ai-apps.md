# Using ClipItTo with AI apps

ClipItTo saves the clipboard as a file. This page shows how to hand that file to an AI app instead of a terminal. The Shortcut saves to Downloads, the app saves to the folder you set.

## Any chat app (Claude, ChatGPT, Gemini, Copilot)

Drag the file into the chat window. Or click **+** and attach a file: **Upload a file** in Claude, **Add photos & files** in ChatGPT, **Upload files** in Gemini.

If ClipItTo saved a folder with `text.md` and `img-01…`, attach the images too. Chat apps read the text of a document, but they don't see images that are only referenced inside it.

If an app refuses `.md`, rename the file to `.txt`. This mostly happens in Claude and in personal Copilot, where `.md` is not in the official list of file types. ChatGPT supports `.md`.

Very long text may hit the app's per-file or context limit, and free plans limit uploads (ChatGPT Free: 3 uploads a day).

## Claude desktop: let it read the folder itself

<!-- OVĚŘIT na Macu: přesné názvy menu a pole, a že Claude soubor přečte -->

With the Filesystem extension, Claude reads your ClipItTo folder directly, so you don't attach anything.

1. Open **Settings > Extensions** (in newer versions **Settings > Desktop app > Extensions**, then **Manage**).
2. Click **Browse extensions**, find **Filesystem** and click **Install**.
3. Add your ClipItTo folder to the allowed directories.

Then ask: "Read the newest file in my ClipItTo folder."

## Projects

Claude Projects and ChatGPT Projects are useful for material you reuse. For a one-off clipboard, just attach the file to the chat.
