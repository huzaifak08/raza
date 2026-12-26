# Microsoft Store listing

In the Store since 25 December 2026: https://apps.microsoft.com/detail/9P3VDC75N1V5

## Updates

GitHub Actions sends every new release to the Store (`.github/workflows/store.yml`), with the listing
of the version before it. Microsoft then checks it, which can take a few days. If an upload fails, for
example because the version before it is still being checked, open Actions > Microsoft Store > Run
workflow later. Without the secrets below it sends nothing; then press Start update in Partner Center,
replace the package and submit.

**Set up once.** The names of the buttons may differ a little.

1. In https://partner.microsoft.com/dashboard open the gear > Account settings > Tenants. Create a new
   Microsoft Entra ID tenant there, or associate one you have. It gives you a second login, which ends
   in `.onmicrosoft.com`. Keep it.
   If it says that you are not authorized, press Associate and sign in with that new login.
2. Account settings > User management > Microsoft Entra applications > Add. Create an application, for
   example `raza-github`, with the role **Manager**. If the page or button is missing, sign out and sign
   in with the login from step 1.
3. Open the application and add a key. Copy it at once, because it is shown only once.
4. In GitHub, open the repository's Settings > Secrets and variables > Actions, and add these:

| Secret | Value |
| --- | --- |
| `STORE_TENANT_ID` | Tenant ID, shown next to the application |
| `STORE_CLIENT_ID` | Client ID of the application |
| `STORE_CLIENT_SECRET` | The key |
| `STORE_SELLER_ID` | Seller ID, in Account settings > Legal info > Developer |

5. Actions > Microsoft Store > Run workflow sends the latest release, or only checks the sign-in. Do not
   send while Microsoft is still checking another version. The key expires. Then add a new
   one and replace `STORE_CLIENT_SECRET`.

Never put these values in a file here or in a chat: with them, anyone can change the app in the Store.

Everything to fill in at https://partner.microsoft.com/dashboard for the Windows app. Upload
`raza-store.msix` from https://github.com/huzaifak08/raza/releases/latest. Do not install it: only
the Store can sign it.

## Availability

- **Markets:** all. **Price:** free.
- **Visibility:** public, and discoverable in the Store, so anyone can find and install it. Creating
  meetings still needs the team password.

## Properties

- **Category:** Productivity (or Business).
- **Does it access, collect or transmit personal information:** Yes.
- **Privacy policy:** https://raza.huzaifakhan.com/privacy.html
- **Website:** https://raza.huzaifakhan.com
- **Support:** https://github.com/huzaifak08/raza/issues

## Age ratings

It is a communication app. People talk, chat and share video with others in the same meeting (yes to
users interacting). No violence, sex, gambling, drugs, purchases, advertising or location sharing.

## Packages

**Why `runFullTrust` is needed**

> Raza is a desktop app made with Flutter. While the user shares their screen, it draws the other
> people's cursors on top of the desktop with native Win32 windows that let clicks through. Win32
> desktop apps need runFullTrust to run from an MSIX package.

## Store listing (English)

**Description**

> Raza Meet is a small meeting app for teams of up to three people.
>
> When you share your screen, everyone in the call can point at it. You see their cursors, each with a
> name and a colour, right on your desktop, on top of every app. No more "a bit to the left, no, up".
>
> To create a meeting you need your team's password. To join one, you only need its link.

**Features**

> - Everyone's named cursor on the shared screen
> - Click to ping, so nobody misses it
> - Video, sound, chat and screen sharing in one window
> - Full screen for watching
> - Email invites
> - Shows how fast everyone's internet is
> - People without the app join from the browser

**Images** (in `store/windows`): `1-watch.png`, `2-chat.png`, `3-home.png`, and `logo-300.png` as the
1:1 app tile icon.

## Notes for certification

Create a new meeting for the testers and put its link in place of LINK, only in Partner Center. Do not
commit the link: this repository is public and anyone with the link can join.

> No account is needed.
> 1. Open the app, paste LINK under "Meeting link" and press Join. Enter any name and join.
> 2. Open LINK in a browser on the same or another computer, enter another name and join.
> 3. In the app, press the "Share screen" button and choose a screen.
> 4. In the browser, move the mouse over the shared picture and click. The named cursor and a ping
>    appear on the desktop of the computer that shares.
> Creating meetings needs a team password, because the app is for one team.
