# App Control Center: Install & User Guide

[Ελληνική έκδοση](GUIDE.el.md)

1. [Installation](#1-installation)
2. [First launch](#2-first-launch)
3. [Using it](#3-using-it)
4. [App updates](#4-app-updates)
5. [Settings](#5-settings)
6. [FAQ and troubleshooting](#6-faq-and-troubleshooting)
7. [Uninstalling](#7-uninstalling)

---

## 1. Installation

**Requirements:** macOS 13 (Ventura) or later, on an Apple silicon or Intel Mac.

### From Releases (recommended)

1. Open the [Releases](../../../releases/latest) page and download `AppControlCenter-x.y.z.zip`.
2. Double-click the zip. **App Control Center** appears next to it.
3. Drag it into your **Applications** folder.
4. Continue with [First launch](#2-first-launch).

### From source

You only need Apple's Command Line Tools, not the full Xcode:

```bash
xcode-select --install
git clone https://github.com/VeZReVouLiS/AppControlCenter.git
cd AppControlCenter
./build.sh --install
```

This builds the app, copies it to Applications and opens it. If you build it yourself, you won't
see the warning described in the next step.

## 2. First launch

The app isn't signed with a paid Apple Developer ID. The first time you open a downloaded copy,
macOS stops it with a message like "Apple could not verify…". You only have to do this once:

1. Open **App Control Center** from Applications and click **Done** on the message.
2. Open **System Settings → Privacy & Security**.
3. Scroll down to **Security**, where it says "App Control Center" was blocked.
   Click **Open Anyway** and enter your password.
4. In the next dialog, click **Open Anyway** again.

<details>
<summary>Alternatively, from Terminal</summary>

```bash
xattr -dr com.apple.quarantine "/Applications/App Control Center.app"
```
</details>

## 3. Using it

![The main window: search, tabs, sorting and the app grid](images/main-en.png)

### Opening apps

- **Click** an icon to open the app.
- Type in the **Search** field to filter. **Return** opens the first result.
  It works with an English or Greek keyboard: "ασ" finds the same apps as "as".
- **⌥⌘A** (Option + Command + A) shows or hides the window from any app.
- **Right-click** an app for: Open, Update, Show in Finder, Show in App Store, Copy Path.
- Hover over an app to see its version, where it came from and where it is.

### Filters and sorting

At the top of the window:

| Filter | Shows |
|---|---|
| **All** | Every app |
| **Built-in** | Apps that ship with macOS (Safari, Music, Utilities, …) |
| **Installed** | Apps you installed, from the App Store or elsewhere |
| **Linked Folders** | Apps in folders and drives you've linked |
| **Updates** | Apps with a new version available, with a count |

The sort menu offers **Name A–Z**, **Name Z–A** and **Recently Added**.

### Linked folders and external drives

Useful if you keep apps on an external drive or in another folder.

1. Click **Link Folder or Drive** (the folder with a +) at the top right.
2. Choose the folder or drive and click **Link**.

Its apps get their own section **after** your Mac's Applications. If you unplug the drive, the
section stays with a "Not connected" label, and the apps come back as soon as you plug it in again.
To remove a folder, go to **Settings → Unlink**.

## 4. App updates

The app checks for updates when it opens and every 6 hours after that. Apps with a new version get
a **blue arrow**, and the count shows on the Dock icon.

- Click the **blue arrow** on an app to update just that one.
- Or click **Update All** in the updates bar.
- The refresh button at the top right checks right away.

| App from | What you need | What happens |
|---|---|---|
| **App Store** | [Homebrew](https://brew.sh), the `mas` tool, and being signed in to the App Store | The update downloads and installs without opening the App Store. Your administrator password is required. |
| **Homebrew** | Homebrew | Updated with `brew upgrade`, no password. |
| **Developer website** (Sparkle) | Nothing | Downloaded from the developer. Before the app is replaced, its signature is checked and confirmed to be from the same developer. |

**Installing mas:** install [Homebrew](https://brew.sh) first. Then open the app's **Settings** and
click **Install mas with Homebrew**.

**Administrator password:** App Store updates need it every time, because macOS doesn't let an app
remember it. With **Update All** you enter it once for all of them.

**iPhone/iPad apps:** Apple silicon Macs also run iPhone and iPad apps. Only the App Store can update
those, so they don't appear under Updates. Right-click → **Show in App Store** to find them there.

### New versions of App Control Center

When a new version is published on GitHub, a bar appears at the top of the window:
**App Control Center x.y.z is available**. Click **Install and Relaunch** and the app downloads the
new version, checks its signature, replaces itself and reopens. The old version goes to the Trash.
You won't need "Open Anyway" again. **What's New** shows the changes, and **Later** hides the bar
until the next version. You can also check from Settings with **Check for App Updates**.

## 5. Settings

Open them with the gear at the top right, or **⌘,**.

![The settings, with the window style and default tab options](images/settings-en.png)

- **Window**: *Floating* stays above other windows and closes when you click outside it or press Esc. *Standard* is an ordinary window that closes with ✕. The app keeps running either way, so the Dock icon or ⌥⌘A brings it back.
- **Reopen on the last tab used**. When off (the default), the window always opens on *All*, or on the tab you choose below.
- **Always open on a tab of my choice**. Turn it on and pick the **Default tab**. It's hidden while *Reopen on the last tab used* is on.
- **Show/hide with ⌥⌘A from anywhere**
- **Hide after opening an app**
- **Open at login**, so it starts with your Mac
- **Icon size**
- **Show linked folders after the Applications folder**. When off, they're mixed in alphabetically.
- **Linked folders list**, with an **Unlink** button for each
- **Check for updates automatically** and **show update count on the Dock icon**
- Status of **Homebrew** and **mas**, with a button to install mas

## 6. FAQ and troubleshooting

**An update failed. Where can I see why?**
Right-click the app → **Show Error…**. Details are logged in `~/Library/Logs/AppControlCenter.log`,
which you can also open in the Console app.

**App Store update: "No installed apps with ADAM ID…"**
`mas` finds apps through Spotlight. If Spotlight is rebuilding its index (for example after a macOS
update), wait for it to finish and try again.

**"The update finished but the app version did not change"**
Make sure you're signed in to the App Store with the account that got the app.

**⌥⌘A does nothing**
Another app may be using it. Turn it off there, or in App Control Center's Settings.

**Does it need the internet?**
Only to check for and download updates. The grid and opening apps work offline.

## 7. Uninstalling

1. If it's on, turn off **Open at login** in the app's Settings.
2. Quit the app (**⌘Q**) and drag **App Control Center** from Applications to the Trash.
3. To remove its settings too:

```bash
defaults delete io.github.vezrevoulis.appcontrolcenter
rm -f ~/Library/Logs/AppControlCenter.log
```

Homebrew and mas stay installed. If you don't want mas any more, remove it with `brew uninstall mas`.
