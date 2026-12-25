<div align="center">

<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/nixos.svg" width="96" alt="NixOS">

# ☄️ meteor-homelab

**One server. One operating system. Everything as code.**

![NixOS](https://img.shields.io/badge/NixOS-26.11-5277C3?style=for-the-badge&logo=nixos&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?style=for-the-badge&logo=docker&logoColor=white)
![ZFS](https://img.shields.io/badge/ZFS-Storage-2A667F?style=for-the-badge)
![Traefik](https://img.shields.io/badge/Traefik-Proxy-24A1C1?style=for-the-badge&logo=traefikproxy&logoColor=white)

[The idea](#-the-idea) · [How it works](#-how-it-works) · [Apps](#-apps) · [Hardware](#%EF%B8%8F-hardware) · [Design choices](#-design-choices) · [Roadmap](#%EF%B8%8F-roadmap)

</div>

---

## 💡 The idea

This is my personal homelab: the server at home that keeps my photos, runs my streaming setup and hosts the small tools I build.

It used to be a pile of virtual machines, each with its own system to look after. I wanted something I could **read, understand and rebuild**. So the whole server is now described in this repository: NixOS defines the machine, and every app is one Compose file.

I share it for anyone planning their own. Take the ideas, not the exact files: your home is not mine 🏠

## 🧭 How it works

```mermaid
flowchart LR
    away([🌍 Away from home]) --> cf[☁️ Cloudflare Tunnel]
    home([🏠 At home]) --> tr

    subgraph server["☄️ meteor-server · NixOS"]
        tr[🚦 Traefik] --> apps[🐳 Apps]
        id[🔑 Pocket ID] -. one login .-> apps
        apps --> zfs[(💾 ZFS)]
    end

    cf --> apps
    apps --> nas[(🗄️ TrueNAS<br/>photos and media)]
```

**The same address works everywhere.** At home, it goes straight to the server through Traefik. Away from home, it arrives through a Cloudflare Tunnel, so no port is opened on the router for it.

**An app describes itself.** Its Compose file says where it should be reachable, and the rest follows:

```yaml
services:
  photos:
    image: ghcr.io/immich-app/immich-server
    labels:
      # At home: Traefik adds the route and HTTPS
      - traefik.enable=true
      - traefik.http.routers.photos.rule=Host(`photos.${DOMAIN}`)
      # Away: DockFlare creates the tunnel route and DNS record
      - dockflare.enable=true
      - dockflare.hostname=photos.${DOMAIN}
      - dockflare.service=http://photos:2283
```

Leave out the last three lines, and the app stays home only.

## 🚀 Apps

### Foundation

| | App | What it does for me |
|:---:|---|---|
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/traefik.svg" width="28" alt=""> | [Traefik](https://github.com/traefik/traefik) | Sends each address to the right app, with HTTPS |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/cloudflare.svg" width="28" alt=""> | [DockFlare](https://github.com/ChrispyBacon-dev/DockFlare) | Publishes apps through Cloudflare Tunnel, using Docker labels |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/pocket-id.svg" width="28" alt=""> | [Pocket ID](https://github.com/pocket-id/pocket-id) | One login for my apps, with passkeys instead of passwords |

### Photos and tools

| | App | What it does for me |
|:---:|---|---|
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/immich.svg" width="28" alt=""> | [Immich](https://github.com/immich-app/immich) | My photo library, with face and object search |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/whatsapp.svg" width="28" alt=""> | [OpenWA](https://github.com/rmyndharis/OpenWA) | Lets my own tools send WhatsApp messages |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/bitwarden.svg" width="28" alt=""> | [Bitwarden](https://github.com/bitwarden/self-host) | Password manager 💤 |

### Streaming

| | App | What it does for me |
|:---:|---|---|
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/stremio.svg" width="28" alt=""> | [AIOStreams](https://github.com/Viren070/AIOStreams) | Combines Stremio add-ons into one sorted list |
| 🎞️ | [AIOMetadata](https://github.com/cedya77/aiometadata) | Posters, descriptions and catalogues |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/aiomanager.png" width="28" alt=""> | [AIOManager](https://github.com/Sonicx161/AIOManager) | Manages add-ons across devices |
| ✨ | [Watchly](https://github.com/TimilsinaBimal/Watchly) | Suggests what to watch next |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/crosswatch.svg" width="28" alt=""> | [CrossWatch](https://github.com/cenodude/CrossWatch) | Keeps watch history in sync between services |
| 💬 | [Community Subtitles](https://github.com/skoruppa/stremio-community-subtitles) | Subtitles, with a small bridge I added for anime |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/prowlarr.svg" width="28" alt=""> | [Prowlarr](https://github.com/Prowlarr/Prowlarr) | One place for search indexers |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/jellyfin.svg" width="28" alt=""> | [Jellyfin](https://github.com/jellyfin/jellyfin) and the \*arr apps | A classic media library 💤 |

💤 Set up, but switched off for now.

## 🖥️ Hardware

| Part | What I use | Job |
|---|---|---|
| ⚙️ Processor | 2 × Intel Xeon E5-2666 v3, 20 cores | Everything |
| 🧠 Memory | 128 GB | Room to experiment |
| 🎮 Graphics | Intel Arc A310 | Video conversion: small, cheap and good at it |
| ⚡ Fast storage | 1 TB NVMe, ZFS | System and app data |
| 🗄️ Big storage | 2 × 8 TB, mirrored | Photos and media |

It's an old X99 server board, not a rack full of new gear. You don't need one either.

## 🧠 Design choices

| Choice | Why |
|---|---|
| ❄️ **NixOS for the machine** | The system is a file. If an update breaks something, I start the previous version from the boot menu |
| 🐳 **Compose for the apps** | Almost every project ships a Compose file. I can change an app without rebuilding the system, and take it anywhere |
| 💾 **Two ZFS pools** | One for the system, one for app data. The system can be wiped and rebuilt without touching what matters |
| 📁 **One folder per app** | Settings, database and files sit together, so moving an app means moving a folder |
| 🔗 **Setup and data kept apart** | Files here are linked to where the apps run. The repository stays small, and data never mixes with code |
| 🔑 **Passkeys first** | One login to look after, and no passwords to leak |

## 📂 Structure

```text
.
├── ❄️ flake.nix               start here
├── 🖥️ hosts/meteor-server     the machine: disks, network, Docker, links
└── 🐳 apps
    ├── traefik                 routing at home
    ├── dockflare               routing from outside
    ├── auth                    login
    ├── immich                  photos
    ├── streaming               Stremio add-ons
    ├── media                   Jellyfin and friends
    ├── openwa                  WhatsApp
    └── bitwarden               passwords
```

New to this? Read [`configuration.nix`](hosts/meteor-server/configuration.nix) first: it's one commented file. Then open [`apps/auth/compose.yaml`](apps/auth/compose.yaml), the smallest complete app.

## 🗺️ Roadmap

The goal is to go from several virtual machines to a single system on the real hardware.

- [x] ❄️ Describe the server with NixOS
- [x] 🐳 Move the apps from Ubuntu to NixOS
- [x] 🎮 Move the graphics card with them
- [ ] 🛟 Automatic snapshots and backups
- [ ] 🗄️ Bring the big disks over from TrueNAS
- [ ] 🏡 Bring Home Assistant over
- [ ] 🧱 Remove Proxmox and run NixOS directly on the hardware

## 🌟 Build your own

Good places to start:

- [awesome-selfhosted](https://github.com/awesome-selfhosted/awesome-selfhosted): find something worth hosting
- [NixOS & Flakes Book](https://github.com/ryan4yin/nixos-and-flakes-book): learn NixOS from zero
- [Home operations community](https://github.com/onedr0p/home-ops): see how far a homelab can go

Start with one app you'll use every day. The rest will find you 😄

## 🙏 Thanks

To everyone behind the projects above. [`subtitles.py`](apps/streaming/community-subtitles/app-overlay/subtitles.py) is a modified file from Community Subtitles (MIT), and the Immich files follow the official ones. Icons by [Dashboard Icons](https://github.com/homarr-labs/dashboard-icons).
