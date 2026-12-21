#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["requests", "pyyaml"]
# ///
"""Sync Jellyfin watch-order playlists from franchises.yaml. Dry-run unless --apply."""
import argparse
import base64
import collections
import os
import pathlib
import re
import sys
import time
import unicodedata
from itertools import batched

import requests
import yaml

HERE = pathlib.Path(__file__).parent
MARKER = "[géré par jellyfin-playlists]"
CONFIG_PATH = "homelab/argocd/applications/media/jellyfin/playlists/franchises.yaml"
# Runtime is rarely probed on specials, so films are spotted by name too.
FILM_HINT = re.compile(r"劇場版|映画|movie|film|\bova\b|\boad\b", re.I)
SPECIAL_MOVIE_TICKS = 60 * 60 * 10**7
# A regular episode this long is likely a film filed under a season number.
FILM_IN_SEASON_TICKS = 75 * 60 * 10**7


class Api:
    def __init__(self, url, key):
        self.url = url.rstrip("/")
        self.s = requests.Session()
        self.s.headers["Authorization"] = f'MediaBrowser Token="{key}"'
        self.writable = set()  # ids of playlists this script owns

    def get(self, path, **params):
        r = self.s.get(self.url + path, params=params, timeout=120)
        r.raise_for_status()
        return r.json()

    def write(self, method, path, body=None, raw=None, **params):
        # Hard guard: the only writes allowed are creating a playlist or touching one we own.
        parts = path.split("/")
        if not (path == "/Playlists" or (parts[1] in ("Playlists", "Items") and parts[2] in self.writable)):
            raise RuntimeError(f"refus d'écrire hors de nos playlists : {method} {path}")
        kw = {"data": raw[0], "headers": {"Content-Type": raw[1]}} if raw else {"json": body}
        r = self.s.request(method, self.url + path, params=params, timeout=120, **kw)
        r.raise_for_status()
        return r.json() if r.content else None


def norm(s):
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]", "", s.lower())


class Library:
    def __init__(self, items):
        self.series_name, self.series_id, self.movies, self.eps, self.virt, self.dupes = {}, {}, {}, {}, {}, []
        tmdb_of = {}
        for i in items:
            if i["Type"] == "Series" and (t := i.get("ProviderIds", {}).get("Tmdb")):
                tmdb_of[i["Id"]] = t
                self.series_name.setdefault(t, i["Name"])
                if "Primary" in i.get("ImageTags", {}):
                    self.series_id.setdefault(t, i["Id"])
        # Sorted by path so the pick among duplicate files is stable between runs.
        for i in sorted(items, key=lambda i: i.get("Path") or ""):
            if i["Type"] == "Movie" and (t := i.get("ProviderIds", {}).get("Tmdb")):
                key, store = t, self.movies
            elif i["Type"] == "Episode" and i.get("IndexNumber") is not None and i.get("SeriesId") in tmdb_of:
                key, store = (tmdb_of[i["SeriesId"]], i.get("ParentIndexNumber"), i["IndexNumber"]), self.eps
            else:
                continue
            if i.get("LocationType") == "Virtual":  # known episode without a file
                if store is self.eps:
                    self.virt.setdefault(key, i)
            elif key in store:
                self.dupes.append(i.get("Path") or i["Name"])
            else:
                store[key] = i

    def episode(self, key):
        """(id, downloaded) of an episode, real file first, else its virtual placeholder."""
        if key in self.eps:
            return self.eps[key]["Id"], True
        return (self.virt[key]["Id"], False) if key in self.virt else (None, False)

    def resolve(self, entry, default_series, skip=frozenset()):
        """Return (ids in order, how many are downloaded, label of what is missing or None)."""
        kinds = {"movie", "season", "special"} & entry.keys()
        if len(kinds) != 1:
            raise ValueError(f"entrée invalide (movie, season ou special attendu) : {entry}")
        if "movie" in entry:
            m = self.movies.get(str(entry["movie"]))
            if m:
                return [m["Id"]], 1, None
            # A missing film whose episodes stand in for it is not really missing.
            return [], 0, None if "replaces" in entry else entry.get("title", f"film TMDB {entry['movie']}")
        series = str(entry.get("series", default_series))
        name = entry.get("title") or self.series_name.get(series, f"série TMDB {series}")
        if "special" in entry:
            i, real = self.episode((series, 0, entry["special"]))
            label = f"{name} (S0E{entry['special']})"
            return ([i] if i else []), int(real), None if real else label
        season = entry["season"]
        first, last = entry.get("episodes", [0, 10**6])
        keys = sorted({k for k in [*self.eps, *self.virt] if k[:2] == (series, season) and first <= k[2] <= last} - skip)
        got = [self.episode(k) for k in keys]
        real = sum(r for _, r in got)
        label = name if "title" in entry else f"{name} S{season}" + (
            "" if "episodes" not in entry else f"E{first}" if first == last else f"E{first}-{last}")
        if not got:
            return [], 0, label
        if not real:
            label += " : saison entière manquante"
        elif real < len(got):
            label += f" : {len(got) - real} manquant(s) sur {len(got)}"
        return [i for i, _ in got], real, None if real == len(got) else label

    def plan(self, order, default_series=None):
        """Return (ids, missing, interleaved, downloaded). interleaved is False when the list is
        one series' episodes in their own order, which Jellyfin already plays without a playlist."""
        skip = set()
        for e in order:
            if "replaces" in e and str(e.get("movie")) in self.movies:
                r = e["replaces"]
                s = str(r.get("series", default_series))
                skip |= {(s, r["season"], n) for n in range(r["episodes"][0], r["episodes"][1] + 1)}
        ids, missing, sources, downloaded = [], [], set(), 0
        for entry in order:
            got, real, miss = self.resolve(entry, default_series, skip)
            ids += [i for i in got if i not in ids]
            downloaded += real
            if got:
                sources.add("season" in entry and str(entry.get("series", default_series)))
            if miss:
                missing.append(miss)
        return ids, missing, False in sources or len(sources) > 1, downloaded


