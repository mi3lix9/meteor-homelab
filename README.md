# Home server

| Folder | Holds |
|---|---|
| `hosts/meteor-server/` | NixOS configuration |
| `apps/<app>/` | Compose files, linked into `/srv/apps/<app>/` |

App data and the real `.env` files stay in `/srv/apps` and never go into Git.

## Change something

- **NixOS:** edit, then `nixos-rebuild switch --flake ~/homelab --sudo`
- **An app:** edit, then `cd /srv/apps/<app> && docker compose up -d`
- **A new app:** add its files to the link list in `configuration.nix`, create `/srv/apps/<app>`, rebuild, then start it

New files must be known to Git (`git add`) before NixOS can see them.

## Secrets

Gitleaks checks every commit and push. Turn the checks on once per clone:

    git config core.hooksPath .githooks

The private domain is read from `/srv/apps/traefik/.env`, so it is only checked on the server.
It can't catch everything, so read `git diff --staged` before committing.

## Rebuild from scratch

1. Install NixOS from this repository.
2. `docker network create` for `traefik`, `cloudflare-net` and `openwa`.
3. Restore `/srv/apps`, including the `.env` files (names are in each `.env.example`).
4. Rebuild once more, so the links are made, and start the apps.

The jam3eati app has its own repository.
