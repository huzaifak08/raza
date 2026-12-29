# Chrome Web Store listing

Everything to fill in at https://chrome.google.com/webstore/devconsole. Upload `raza-cursors.zip`,
made with `npm run pack:extension`.

## Automatic uploads

A push to main that changes `extension/` sends the new version for review
(`.github/workflows/chrome-store.yml`), if `version` in `extension/manifest.json` was raised. While
an earlier version is in review, it fails and says so: start it again by hand after that. The texts
below are not sent. When they change, paste them in the dashboard before pushing the new version.

Started by hand with "only check", it sends nothing and shows how far each version is.

It needs two secrets in GitHub:

- `CHROME_SERVICE_ACCOUNT`: the JSON key of a Google Cloud service account, in a project where the
  Chrome Web Store API is enabled. Its address must be entered in the dashboard, under Settings of
  the publisher that owns the extension
- `CHROME_PUBLISHER_ID`: that publisher's ID, from the same page

## Store listing

**Title and summary** come from `extension/manifest.json`.

**Description**

> Raza cursors shows your team's cursors on the page you are sharing in a Raza meeting.
>
> When you share a Chrome tab or a Chrome window in Raza, everyone in the call can point at it. With
> this extension you see their named, coloured cursors directly on the page, so you know exactly what
> they mean without switching back to the meeting.
>
> - Named, coloured cursors on the shared page
> - A click shows a ping, so nobody misses it
> - Follows you when you switch tabs in a shared window
> - Works on Chrome pages when you share your entire screen, too
> - Cursors fade when nobody is pointing, and disappear when you stop sharing
> - Follow and control the call from the toolbar: mute, camera, stop sharing, cursors off, leave, who
>   is there, who presents, everyone's connection and the last message
> - The icon turns red during a meeting and shows its duration, new messages and whether you are muted
> - Tells you on the page you are looking at when someone joins, leaves, presents or writes, when the
>   connection drops, and before you leave a meeting where you are alone
> - Alt+M mutes and unmutes you in any Chrome tab
>
> Only the person who shares needs the extension. Everyone else joins from the browser with nothing
> to install.
>
> The extension only works together with Raza (raza.huzaifakhan.com), a small meeting app for teams of
> up to three. To use it, you need a link to a Raza meeting from someone who can create one: new
> meetings need a team password. Chrome does not allow extensions to draw on its
> own pages, such as settings, or on other apps. There, the cursors show in Raza's small floating window.
>
> Privacy: the extension does not collect, store or send your data anywhere, and does not read what is
> on your pages.

**Category:** Communication. **Language:** English.

**Images** (in this folder): `screenshot-1.png`, `screenshot-2.png`, `promo-small.png`. The store icon
is `extension/icons/128.png`.

**Homepage URL:** https://raza.huzaifakhan.com
**Support URL:** https://github.com/huzaifak08/raza/issues

## Privacy

**Single purpose**

> Help the user present in a Raza meeting: show the other people's cursors on the Chrome page
> that the user is sharing, and let the user follow and control that meeting from other tabs meanwhile.

**Why `scripting` is needed**

> Used to add the cursor overlay to the page the user is sharing, and to give open tabs a random
> capture label (navigator.mediaDevices.setCaptureHandleConfig) so that Raza can recognise which tab
> was picked in Chrome's share dialog. During a meeting, it also shows short notices from Raza on the
> tab the user is looking at, such as "Bina joined". All scripts are included in the package.

**Why access to all sites is needed**

> The user can share any website, and can switch to another tab during the share, so the extension
> cannot know in advance on which site the cursors must appear. Chrome does not tell a web page which
> tab or window was picked, so open tabs are labelled, or visible tabs briefly show a small colour
> code, to find the shared one. This happens only while the user is sharing in a Raza meeting. Notices
> about the meeting appear on whichever tab the user is looking at, only during a Raza meeting. The
> extension does not read page content, form input or browsing history. activeTab is not enough: the
> user picks the tab in Chrome's share dialog, not by clicking the extension.

**Remote code:** No, I am not using remote code.

**Data usage:** leave every box unticked, because nothing is collected. Then tick the three statements
at the bottom.

**Privacy policy URL:** https://raza.huzaifakhan.com/privacy.html

## Test instructions

Create a new meeting for the reviewers and put its link in place of LINK. Do not commit the link:
this repository is public and anyone with the link can join.

> No account is needed.
> 1. Install the extension and open LINK in Chrome. Allow the microphone, enter any name and join.
> 2. Open the same link in a second browser or an Incognito window, enter another name and join.
> 3. In the first window, press "Share screen" and pick any normal web page under "Chrome Tab".
> 4. In the second window, move the mouse over the shared picture and click.
> 5. Look at the shared tab: the other person's named cursor and a ping appear on the page.
> 6. On the shared page, click the Raza icon in the toolbar to mute, turn cursors off or stop sharing.
>    Alt+M mutes and unmutes.
> 7. Look at another tab in the first window, and close the second window: a small notice says that
>    the other person left.
> 8. Press "Stop sharing". The cursors are removed from the page.

## Distribution

Public, in all regions, so anyone can find and install it. Creating meetings still needs the team
password.
