<picture><img src="imgs/figures/banner.svg" width="100%" alt="MineSync. One Minecraft server, shared between friends."></picture>

<p>
<a href="https://github.com/ales-drnz/minesync/releases/latest"><picture><img src="imgs/figures/badge_release.svg" width="110" alt="release 0.1.8"></picture></a>
<a href="https://flutter.dev"><picture><img src="imgs/figures/badge_engine.svg" width="104" alt="Flutter 3.47"></picture></a>
<a href="LICENSE"><picture><img src="imgs/figures/badge_license.svg" width="120" alt="BSD-3-Clause"></picture></a>
<a href="https://github.com/ales-drnz/minesync"><picture><img src="imgs/figures/badge_stars.svg" width="64" alt="Star"></picture></a>
<a href="https://discord.gg/g2Qf4Mq9MP"><picture><img src="imgs/figures/badge_discord.svg" width="86" alt="Discord"></picture></a>
<a href="https://www.patreon.com/cw/ales_drnz"><picture><img src="imgs/figures/badge_patreon.svg" width="86" alt="Patreon"></picture></a>
<a href="https://www.buymeacoffee.com/ales.drnz"><picture><img src="imgs/figures/badge_coffee.svg" width="136" alt="Buy Me a Coffee"></picture></a>
</p>

