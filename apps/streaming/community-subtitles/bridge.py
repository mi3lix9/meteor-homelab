import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UPSTREAM = os.environ.get("UPSTREAM", "http://community-subtitles:4949")
PUBLIC_HOST = os.environ["PUBLIC_HOST"]  # set in compose.yaml
ANIME_LISTS_DIR = os.environ.get("ANIME_LISTS_DIR", "/app/anime-lists")
ID_PREFIXES = ["tt", "kitsu:", "mal:"]
CORS_HEADERS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "*",
    "Access-Control-Allow-Methods": "GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS",
}
HOP_BY_HOP_HEADERS = {
    "connection",
    "content-length",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
}
# Stremio puts extras in an extra path segment:
#   /subtitles/series/kitsu:ID:EP/filename=...&videoSize=....json
# Nuvio (and simple clients) use:
#   /subtitles/series/kitsu:ID:EP.json
# Only the latter used to match, so sequel remaps never ran for Stremio.
KITSU_SUB_RE = re.compile(
    r"(/(?:subtitles)/series/)(kitsu:(\d+):(\d+))(?=/|\.json)",
    re.IGNORECASE,
)
TT_SUB_RE = re.compile(
    r"(/(?:subtitles)/series/)(tt(\d+):(\d+):(\d+))(?=/|\.json)",
    re.IGNORECASE,
)
# Long-running anime releases use absolute numbers: S01E1176 or EP1176.
# Do not treat S17E43 as absolute 43.
ABS_EP_RE = re.compile(
    r"(?:S0*1E|[\s._-]EP)(\d{3,4})(?:[\s._-]|$|\.)",
    re.IGNORECASE,
)


def _first_id(value):
    if isinstance(value, list):
        return value[0] if value else None
    return value


def load_kitsu_remap(lists_dir):
    """Map sequel kitsu ids to (parent_kitsu_id, episode_offset).

    Community-subtitles looks up SubDL with the sequel's kitsu episode number
    and TVDB season, and never applies anime-list episode_offset. Split cours
    like Bleach TYBW Part IV (kitsu:49444:3) therefore miss. SubDL does find
    tracks under the parent series + absolute episode (kitsu:244:43).
    """
    remap = {}
    full_path = os.path.join(lists_dir, "anime-list-full.json")
    col_path = os.path.join(lists_dir, "collections", "kitsu_collection.json")
    if not os.path.isfile(full_path):
        print(f"anime remap skipped: missing {full_path}", flush=True)
        return remap

    with open(full_path, encoding="utf-8") as handle:
        entries = json.load(handle)

    offsets = {}
    seasons = {}
    for entry in entries:
        kitsu_id = _first_id(entry.get("kitsu_id"))
        if kitsu_id is None:
            continue
        try:
            kitsu_id = int(kitsu_id)
        except (TypeError, ValueError):
            continue
        # SubDL indexes Bleach TYBW as TMDB season 2, not TVDB season 17.
        season_info = entry.get("season") or {}
        season = season_info.get("tmdb")
        if season in (None, 0, "0"):
            season = season_info.get("tvdb")
        if season not in (None, 0, "0"):
            try:
                seasons[kitsu_id] = int(season)
            except (TypeError, ValueError):
                pass
        offset = entry.get("episode_offset") or {}
        raw = offset.get("tvdb")
        if raw is None:
            raw = offset.get("tmdb")
        if raw in (None, 0, "0"):
            continue
        try:
            offsets[kitsu_id] = int(raw)
        except (TypeError, ValueError):
            continue

    parent = {}
    if os.path.isfile(col_path):
        with open(col_path, encoding="utf-8") as handle:
            collections = json.load(handle)
        for collection in collections:
            ids = collection.get("ids") or []
            if len(ids) < 2:
                continue
            root = ids[0]
            for kitsu_id in ids[1:]:
                parent[kitsu_id] = root

    for kitsu_id, offset in offsets.items():
        root = parent.get(kitsu_id)
        if root is None or root == kitsu_id:
            continue
        remap[kitsu_id] = (int(root), offset, seasons.get(kitsu_id))

    print(f"loaded {len(remap)} kitsu sequel remaps from {lists_dir}", flush=True)
    return remap


KITSU_REMAP = load_kitsu_remap(ANIME_LISTS_DIR)


