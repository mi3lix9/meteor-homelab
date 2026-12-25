<div align="center">

# ☄️ meteor-homelab

**My home server, written down as files.**

![NixOS](https://img.shields.io/badge/NixOS-26.11-5277C3?logo=nixos&logoColor=white)
![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![ZFS](https://img.shields.io/badge/Storage-ZFS-2A667F)
![Gitleaks](https://img.shields.io/badge/Secrets-Gitleaks-8A2BE2)

</div>

> [!IMPORTANT]
> 🏠 **This is my personal setup.** It is built for my own hardware, network and habits, and it changes whenever I feel like it.
> You are welcome to read it and borrow ideas, but it is not a product: there is no support and no guarantee, and **it will not run on your machine as it is**. The disk IDs, addresses and SSH key are mine.

## 🧭 How it fits together

```mermaid
flowchart LR
    net([🌍 Internet]) --> cf[☁️ Cloudflare Tunnel<br/>managed by DockFlare]
    home([🏠 Home network]) --> tr[🚦 Traefik]
    subgraph server[☄️ meteor-server · NixOS]
        cf --> apps[🐳 Apps in Docker]
        tr --> apps
        apps --> zfs[(💾 ZFS<br/>app data)]
    end
    apps --> nas[(🗄️ TrueNAS<br/>photos and media)]
```

NixOS builds the system and installs Docker. Docker Compose runs the apps. NixOS also links the Compose files from this repository to where the apps live.

## 📦 What's inside

| Path | What it is |
|---|---|
| ❄️ `flake.nix`, `flake.lock` | Entry point, with the exact NixOS version locked |
| 🖥️ `hosts/meteor-server/` | System configuration: boot, ZFS, network, firewall, Docker, SSH |
| 🐳 `apps/<app>/` | One folder per app: its Compose file and an `.env.example` |
| 🔐 `.gitleaks.toml` | Rules for what counts as a secret |
| 🪝 `.githooks/` | Runs those rules before every commit and push |

## 🚀 Apps

| Stack | What it does | State |
|---|---|:---:|
| 🚦 `traefik` | Routes home network addresses to the apps, with HTTPS certificates | 🟢 |
| ☁️ `dockflare` | Publishes chosen apps through a Cloudflare Tunnel | 🟢 |
| 🔑 `auth` | [Pocket ID](https://github.com/pocket-id/pocket-id): one login for the apps, using passkeys | 🟢 |
| 📸 `immich` | Photo and video library | 🟢 |
| 🎬 `streaming` | Stremio add-ons, subtitles and Prowlarr | 🟢 |
| 💬 `openwa` | WhatsApp gateway for my own tools | 🟢 |
| 🍿 `media` | Jellyfin and the \*arr apps | ⚪ |
| 🔒 `bitwarden` | Password manager | ⚪ |

🟢 running · ⚪ set up, switched off

## 🖥️ The machine

| Part | Details |
|---|---|
| ⚙️ Server | Dual processor, 20 cores, 128 GB of memory |
| 🎮 Graphics | Intel Arc A310, for video conversion |
| 💾 System and apps | One 1 TB NVMe drive with two ZFS pools: `system` and `apps` |
| 🗄️ Photos and media | Two mirrored 8 TB disks on TrueNAS |
| 🧱 For now | NixOS runs as a virtual machine on Proxmox. The goal is to run it directly on the hardware |

## 🔐 Secrets

**No passwords, private keys or web addresses are kept here.** Compose files use `${NAME}`, and the real values stay in `.env` files on the server.

| Layer | What it does |
|---|---|
| 🙈 `.gitignore` | Ignores everything, then allows only known file types |
| 🔎 Gitleaks | Stops commits and pushes that contain passwords, keys, emails, `.env` files or my domain |
| 👀 Me | `git diff --staged` before committing, because no tool catches everything |

Turn the checks on once per clone:

```bash
git config core.hooksPath .githooks
```

The private domain is read from `/srv/apps/traefik/.env`, so that one rule only works on the server. To run every check by hand, use `.githooks/check`.

## 🛠️ Daily use

| I want to… | I do this |
|---|---|
| ❄️ Change the system | Edit, then `nixos-rebuild switch --flake ~/homelab --sudo` |
| 🐳 Change an app | Edit, then `cd /srv/apps/<app> && docker compose up -d` |
| ➕ Add an app | Add its files to the link list in `configuration.nix`, create `/srv/apps/<app>`, `git add`, rebuild, start it |
| ⏪ Undo a system change | Pick the previous version in the boot menu |

> [!NOTE]
> NixOS only sees files Git knows about, so run `git add` on new files before rebuilding.

<details>
<summary>♻️ <b>Rebuild from scratch</b></summary>

1. Install NixOS from this repository.
2. Create the shared networks: `docker network create` for `traefik`, `cloudflare-net` and `openwa`.
3. Restore `/srv/apps` from backup, including the `.env` files. Each `.env.example` lists the names.
4. Rebuild once more so the links are made, then start the apps.

</details>

## 🙏 Credits

- `apps/streaming/community-subtitles/app-overlay/subtitles.py` is a modified file from [stremio-community-subtitles](https://github.com/skoruppa/stremio-community-subtitles) (MIT, licence included next to it).
- `apps/immich/` is based on the official [Immich](https://github.com/immich-app/immich) Compose files.

---

<div align="center">

Made for one house 🏠 and shared in case it helps yours ☄️

</div>
