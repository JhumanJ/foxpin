<p align="center">
  <a href="https://getfoxpin.com/"><img src="Resources/Brand/icone.png" width="100" alt="Foxpin website"></a>
</p>
<h1 align="center">Foxpin</h1>
<p align="center"><strong>Point at your screen. Say what should change. Paste it into your coding agent.</strong></p>
<p align="center">
  <a href="https://getfoxpin.com/">Website</a> ·
  <a href="docs/example.md">Example prompt</a> ·
  <a href="#build-from-source">Build for Mac</a> ·
  <a href="docs/guide.fr.md">Guide en français</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

Foxpin is a native Mac app that links your words to the buttons, menus and regions you point at. One recording can span a web app, a reference site and Finder.

> Move this button [#1] down to the empty space. [#2] Match the style of this one. [#3] On hover, show a tooltip like this. [#4]

<p align="center">
  <a href="docs/example.md"><img src="docs/screens/history-en.png" width="800" alt="Foxpin history showing four markers for the Publish button, a destination area, a reference button and Finder’s Share control"></a>
</p>

In this [example prompt](docs/example.md), **#1** points to the Publish button in `PublishActions.vue:42`. **#2** gives its new position. The other two markers show which style and tooltip to borrow.

## Make your first recording

1. Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>R</kbd> and describe a change.
2. Hold <kbd>Option</kbd> and click an element or drag over an area. Release it to interact normally.
3. Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>R</kbd> again or press <kbd>Esc</kbd> to stop and save, then paste with <kbd>⌘</kbd> <kbd>V</kbd> in Codex, Claude Code or any chat.

The recording bar starts centered just above the Dock. Drag the bar anywhere on the screen, even over the Dock. Move the pointer all the way to the left or right edge while dragging to switch to **Mini**. Use the Foxpin menu to hide or recenter the bar. Choose **Compact**, **Mini** or **Hidden** in **Settings → Pointing** for future sessions.

You can also mark elements without a microphone. On sites you allow in Chrome, Foxpin can include selectors, computed styles and React or Vue source locations when the page exposes them.

<details>
<summary>See the setup screen and permissions</summary>

<p align="center"><img src="docs/screens/welcome-en.png" width="680" alt="Foxpin welcome screen with the three default shortcuts and installation options"></p>

Accessibility enables pointing. Microphone access enables dictation. Screen Recording lets Foxpin save optional crops. For extra Chrome context, run the active tab check and choose which sites Foxpin may inspect. When you enable Chrome integration, **Allow all sites** is on by default for markers and the active tab check. Turn it off to limit access to selected sites or local servers. Private windows, protected fields and exclusions stay protected. Detailed click tracking and site icons still require individual site permissions.

In **Settings → Chrome**, choose **Connect DevTools**. Allow macOS Automation for Google Chrome, enable [remote debugging](https://developer.chrome.com/blog/chrome-devtools-mcp-debug-your-browser-session) in Chrome and approve the connection. Chrome grants browser-wide access, and Foxpin applies your site rules before each inspection. One local connection covers all markers and checks until you disconnect or quit either app. When Chrome is open and disconnected, the recording bar offers **Connect** as you start a take. Recording starts immediately. Approve the connection in Chrome before marking elements, or dismiss the prompt for this take. Foxpin reads React 18/19, Vue 3 and Nuxt metadata directly in the page without installing an extension or adding a script element. Component names and source locations depend on what the page exposes.

</details>

## Install or update

[Download the signed DMG](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg) and open it. Drag **Foxpin** onto the **Applications** folder in the same window. When the copy finishes, eject the disk image and open **Foxpin** from Applications.

Already using Foxpin 1.0.9 or later? Choose **Check for Updates…** from the Foxpin menu or the menu bar icon. For an older version, quit Foxpin before replacing it manually.

Installed releases check GitHub daily by default. Turn off daily checks under **Settings → Access**. Foxpin asks before installing and waits for recording and transcription to finish. Update checks never include recordings, screenshots or site context. Source builds and copies running from a disk image leave the updater off.

## Build from source

Use an Apple silicon Mac running macOS 14 or later, full Xcode with Swift 6.2 or newer, and Python 3.

```sh
git clone https://github.com/JhumanJ/foxpin.git
cd foxpin
scripts/build-app.sh
open build/Foxpin.app
```

## What stays on your Mac

Foxpin puts only text on the clipboard. Screenshots and the activity timeline stay in local history. Navigation logging is on by default during recordings. You can turn it off in **Settings → Pointing**.

Chrome markers include every URL query parameter in the copied text. Check the address for search terms, personal data and access tokens before sharing it.

On first setup, Foxpin preselects **Parakeet Ultra** for offline dictation. Click **Download** to install the model (about 630 MB). Foxpin loads it in the background when the microphone starts and transcribes on your Mac when you stop. With word timings, it places each marker at the word boundary closest to your click or the start of your drag.

Foxpin follows your Mac’s default input. Choose a specific microphone in **Settings → Voice** to use it only in Foxpin. If it disconnects, reconnect it or pick another input before dictating.

Foxpin saves a temporary backup of your audio, markers, permitted screenshots and transcription progress on this Mac. If Foxpin closes unexpectedly, reopen it and look in **History**. Recovery restores what reached disk and waits for you to retry any missing speech. Partial transcripts and markers are copied automatically.

Existing installations keep their selected engine. You can choose **OpenAI** in **Settings → Voice** to send audio and transcription settings using your own API key. By default, Foxpin keeps each take for one day. In **Settings → Privacy → History**, choose 1, 3, 7, 14, 30 or 90 days for the transcript, markers, screenshots and saved audio together. You can turn off audio storage after successful transcription. Upgrades keep your existing history setting and honor earlier deadlines on previously saved audio.

Under **Settings → Agents**, you can install the optional `foxpin` CLI and [foxpin-feedback skill](Skills/foxpin-feedback/SKILL.md). An agent on the same Mac can inspect one marker or a selection, open one saved crop at a time or check the timeline. Use `foxpin inspect UUID 7 9 11 --components --dom --json` to compare markers, or `foxpin inspect UUID --all --css --ax` for the whole recording. One number returns a JSON object. A selection or `--all` returns an array with one result per distinct number. To find candidate lines for one marker, run `foxpin inspect UUID 2 --locate` from the project root. This optional lookup uses Python 3 and the bundled helper. It works without installing the skill. The [example export](Fixtures/funds.expected.md) lists saved crops next to 📷. Foxpin suggests `screenshot` only when a crop is available and `timeline` only when it recorded navigation.

`foxpin screenshot UUID 2` returns the unmarked crop. If the window was saved, `--full` shows it with an outline around the selected area or element, or a circle when only the click is known. Use `--full --original` for the unmarked window. If Foxpin cannot locate the target, it returns the original.

On authorized sites, Foxpin can read existing source annotations and identify a selected Storybook story. The agent can then check the open project for matching Vue or JSX calls, Nuxt auto-imports and Storybook exports. The skill includes an optional offline Python 3 helper for this search. It reports candidates for review without running the project. No browser extension, MCP server or project plugin is required.

[MIT license](LICENSE) · [Credits](NOTICE.md) · [Release guide](docs/releases.md) · [Report a security issue](SECURITY.md)