A group of friends can share one Minecraft server, and nobody has to keep a gaming PC on. A small hub, on a NAS for example, keeps the world and its history. Whoever wants to play presses Play: the app downloads what changed, starts the server on that PC and saves back to the hub. The others join over your private [ZeroTier](https://www.zerotier.com) network, with no accounts and no passwords.

<p><a href="https://github.com/ales-drnz/minesync/releases/latest"><picture><img src="imgs/figures/link_download.svg" width="136" alt="Download"></picture></a><a href="docs/guide/hub.md"><picture><img src="imgs/figures/link_hub.svg" width="166" alt="Set up the hub"></picture></a><a href="docs/guide/app.md"><picture><img src="imgs/figures/link_guide.svg" width="107" alt="Guide"></picture></a><a href="CHANGELOG.md"><picture><img src="imgs/figures/link_changelog.svg" width="140" alt="Changelog"></picture></a></p>

<a href="https://github.com/ales-drnz/minesync/releases/latest"><picture><img src="imgs/figures/home.webp" width="100%" alt="The home of the desktop app: every server with its state, who is playing, and what happened lately"></picture></a>

---

## Features

<table>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_1.svg" width="28" align="absmiddle" alt=""></picture> One host at a time</h3>
<p><picture><img src="imgs/figures/feature_1.svg" width="100%" alt="The lock of a server over 4 minutes, with example times. alice hosts, and her PC sends a sign of life every 20 seconds until it goes off. After 90 seconds of silence the server is Not responding. bob was refused before that, and can take the server now"></picture></p>
<p>Pressing Play takes a lock, so two people never host the same server. If the host goes silent for 90 seconds, someone else can take over.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_2.svg" width="28" align="absmiddle" alt=""></picture> Saved while you play</h3>
<p><picture><img src="imgs/figures/feature_2.svg" width="100%" alt="A time line of 16 minutes. The game goes on all the time, and an upload starts every 5 minutes. One save has four steps: save-off, save-all flush, a copy of what changed, save-on. The changes are then uploaded at 70 percent of the measured speed"></picture></p>
<p>Every 5 minutes the app copies what changed and uploads it in the background. A bandwidth limit leaves room for the game.</p>
</td>
</tr>
<tr></tr>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_3.svg" width="28" align="absmiddle" alt=""></picture> A full history</h3>
<p><picture><img src="imgs/figures/feature_3.svg" width="100%" alt="Eight evenings of two hours, with a save every 5 minutes. The hub keeps 24 versions of today, 6 of yesterday and 1 of each of the five days before. Below, restoring version 56 adds version 58 with the same files, and version 57 stays"></picture></p>
<p>Every save is a version: see what changed, go back to it, or download it as a ZIP. Going back never deletes the newer ones.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_4.svg" width="28" align="absmiddle" alt=""></picture> Nothing lost by surprise</h3>
<p><picture><img src="imgs/figures/feature_4.svg" width="100%" alt="Four cases and the answer. Your copy has changes the hub never received: the app asks you. An upload from an old version is refused, and so is one that removes over half of the files. If the hub is down when you stop, the app tries again"></picture></p>
<p>Changes that never reached the hub are kept and shown. Uploads that would undo the work of someone else are refused.</p>
</td>
</tr>
<tr></tr>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_5.svg" width="28" align="absmiddle" alt=""></picture> Mods from Modrinth</h3>
<p><picture><img src="imgs/figures/feature_5.svg" width="100%" alt="Five mods of an example server with their side. Fabric API, Create and Jade are for the server and the players, Chunky only for the server, Iris Shaders only for the players. The hub builds the pack for the players from version 57"></picture></p>
<p>Add, update and remove mods with their dependencies. The hub makes the pack your friends need, for Prism Launcher.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_6.svg" width="28" align="absmiddle" alt=""></picture> One address per server</h3>
<p><picture><img src="imgs/figures/feature_6.svg" width="100%" alt="The address zerotier.survival.internal leads to 10.147.17.21 on Friday, when alice hosts, and to 10.147.17.34 on Saturday, when bob does. Minecraft asks the hub for the name, and the game goes straight to the PC of the host on port 25565"></picture></p>
<p>An optional DNS in the hub points one name at whoever hosts tonight. The hub also tests that the port of the host answers.</p>
</td>
</tr>
</table>

The hub can also announce on [Telegram](docs/guide/hub.md#telegram) when a server opens and closes. The apps are in English and Italian.

---

## Install

You need one hub for the group, and the app on each PC that hosts. Everyone joins the same ZeroTier network, managed with [ZTNET](https://ztnet.network), which tells the hub who is who.

| Part&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; | Minimum&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; | What you get |
| :--- | :--- | :--- |
| <picture><img src="imgs/figures/os_hub.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;The hub | Linux with Docker | An image for `amd64` or `arm64`, or a binary to run without Docker |
| <picture><img src="imgs/figures/os_windows.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Windows | 10 22H2 | An installer for `x64` |
| <picture><img src="imgs/figures/os_apple.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;macOS | 13 | A `.dmg` for Apple silicon or for Intel |
| <picture><img src="imgs/figures/os_linux.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Linux | glibc 2.31 | An `.AppImage` for `x64` or `arm64` |
| <picture><img src="imgs/figures/os_web.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Browser | A current one | Nothing: the pages of the hub are at `http://<hub-ip>:8084` |

**The hub.** Copy [`docker-compose.example.yml`](deploy/docker-compose.example.yml) to a machine that is always on, as `docker-compose.yml`, and fill in the `<...>` values. Then start it, join it to your network and authorise it in ZTNET:

```bash
docker compose up -d
docker compose exec zerotier zerotier-cli join <network-id>
```

It is reachable only from inside your ZeroTier network. The [guide of the hub](docs/guide/hub.md) has every step and every variable.

**The app.** Open `http://<hub-ip>:8084/dl` and download it, or take it from the [releases page](https://github.com/ales-drnz/minesync/releases/latest). On the first start, enter the address of the hub. The packages are not signed for Windows and macOS, so the system may warn you the first time.

After that the app updates itself from your hub. It checks the signature of each update, and goes back to the previous version if the new one does not start.

Vanilla, Fabric, Quilt, Forge, NeoForge and Paper servers work. The app finds a suitable Java on the PC, or tells you which one to install.

---

## A look inside

### <picture><img src="imgs/figures/title_stadia_controller.svg" width="28" align="absmiddle" alt=""></picture> Your session

<picture><img src="imgs/figures/session.webp" width="100%" alt="The page of a session: its steps from Update to Stop, the console of the server and the players online"></picture>

While you host, you see the steps, the console with filters and commands, and who is online. After a crash the server restarts, twice at most. After 30 minutes with nobody online, it stops by itself. Both are defaults you can change.

### <picture><img src="imgs/figures/title_extension.svg" width="28" align="absmiddle" alt=""></picture> Mods

<picture><img src="imgs/figures/mods.webp" width="100%" alt="The Mods tab of a server: the installed mods with their icons, their side and the updates that fit"></picture>

The updates fit the Minecraft version and the loader of the server. Your changes wait in a list and are applied together. A new server starts from scratch, from a modpack or from a folder you already have.

### <picture><img src="imgs/figures/title_history.svg" width="28" align="absmiddle" alt=""></picture> History

<picture><img src="imgs/figures/history.webp" width="100%" alt="The History tab: each version with its author, its time and the files added, changed and removed"></picture>

By default the hub keeps the last 30 versions, all those of the last 24 hours and one a day for 7 days.

### <picture><img src="imgs/figures/title_dns.svg" width="28" align="absmiddle" alt=""></picture> The hub in a browser

<picture><img src="imgs/figures/hub.webp" width="100%" alt="The web pages of the hub: the servers, who is playing and the latest activity"></picture>

Every member sees the servers, their history and the downloads. Admins change the rules here, and nothing needs a restart.

### <picture><img src="imgs/figures/title_mobile.svg" width="28" align="absmiddle" alt=""></picture> On a phone

<table>
<tr>
<td width="33%"><picture><img src="imgs/figures/phone-home.webp" width="100%" alt="The servers in the browser of a phone"></picture></td>
<td width="33%"><picture><img src="imgs/figures/phone-server.webp" width="100%" alt="The page of a server on a phone, with the address to join"></picture></td>
<td width="33%"><picture><img src="imgs/figures/phone-download.webp" width="100%" alt="The downloads of the app on a phone"></picture></td>
</tr>
</table>

The same pages fit a phone, so you can check who is playing from anywhere in the network.

---

## How it works

<picture><img src="imgs/figures/architecture.svg" width="100%" alt="From Play to Stop. Play: the app takes the lock, gets the changed files and starts the server, and the hub tests its port. While you play: friends join the host directly, with a sign of life every 20 seconds and a version every 5 minutes. Stop: the final version, then the lock is free"></picture>

The game never passes through the hub: friends connect to the PC of the host. Before step 1 the app compares your folder with the hub. If your own changes could be lost, it stops there and asks you what to do.

---

## Documentation

- [Running the hub](docs/guide/hub.md): Docker, variables, DNS, Telegram, backup and the Admin area
- [The app and the command line](docs/guide/app.md): install, play, history, settings and troubleshooting
- [Modpacks](docs/guide/modpacks.md): mods, new servers and the pack for players
- [Privacy](docs/guide/hub.md#privacy): what stays with you, and what MineSync connects to
- [Building from source](docs/building.md): try it on one PC, the packages and the checks
- [CHANGELOG](CHANGELOG.md)

---

## License

BSD-3-Clause ([LICENSE](LICENSE)). The app bundles the fonts Atkinson Hyperlegible and JetBrains Mono, under the SIL Open Font License 1.1. Flutter and its packages keep their own licenses.

MineSync is not an official Minecraft product, and is not affiliated with Mojang or Microsoft.

If you like the app, you can support the work on [Patreon](https://www.patreon.com/cw/ales_drnz) or [Buy Me a Coffee](https://www.buymeacoffee.com/ales.drnz).

<p><a href="https://ales-drnz.com"><picture><img src="imgs/figures/foot_author.svg" width="50%" alt="Alessandro Di Ronza"></picture></a><a href="https://claude.com/claude-code"><picture><img src="imgs/figures/foot_claude.svg" width="50%" alt="Made with Claude"></picture></a></p>
