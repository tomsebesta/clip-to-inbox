# Using ClipItTo with AI apps

ClipItTo saves the clipboard as a file. This page shows how to hand that file to an AI app instead of a terminal. The Shortcut saves to Downloads, the app saves to the folder you set.

## Any chat app (Claude, ChatGPT, Gemini, Copilot)

Drag the file into the chat window. Or click **+** and attach a file: **Upload a file** in Claude, **Add photos & files** in ChatGPT, **Upload files** in Gemini.

If ClipItTo saved a folder with `text.md` and `img-01…`, attach the images too. Chat apps read the text of a document, but they don't see images that are only referenced inside it.

If an app refuses `.md`, rename the file to `.txt`. This mostly happens in Claude and in personal Copilot, where `.md` is not in the official list of file types. ChatGPT supports `.md`.

Very long text may hit the app's per-file or context limit, and free plans limit uploads (ChatGPT Free: 3 uploads a day).

## Claude desktop: let it read the folder itself

With the Filesystem extension, Claude reads your ClipItTo folder directly, so you don't attach anything.

1. Click **Plugins** in the sidebar (in older versions: **Settings > Extensions**, then **Browse extensions**).
2. Find **Filesystem**, install it and make sure it is **Enabled**.
3. Under **Allowed Directories**, click **Add directory**, pick your ClipItTo folder and click **Save**.
4. Start a new chat.

Then ask: "Use the Filesystem tool to read the newest file in my allowed directory." Name the tool: a plain "read my inbox folder" may make Claude search your Mac instead. If the folder is in iCloud Drive or OneDrive, macOS asks once to allow access.

If the newest item is a folder (a clip with images), ask Claude to read `text.md` inside it.

## Projects

Claude Projects and ChatGPT Projects are useful for material you reuse. For a one-off clipboard, just attach the file to the chat.