def candidates(lib, cfg):
    """Unreferenced films/long specials that may belong in a franchise."""
    used_movies, used_specials, used_series = set(), set(), set()
    for f in cfg.get("franchises", []):
        used_series.add(str(f.get("series")))
        for e in f["order"]:
            if "movie" in e:
                used_movies.add(str(e["movie"]))
            if "special" in e:
                used_specials.add((str(e.get("series", f.get("series"))), e["special"]))
    out = []
    for (s, season, ep), e in lib.eps.items():
        long_or_named = (e.get("RunTimeTicks") or 0) >= SPECIAL_MOVIE_TICKS or FILM_HINT.search(e.get("Name") or "")
        if season == 0 and long_or_named and (s, ep) not in used_specials:
            out.append(f"{lib.series_name.get(s)} S0E{ep} « {e.get('Name')} »")
        elif season and (e.get("RunTimeTicks") or 0) >= FILM_IN_SEASON_TICKS:
            mins = e["RunTimeTicks"] // (60 * 10**7)
            out.append(f"{lib.series_name.get(s)} S{season}E{ep} « {e.get('Name')} » dure {mins} min : film mal rangé ?")
    names = {norm(n): t for t, n in lib.series_name.items() if len(norm(n)) >= 5}
    for t, m in lib.movies.items():
        if t in used_movies:
            continue
        for n, s in names.items():
            if norm(m["Name"]).startswith(n):
                out.append(f"film « {m['Name']} » ↔ série {lib.series_name[s]}")
    return sorted(out)


def overview(poster, tag=None):
    return f"{MARKER} Ordre défini dans {CONFIG_PATH}." + (f" [affiche {poster} {tag}]" if poster else "")


def poster_of(lib, franchise):
    """Jellyfin id of the poster to show: `poster` (TMDB film), else the series, else the first film."""
    def film(tmdb):
        m = lib.movies.get(str(tmdb))
        return m["Id"] if m and "Primary" in m.get("ImageTags", {}) else None

    if "poster" in franchise:
        return film(franchise["poster"])
    return lib.series_id.get(str(franchise.get("series"))) or next(
        filter(None, (film(e["movie"]) for e in franchise["order"] if "movie" in e)), None)


def primary_tag(api, uid, pid):
    return api.get(f"/Items/{pid}", userId=uid).get("ImageTags", {}).get("Primary")


