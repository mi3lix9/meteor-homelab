"""Sends container releases that are at least 7 days old to the T3 webhook.

  send.py                     send what is due (daily, see updates.nix)
  send.py list                show the queue
  send.py block ID "REASON"   hold an update; it is sent again after 3 days

An update leaves the queue by itself once its digest is running.
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

DAY = 86400
WAIT = 7 * DAY
RECHECK = 3 * DAY
QUEUE = Path(os.environ.get("QUEUE_DIR", "/srv/apps/updates/queue"))


def split(image):
    """docker.io/library/redis:7-alpine -> (docker.io/library/redis, 7-alpine)"""
    image = image.split("@")[0]
    repo, _, tag = image.rpartition(":")
    return (repo, tag) if repo and "/" not in tag else (image, "latest")


def full_repo(repo):
    """Docker shortens Docker Hub names: redis -> docker.io/library/redis"""
    first, _, rest = repo.partition("/")
    if not rest:
        return f"docker.io/library/{repo}"
    if "." in first or ":" in first or first == "localhost":
        return repo
    return f"docker.io/{repo}"


def version(tag):
    """Exact versions compare by number; moving tags are all equal."""
    match = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)", tag)
    return tuple(map(int, match.groups())) if match else (0, 0, 0)


def docker(*args):
    return subprocess.run(["docker", *args], check=True, capture_output=True, text=True).stdout.split()


def running():
    """{repo: [digests of each container]}, every container of a repo counts."""
    result = {}
    containers = docker("ps", "-q")
    if not containers:
        raise SystemExit("No container is running, so nothing can be compared")
    for image_id in docker("inspect", "-f", "{{.Image}}", *containers):
        repo_digests = json.loads("".join(docker("image", "inspect", "-f", "{{json .RepoDigests}}", image_id)) or "[]")
        by_repo = {}
        for item in repo_digests or []:
            repo, digest = item.split("@")
            by_repo.setdefault(full_repo(repo), set()).add(digest)
        for repo, digests in by_repo.items():
            result.setdefault(repo, []).append(digests)
    return result


def load():
    items = []
    for path in sorted(QUEUE.glob("*.json")):
        item = json.loads(path.read_text())
        repo, tag = split(item["image"])
        items.append({**item, "id": path.stem, "repo": full_repo(repo), "tag": tag})
    return items


def order(item):
    return (version(item["tag"]), item["seen"], item["created"])


def save(item):
    path = QUEUE / f"{item['id']}.json"
    data = {k: v for k, v in item.items() if k not in ("id", "repo", "tag")}
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data) + "\n")
    tmp.replace(path)


def select(items, installed, now):
    """Returns (updates to send, items to remove)."""
    send, remove = [], []
    for repo in sorted({item["repo"] for item in items}):
        # Newest last. Redis 7 and 8 side by side would need separate queues; not used here.
        group = sorted((i for i in items if i["repo"] == repo), key=order)
        containers = installed.get(repo, [])
        # The last match: one release can have two tags, such as 3.8.3 and v3.8.3.
        runs = [n for n, i in enumerate(group) if containers and all(i["digest"] in d for d in containers)]
        if runs:
            remove += group[: runs[-1] + 1]  # this one runs, and older ones are history
            group = group[runs[-1] + 1 :]
        due = [i for i in group if now - i["seen"] >= WAIT]
        if not due:
            continue
        remove += due[:-1]  # only the newest release that is old enough
        newest = due[-1]
        if now - newest.get("checked", 0) >= RECHECK:
            send.append(newest)
    return send, remove


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "send"
    now = int(time.time())
    items = load()

    if command == "list":
        for item in sorted(items, key=lambda i: (i["repo"], order(i))):
            days = (item["seen"] + WAIT - now) / DAY
            state = f"blocked: {item['blocked']}" if "blocked" in item else "due" if days <= 0 else f"in {days:.1f} days"
            print(f"{item['image']}  {item['digest'][:19]}  {state}\n    {item['id']}")
    elif command == "block" and len(sys.argv) == 4:
        item = next((i for i in items if i["id"] == sys.argv[2]), None)
        if not item:
            raise SystemExit(f"Not in the queue: {sys.argv[2]}")
        save({**item, "blocked": sys.argv[3], "checked": now, "sent": 0})
    elif command == "send":
        send, remove = select(items, running(), now)
        for item in remove:
            (QUEUE / f"{item['id']}.json").unlink()
        if not send:
            print("Nothing is due")
            return
        keys = ("id", "image", "digest", "created", "blocked")
        body = json.dumps({"event": "container-updates", "updates": [{k: i[k] for k in keys if k in i} for i in send]})
        request = urllib.request.Request(
            os.environ["T3_WEBHOOK_URL"], body.encode(), {"Content-Type": "application/json", "User-Agent": "meteor-updates"}
        )
        with urllib.request.urlopen(request, timeout=30) as response:
            print(f"Sent {len(send)} update(s): HTTP {response.status}")
        for item in send:
            save({**item, "sent": item.get("sent", 0) + 1})
        stuck = [i["image"] for i in send if i.get("sent", 0) >= 2]
        if stuck:
            raise SystemExit("Sent before, but neither installed nor blocked: " + ", ".join(stuck))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