def load_kitsu_to_imdb(raw):
    """Map kitsu id -> (imdb id, imdb season, episode offset).

    SubDL files some newer anime only under IMDb ids, so kitsu/mal lookups come
    back empty. These titles are standalone entries with no sequel grouping in
    anime-lists either, so KITSU_REMAP cannot reach them. Sending the IMDb id
    upstream instead is the only form that matches.

    Extend via KITSU_TO_IMDB_OVERRIDES, e.g. {"50497": ["tt39395275", 1, 0]}.
    """
    mapping = {
        # Dragon Ball Super: Beerus (2026) - anilist 206814, mal 63367.
        50497: ("tt39395275", 1, 0),
    }
    if raw:
        try:
            for key, value in json.loads(raw).items():
                imdb_id, season, offset = value
                mapping[int(key)] = (str(imdb_id), int(season), int(offset))
        except (ValueError, TypeError, AttributeError) as exc:
            print(f"KITSU_TO_IMDB_OVERRIDES ignored: {exc}", flush=True)
    print(f"loaded {len(mapping)} kitsu->imdb overrides", flush=True)
    return mapping


KITSU_TO_IMDB = load_kitsu_to_imdb(os.environ.get("KITSU_TO_IMDB_OVERRIDES"))


def load_imdb_to_kitsu(lists_dir):
    """Map IMDb tt digits -> kitsu id for long-running anime.

    Stremio asks for tt0388629:23:21 (TVDB season). Nuvio asks for kitsu:12:1176.
    SubDL only reliably matches the kitsu absolute episode.
    """
    mapping = {}
    full_path = os.path.join(lists_dir, "anime-list-full.json")
    if not os.path.isfile(full_path):
        print(f"imdb remap skipped: missing {full_path}", flush=True)
        return mapping
    with open(full_path, encoding="utf-8") as handle:
        entries = json.load(handle)
    for entry in entries:
        if (entry.get("type") or "").upper() not in {"", "TV"}:
            continue
        kitsu_id = _first_id(entry.get("kitsu_id"))
        imdb = entry.get("imdb_id")
        if kitsu_id is None or not imdb:
            continue
        try:
            kitsu_id = int(kitsu_id)
        except (TypeError, ValueError):
            continue
        ids = imdb if isinstance(imdb, list) else [imdb]
        for raw in ids:
            digits = re.sub(r"\D", "", str(raw))
            if digits and digits not in mapping:
                mapping[digits] = kitsu_id
    print(f"loaded {len(mapping)} imdb->kitsu maps from {lists_dir}", flush=True)
    return mapping


IMDB_TO_KITSU = load_imdb_to_kitsu(ANIME_LISTS_DIR)


def _strip_to_id(decoded, match, new_id):
    return decoded[: match.start(2)] + new_id + ".json"


def parse_absolute_episode(text):
    match = ABS_EP_RE.search(text or "")
    if not match:
        return None
    return int(match.group(1))


def rewrite_subtitle_path(path):
    decoded = urllib.parse.unquote(path.partition("?")[0])

    kitsu_match = KITSU_SUB_RE.search(decoded)
    if kitsu_match:
        kitsu_id = int(kitsu_match.group(3))
        episode = int(kitsu_match.group(4))
        # Explicit IMDb overrides win: these titles have no usable kitsu entry
        # upstream, so a KITSU_REMAP hit would still come back empty.
        imdb_mapped = KITSU_TO_IMDB.get(kitsu_id)
        if imdb_mapped:
            imdb_id, season, offset = imdb_mapped
            new_id = f"{imdb_id}:{season}:{episode + offset}"
            print(
                f"remap {kitsu_match.group(2)} -> {new_id} (imdb override)",
                flush=True,
            )
            return _strip_to_id(decoded, kitsu_match, new_id)
        mapped = KITSU_REMAP.get(kitsu_id)
        if mapped:
            parent, offset, tvdb_season = mapped
            abs_ep = episode + offset
            new_id = f"kitsu:{parent}:{abs_ep}"
            # Keep a synthetic SxxExx filename so SubDL is searched with the
            # sequel's TVDB season (parent kitsu mapping has season=None).
            # Full torrent extras are still stripped (season packs match wrong eps).
            if tvdb_season:
                new_path = (
                    decoded[: kitsu_match.start(2)]
                    + new_id
                    + f"/filename=S{int(tvdb_season):02d}E{abs_ep:02d}.json"
                )
                print(
                    f"remap {kitsu_match.group(2)} -> {new_id} "
                    f"(parent={parent} offset={offset} season={tvdb_season}; "
                    f"filename=S{int(tvdb_season):02d}E{abs_ep:02d})",
                    flush=True,
                )
                return new_path
            print(
                f"remap {kitsu_match.group(2)} -> {new_id} "
                f"(parent={parent} offset={offset}; extras stripped)",
                flush=True,
            )
            return _strip_to_id(decoded, kitsu_match, new_id)
        # Filename extras make SubDL pick the wrong episode (e.g. 1162-1163 pack).
        if "/" in decoded[kitsu_match.end(2) :]:
            print(f"strip extras for {kitsu_match.group(2)}", flush=True)
            return _strip_to_id(decoded, kitsu_match, kitsu_match.group(2))
        return path

    tt_match = TT_SUB_RE.search(decoded)
    if tt_match:
        imdb_digits = tt_match.group(3)
        abs_ep = parse_absolute_episode(decoded[tt_match.end(2) :])
        kitsu_id = IMDB_TO_KITSU.get(imdb_digits)
        if kitsu_id and abs_ep:
            new_id = f"kitsu:{kitsu_id}:{abs_ep}"
            print(
                f"remap {tt_match.group(2)} filename ep {abs_ep} -> {new_id} (extras stripped)",
                flush=True,
            )
            return _strip_to_id(decoded, tt_match, new_id)
        print(
            f"no imdb remap for {tt_match.group(2)} abs_ep={abs_ep} kitsu={kitsu_id}",
            flush=True,
        )
    return path


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