def set_poster(api, uid, pid, src, apply, created):
    """Replace Jellyfin's auto 2x2 collage with one poster. The Overview records the poster's
    image tag, so a collage drawn over it later (tag changed) is caught on the next run."""
    item = api.get(f"/Items/{pid}", userId=uid)
    if item.get("Overview") == overview(src, item.get("ImageTags", {}).get("Primary")):
        return False
    if apply:
        if created:
            # A new playlist gets its collage drawn in the background shortly after creation:
            # post only once that is done, or it lands on top of ours.
            for _ in range(30):
                if primary_tag(api, uid, pid):
                    break
                time.sleep(2)
            time.sleep(5)
        img = api.s.get(f"{api.url}/Items/{src}/Images/Primary", timeout=120)
        img.raise_for_status()
        api.write("POST", f"/Items/{pid}/Images/Primary",
                  raw=(base64.b64encode(img.content), img.headers["Content-Type"]))
        item["Overview"] = overview(src, primary_tag(api, uid, pid))
        api.write("POST", f"/Items/{pid}", item)
    return True


def sync_playlist(api, owned, uid, name, ids, apply, why_empty="rien de téléchargé"):
    pid = owned.get(name)
    if not ids:
        if pid is None:
            return f"– {name} : {why_empty}, playlist non créée"
        if apply:
            api.write("DELETE", f"/Items/{pid}")
        return f"- {name} : {why_empty}, playlist supprimée"
    if pid is None:
        if apply:
            body = {"Name": name, "Ids": ids, "UserId": uid, "MediaType": "Video"}
            pid = api.write("POST", "/Playlists", body)["Id"]
            api.writable.add(pid)
            item = api.get(f"/Items/{pid}", userId=uid)
            item["Overview"] = overview(None)
            api.write("POST", f"/Items/{pid}", item)
            owned[name] = pid
        return f"+ {name} : création, {len(ids)} éléments"
    entries = api.get(f"/Playlists/{pid}/Items", userId=uid)["Items"]
    current = [i["Id"] for i in entries]
    if current == ids:
        return f"= {name} : à jour ({len(ids)} éléments)"
    added, removed = len(set(ids) - set(current)), len(set(current) - set(ids))
    appended_only = ids[: len(current)] == current
    if apply:
        # UpdatePlaylist (POST /Playlists/{id}) needs a calling user, which an API key lacks:
        # edit entries instead, appending when possible, else clearing and re-adding in order.
        tail = ids[len(current):] if appended_only else ids
        if not appended_only:
            for chunk in batched([e["PlaylistItemId"] for e in entries], 50):
                api.write("DELETE", f"/Playlists/{pid}/Items", entryIds=",".join(chunk))
        for chunk in batched(tail, 50):
            api.write("POST", f"/Playlists/{pid}/Items", ids=",".join(chunk), userId=uid)
    how = "ajout en fin" if appended_only else "ordre rétabli"
    return f"~ {name} : mise à jour (+{added} / -{removed}, {how}) → {len(ids)} éléments"


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--apply", action="store_true", help="écrire réellement (défaut : dry-run)")
    ap.add_argument("--config", default=HERE / "franchises.yaml", type=pathlib.Path)
    args = ap.parse_args()

    env = HERE / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())
    api = Api(os.environ["JELLYFIN_URL"], os.environ["JELLYFIN_API_KEY"])
    cfg = yaml.safe_load(args.config.read_text())

    uid = next((u["Id"] for u in api.get("/Users") if u["Name"] == cfg["owner"]), None)
    if uid is None:
        sys.exit(f"utilisateur Jellyfin {cfg['owner']} introuvable")
    lib = Library(api.get("/Items", userId=uid, Recursive="true", IncludeItemTypes="Movie,Series,Episode",
                          Fields="ProviderIds,ProductionYear,ParentIndexNumber,IndexNumber,Path,RunTimeTicks")["Items"])
    if not lib.movies and not lib.eps:
        sys.exit("bibliothèque vide : abandon plutôt que de vider toutes les playlists")
    playlists = api.get("/Items", userId=uid, Recursive="true", IncludeItemTypes="Playlist", Fields="Overview")["Items"]
    owned = {p["Name"]: p["Id"] for p in playlists if MARKER in (p.get("Overview") or "")}
    api.writable |= set(owned.values())

    print(("APPLY" if args.apply else "DRY-RUN (relancer avec --apply pour écrire)") + "\n")
    wanted, missing = [], {}
    lists = [(f["name"], f["order"], f.get("series"), True, poster_of(lib, f)) for f in cfg.get("franchises", [])]
    if wl := cfg.get("watchlist"):
        lists.append((wl["name"], wl.get("items") or [], None, False, None))
    for name, order, series, needs_interleave, poster in lists:
        ids, miss, interleaved, downloaded = lib.plan(order, series)
        wanted.append(name)
        if not downloaded:
            print(sync_playlist(api, owned, uid, name, [], args.apply))
        elif needs_interleave and not interleaved:
            print(sync_playlist(api, owned, uid, name, [], args.apply, "seulement les épisodes d'une série"))
        else:
            msg = sync_playlist(api, owned, uid, name, ids, args.apply)
            print(msg)
            if poster and name in owned and set_poster(api, uid, owned[name], poster, args.apply, msg[0] == "+"):
                print("  ↳ affiche " + ("posée" if args.apply else "à poser"))
        if miss:
            missing[name] = miss

    if orphans := sorted(set(owned) - set(wanted)):
        print("\nPlaylists gérées absentes du YAML (laissées telles quelles) :", *orphans, sep="\n  ")
    if missing:
        print("\nManquant pour compléter :")
        for name, miss in missing.items():
            print(f"  {name}:", *miss, sep="\n    - ")
    if lib.dupes:
        dirs = collections.Counter(os.path.dirname(p) for p in lib.dupes)
        print(f"\nFichiers en double ignorés ({len(lib.dupes)}) :", *(f"{n} × {d}" for d, n in dirs.items()), sep="\n  ")
    if cand := candidates(lib, cfg):
        print("\nÀ examiner (films/specials longs non référencés) :", *cand, sep="\n  ")


