<p align="center">
  <img src="assets/icon.png" alt="Raza icon" width="96" height="96">
</p>

<h1 align="center">Raza</h1>

<p align="center">
  Small video meetings where everyone can point at the shared screen.<br>
  No account. No ads. Nothing is recorded.
</p>

<p align="center">
  <img src="assets/screenshots/cursors.png" alt="A shared screen with the named cursors of two people" width="98%">
</p>
<p align="center">
  <img src="assets/screenshots/let-in.png" alt="Someone asks to join, with the buttons Decline and Let in" width="49%">
  <img src="assets/screenshots/chat.png" alt="The chat with messages and a file" width="49%">
</p>

Share your screen and see everyone’s cursor on it, each with a name and a colour. Made for a small team: up to
3 people in a call. “Raza” (راځه) means “come” in Pashto.

## Download

<p>
  <a href="https://raza.huzaifakhan.com"><img src="assets/open-website.svg" alt="Open the website" height="53"></a>
  <a href="https://apps.microsoft.com/detail/9P3VDC75N1V5"><img src="assets/microsoft-store.svg" alt="Download from Microsoft Store" height="53"></a>
  <a href="https://chromewebstore.google.com/detail/raza-cursors/iafbhjebeaoohdefmlcconhoidiefjmn"><img src="assets/chrome-web-store.svg" alt="Add the extension from Chrome Web Store" height="53"></a>
  <a href="https://github.com/huzaifak08/raza/releases/latest/download/raza-setup.exe"><img src="assets/github.svg" alt="Download the installer from GitHub" height="53"></a>
</p>

| | What it is for |
|---|---|
| **Website** | Meetings in your browser, on computers, phones and tablets. Nothing to install |
| **Microsoft Store** | The Windows app. Your team’s cursors show on top of everything on your shared screen |
| **Chrome Web Store** | Optional extension for people who share from Chrome. Cursors show on the shared page itself |
| **GitHub** | The Windows app without the Store. Windows may warn you, because this installer is not signed |

The Windows app needs Windows 10 (version 2004) or newer. Website and app users can be in the same call.

To join a meeting, you need its link, and someone in the call lets you in. To create one on our website, you need our team’s password, but you can
[run your own Raza](#run-your-own).

## Features

- **Point** at the shared screen with your own named cursor, and click to highlight a spot
- **Talk** with camera and microphone, and hold Space to speak while you are muted
- **Share** your screen, sharp enough to read small text
- **Let people in** who have only the link. People invited by email come in directly
- **Chat** with messages, pictures and files up to 10 MB, also for people who join later
- **Invite** people by email, or copy the link
- **See the connection** of each person, with their internet speed
- **Come back** to your last meetings, and name or pin them
- **Keep control** while Raza is in the background: with a small bar at the top of the screen in the Windows app,
  or with the extension’s button in Chrome
- **Watch on your phone** in full screen, and zoom in with two fingers

## Privacy

- No account, no ads and no tracking
- Calls are not recorded, and the chat is gone when everyone has left
- Video, sound, chat and files go through [LiveKit Cloud](https://livekit.io), the service that carries the call
- The extension does not read the pages you visit

Read the [full privacy policy](https://raza.huzaifakhan.com/privacy.html).

## Build

First get the code:

```
git clone https://github.com/huzaifak08/raza.git
cd raza
```

### Website

You need Node.js, PHP 8 or newer, and a free [LiveKit Cloud](https://livekit.io) project.

1. Copy `config.example.php` to `config.php` and fill it in. Git ignores this file. Never share it.
2. Run:

   ```
   npm install
   npm run dev
   ```

3. In a second terminal, run the server part:

   ```
   npm run api
   ```

### Windows app

1. Install Flutter, and Visual Studio with “Desktop development with C++”.
2. Run:

   ```
   cd app
   flutter run -d windows
   ```

It uses our website’s server. [More about the app](app/README.md).

### Chrome extension

1. Remove the one from the Chrome Web Store, if you have it.
2. Open `chrome://extensions` and turn on **Developer mode**.
3. Click **Load unpacked** and choose the `extension` folder.

It works with our website only. For your own address, change `raza.huzaifakhan.com` in `extension/manifest.json`.

## Run your own

Any web host with PHP 8 is enough. There is no database.

1. Replace `https://raza.huzaifakhan.com` in `public/api/invite.php` with your own address.
2. Run `npm run build` and upload what is in `dist`, for example to `public_html/raza`.
3. Put your filled-in `config.php` outside the web folder, in `raza-config/config.php` in your account’s home folder.
4. Open `/api/health.php` on your site. Everything should say `true`.

## What is where

- `src`: the website. `SharedScreen.tsx` and `pointing.ts` have the cursors, `Call.tsx` the rest of the meeting
- `public/api`: the server part. It creates meetings, lets people in and sends invites
- `app`: the Windows app
- `extension`: the Chrome extension
- `store`: texts and pictures for the [Chrome Web Store](store/LISTING.md) and the [Microsoft Store](store/WINDOWS.md)

## Built with

- [LiveKit](https://livekit.io) for video, sound and everything else in a call
- [React](https://react.dev) and [Vite](https://vite.dev) for the website
- [Flutter](https://flutter.dev) for the Windows app
- PHP for the server part

## License

Copyright (C) 2026–2027 [huzaifak08](https://github.com/huzaifak08)

Raza is released under the [GPL-3.0 License](LICENSE). The font [Inter](https://rsms.me/inter) in `app/fonts` has its
[own license](app/fonts/OFL.txt).