def _header_dict(headers):
    if headers is None:
        return {}
    if hasattr(headers, "items"):
        return {name: value for name, value in headers.items()}
    return dict(headers)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "scs-bridge"
    sys_version = ""

    def do_GET(self):
        self._proxy()

    def do_HEAD(self):
        self._proxy()

    def do_POST(self):
        self._proxy()

    def do_PUT(self):
        self._proxy()

    def do_PATCH(self):
        self._proxy()

    def do_DELETE(self):
        self._proxy()

    def do_OPTIONS(self):
        self.send_response(204)
        for name, value in CORS_HEADERS.items():
            self.send_header(name, value)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _proxy(self):
        length = int(self.headers.get("Content-Length", 0) or 0)
        body = self.rfile.read(length) if length else None

        headers = {}
        for name, value in self.headers.items():
            if name.lower() not in HOP_BY_HOP_HEADERS and name.lower() != "host":
                headers[name] = value
        headers["Host"] = PUBLIC_HOST
        headers["X-Forwarded-Host"] = PUBLIC_HOST
        headers["X-Forwarded-Proto"] = "https"
        headers.setdefault("User-Agent", "AIOStreams subtitle bridge")

        upstream_path = rewrite_subtitle_path(self.path)
        request = urllib.request.Request(
            f"{UPSTREAM}{upstream_path}",
            data=body,
            headers=headers,
            method=self.command,
        )
        timeout = 120 if self.command in {"POST", "PUT", "PATCH"} else 45

        try:
            with OPENER.open(request, timeout=timeout) as response:
                resp_body = b"" if self.command == "HEAD" else response.read()
                resp_headers = _header_dict(response.headers)
                status = response.status
        except urllib.error.HTTPError as error:
            resp_body = b"" if self.command == "HEAD" else error.read()
            resp_headers = _header_dict(error.headers)
            status = error.code
        except Exception as error:
            resp_body = json.dumps({"error": str(error)}).encode()
            resp_headers = {"Content-Type": "application/json"}
            status = 502

        if (
            self.command == "GET"
            and self.path.split("?", 1)[0].endswith("/manifest.json")
            and status == 200
        ):
            manifest = json.loads(resp_body)
            manifest.pop("stremioAddonsConfig", None)
            manifest["id"] = "community.mi3lix9.subtitles"
            manifest["name"] = "Mighty Subtitles"
            manifest["idPrefixes"] = ID_PREFIXES
            manifest["resources"] = ["subtitles"]
            resp_body = json.dumps(manifest, separators=(",", ":")).encode()
            resp_headers["Content-Type"] = "application/json; charset=utf-8"

        self.send_response(status)
        for name, value in resp_headers.items():
            lower = name.lower()
            if lower in HOP_BY_HOP_HEADERS or lower.startswith("access-control-"):
                continue
            self.send_header(name, value)
        for name, value in CORS_HEADERS.items():
            self.send_header(name, value)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.send_header("Content-Length", str(len(resp_body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(resp_body)

    def log_message(self, format, *args):
        print(f"{self.address_string()} - {format % args}", flush=True)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 4948), Handler).serve_forever()