def _self_test():
    lib = Library([
        {"Type": "Series", "Id": "s", "Name": "Made In Abyss", "ProviderIds": {"Tmdb": "1"}},
        {"Type": "Episode", "Id": "e2", "SeriesId": "s", "ParentIndexNumber": 2, "IndexNumber": 2, "Path": "b"},
        {"Type": "Episode", "Id": "e1", "SeriesId": "s", "ParentIndexNumber": 2, "IndexNumber": 1, "Path": "c"},
        {"Type": "Episode", "Id": "dup", "SeriesId": "s", "ParentIndexNumber": 2, "IndexNumber": 1, "Path": "d"},
        {"Type": "Episode", "Id": "v", "SeriesId": "s", "ParentIndexNumber": 2, "IndexNumber": 3,
         "LocationType": "Virtual"},
        {"Type": "Movie", "Id": "m", "Name": "Film", "ProviderIds": {"Tmdb": "9"}},
    ])
    order = [{"season": 1}, {"movie": 9}, {"season": 2}, {"movie": 7, "title": "Absent"}]
    expected = (["m", "e1", "e2", "v"], ["Made In Abyss S1", "Made In Abyss S2 : 1 manquant(s) sur 3", "Absent"], True, 3)
    assert lib.plan(order, 1) == expected, lib.plan(order, 1)
    assert lib.plan([{"season": 2}], 1)[2] is False
    assert lib.plan([{"season": 2, "episodes": [2, 3]}, {"season": 2, "episodes": [1, 1]}], 1)[0] == ["e2", "v", "e1"]
    # A present film drops the episodes it replaces; a missing one is not reported.
    covered = {"season": 2, "episodes": [2, 3]}
    assert lib.plan([{"movie": 9, "replaces": covered}, {"season": 2}], 1)[:2] == (["m", "e1"], [])
    assert lib.plan([{"movie": 7, "replaces": covered}, {"season": 2}], 1)[1] == ["Made In Abyss S2 : 1 manquant(s) sur 3"]
    assert lib.dupes == ["d"]
    try:
        lib.resolve({"season": 1, "movie": 2}, 1)
        raise AssertionError("ambiguous entry accepted")
    except ValueError:
        pass


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        _self_test()
        print("ok")
    else:
        main()
