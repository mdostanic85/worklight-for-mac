# Worklight

**Your working day, made easier.** Worklight is a Mac app that reads your work tools every morning and shows what to do today, in which order, and why. Then it can do the task with you: in Figma, in your prototype or code, or as a text.

> **Only for Space Inch.** Nobody else may use Worklight, and nobody may change, share or sell it. See [License](#license).

![The first screen of Worklight](docs/welcome.png)

## Install

1. **[Download Worklight.zip](https://github.com/mdostanic85/worklight-for-mac/releases/latest/download/Worklight.zip)** and open it.
2. Move **Worklight** to your **Applications** folder.
3. Open it. The first time, your Mac says that it can't check the app. Click **Done**, open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You do this only once.
4. Follow the screens. Worklight finds your company, tools, projects and Discord chats. You check them and click.

**Updates:** Worklight says when a new version is ready. Click **Update**, and it installs and opens again by itself. You can also look in Gear > **General**.

Your first brief starts by itself. It is the longest one, so give it some time.

**You need:** a Mac with macOS 15 or newer (Apple silicon or Intel), and a paid Claude account (your company's is best). Worklight installs Claude Code for you.

## Let Claude do a task

Open a task and click **Work on this ticket**. Claude reads everything about it, asks you short questions one by one, does the work and checks it. At the end you see what changed, where, and a link to open it.

- **Figma:** it works in the file of the task, with its design system and the skills of your project. It writes a comment for every change, and you post them all with one click.
- **Prototype or code:** choose your folder once, in the first start or in Gear > **Claude**. Claude changes files only there. It does not commit or push unless you say so.
- **Messages, comments and tickets:** it writes the text. You read it, change it and click Send.

## If something does not work

| What you see | What to do |
|---|---|
| "Worklight can't be opened" | Step 3 above: **Open Anyway** |
| A source is missing | Gear > **Sources** > **Connect** |
| Discord was not read | Open Chrome, sign in to Discord, then click **Sync** |
| Wrong project or chat | Gear > **Projects** or **Sources** |
| Figma says that a limit is reached | Figma allows few calls on its free plan. Use a file in a paid team |
| The update did not finish | Download the app again, as in step 1. Your settings stay |
| Anything else | [Write an issue](https://github.com/mdostanic85/worklight-for-mac/issues/new) and add a picture |

## Good to know

- **Nothing reaches other people without you.** The morning brief only reads. A message, comment or ticket goes out only after you see the text and click.
- **Your data stays with you.** There is no Worklight server. The brief is on your Mac, and Claude reads your tools through your own Claude account.
- **Discord is optional.** Claude reads it in your Chrome, only in the chats you tick. Discord does not allow automation of normal accounts and can close one for it, so skip Discord if you don't want that risk.
- **It is an early version.** Check important things in the source.

## License

Made by **Milos Dostanic**, who owns Worklight and keeps all rights.

- **Only Space Inch may use it.** Space Inch has the exclusive right to use this version, free of charge, for its own work.
- **Nobody may change, copy, share or sell it**, or any part of it, without written permission from Milos Dostanic.

The full text is in [LICENSE](LICENSE). Fonts and icons have [their own licenses](THIRD-PARTY-NOTICES.md).
