#!/usr/bin/env python3
"""Geocode catalog restaurants that have no coordinates, using Nominatim (OpenStreetMap).

Fallback layers, tried in order:
  1. geo_precision "address" (restaurants without lat/lon): "<name>, <address>, Brasília, DF",
     then "<address>, Brasília, DF".
  2. geo_precision "block" (~150 m): restaurants in a Plano Piloto neighborhood whose address
     carries a Brasília block code ("CLS 313", "SCLN 310", "Comércio Local Norte 403", ...).
     The code is geocoded as "CLS 313, Brasília, DF" and, for commercial sectors, as the
     residential twin "SQS 313, Brasília, DF". A hit counts only when its display name carries
     the same code and number as a standalone token. This layer also upgrades restaurants that
     only have a neighborhood centroid; a "block" result is never overwritten by a centroid.
  3. geo_precision "neighborhood" (restaurants still without lat/lon): centroid of the "address"
     restaurants in the same neighborhood (needs at least 2 of them), else a geocode of
     "<neighborhood>, Brasília, DF".
Restaurants without a reliable result keep no lat/lon/geo_precision.

Every result must lie inside the Federal District box and, when Nominatim reports a
state, inside "Distrito Federal". Results are cached in tools/.geocode_cache.json, so
reruns reuse answers and an interrupted run can be resumed. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Callable, Iterable

TOOLS_DIR = Path(__file__).resolve().parent
CATALOG_PATH = TOOLS_DIR.parent / "Resources" / "Catalog" / "catalog.json"
CACHE_PATH = TOOLS_DIR / ".geocode_cache.json"

NOMINATIM_URL = "https://nominatim.openstreetmap.org/search"
USER_AGENT = "catalog-geocoder/1.0"
MIN_REQUEST_INTERVAL = 1.0  # Nominatim policy: at most 1 request per second
MAX_ATTEMPTS = 4
CITY_SUFFIX = "Brasília, DF"
# Nominatim viewbox order: left (min lon), top (max lat), right (max lon), bottom (min lat).
VIEWBOX = "-48.3,-15.45,-47.3,-16.1"

DF_LAT_RANGE = (-16.1, -15.45)
DF_LON_RANGE = (-48.3, -47.3)
DF_STATE = "distrito federal"
# Administrative areas: a restaurant must not resolve to one of these in address layers.
AREA_CLASSES = {"place", "boundary"}
MIN_CENTROID_POINTS = 2
# Only these neighborhoods use the Plano Piloto block codes; elsewhere "CLS", "QS", ... are ambiguous.
PLANO_PILOTO_NEIGHBORHOODS = {"Asa Sul", "Asa Norte", "Sudoeste", "Noroeste", "Octogonal", "Cruzeiro"}
# Longer codes come first so that alternation prefers "CLSW" over "CLS".
BLOCK_CODES = ("SCLN", "SCLS", "CLSW", "CRSW", "SQSW", "SQNW", "CRNW", "CLS", "CLN", "SQS", "SQN", "CRS", "CRN", "EQS", "EQN")
BLOCK_ALIASES = {"SCLN": "CLN", "SCLS": "CLS"}
# Residential sector with the same block numbers, tried after the commercial sector.
RESIDENTIAL_TWIN = {"CLS": "SQS", "CRS": "SQS", "EQS": "SQS", "CLN": "SQN", "CRN": "SQN", "EQN": "SQN"}
BLOCK_PATTERN = re.compile(
    r"(?<![A-Za-z0-9])"
    r"(?:Com[ée]rcio\s+Local\s+(?P<side>Norte|Sul)|(?P<code>" + "|".join(BLOCK_CODES) + r"))"
    r"[\s.\-]*(?P<number>\d{1,3})(?!\d)",
    re.IGNORECASE,
)

Candidate = dict[str, Any]
Lookup = Callable[[str], list[Candidate]]


class GeocodeError(RuntimeError):
    """Nominatim kept failing; the catalog is left untouched and the cache keeps progress."""


def has_coordinates(record: dict[str, Any]) -> bool:
    return record.get("lat") is not None and record.get("lon") is not None


def in_df_box(lat: Any, lon: Any) -> bool:
    try:
        lat, lon = float(lat), float(lon)
    except (TypeError, ValueError):
        return False
    return DF_LAT_RANGE[0] <= lat <= DF_LAT_RANGE[1] and DF_LON_RANGE[0] <= lon <= DF_LON_RANGE[1]


def to_candidate(result: dict[str, Any]) -> Candidate | None:
    """Turn one raw Nominatim hit into a candidate, or None if it is outside the DF."""
    try:
        lat, lon = float(result["lat"]), float(result["lon"])
    except (KeyError, TypeError, ValueError):
        return None
    if not in_df_box(lat, lon):
        return None
    state = str((result.get("address") or {}).get("state") or "")
    if state and DF_STATE not in state.lower():
        return None
    return {
        "lat": round(lat, 6),
        "lon": round(lon, 6),
        "osm_class": result.get("class"),
        "osm_type": result.get("type"),
        "display_name": result.get("display_name") or "",
    }


def filter_candidates(results: Iterable[dict[str, Any]]) -> list[Candidate]:
    return [candidate for candidate in map(to_candidate, results) if candidate is not None]


def house_number(address: str) -> str | None:
    """First standalone number in the address, e.g. '313' for 'Asa Sul CLS 313 bloco B'."""
    match = re.search(r"(?<!\d)(\d+)(?!\d)", address)
    return match.group(1) if match else None


def pick_address_candidate(candidates: list[Candidate], number: str | None) -> Candidate | None:
    """First non-area hit whose display name carries the address number (guards against nearby blocks)."""
    for candidate in candidates:
        if candidate.get("osm_class") in AREA_CLASSES:
            continue
        if number and not re.search(rf"(?<!\d){re.escape(number)}(?!\d)", candidate.get("display_name", "")):
            continue
        return candidate
    return None


def pick_area_candidate(candidates: list[Candidate]) -> Candidate | None:
    """For a neighborhood name: prefer administrative areas, otherwise take the top hit."""
    areas = [candidate for candidate in candidates if candidate.get("osm_class") in AREA_CLASSES]
    chosen = areas or candidates
    return chosen[0] if chosen else None


def address_queries(restaurant: dict[str, Any]) -> list[str]:
    name = (restaurant.get("name") or "").strip()
    address = (restaurant.get("address") or "").strip()
    if not address:
        return []
    queries = [f"{address}, {CITY_SUFFIX}"]
    if name:
        queries.insert(0, f"{name}, {address}, {CITY_SUFFIX}")
    return queries


def resolve_address(restaurant: dict[str, Any], lookup: Lookup) -> tuple[float, float] | None:
    number = house_number(restaurant.get("address") or "")
    for query in address_queries(restaurant):
        candidate = pick_address_candidate(lookup(query), number)
        if candidate:
            return candidate["lat"], candidate["lon"]
    return None


def parse_block_code(restaurant: dict[str, Any]) -> tuple[str, str] | None:
    """First Brasília block code in a Plano Piloto address, e.g. ('CLS', '313') for 'Asa Sul CLS 313 bloco B'."""
    if restaurant.get("neighborhood") not in PLANO_PILOTO_NEIGHBORHOODS:
        return None
    match = BLOCK_PATTERN.search(restaurant.get("address") or "")
    if not match:
        return None
    if match.group("code"):
        code = match.group("code").upper()
        code = BLOCK_ALIASES.get(code, code)
    else:
        code = "CLN" if match.group("side").lower() == "norte" else "CLS"
    return code, match.group("number")


def block_codes(code: str) -> list[str]:
    """The block sector and its residential twin when it has one: CLS -> [CLS, SQS], SQS -> [SQS]."""
    twin = RESIDENTIAL_TWIN.get(code)
    return [code, twin] if twin else [code]


def block_queries(code: str, number: str) -> list[str]:
    return [f"{sector} {number}, {CITY_SUFFIX}" for sector in block_codes(code)]


def block_token_pattern(accepted: str) -> re.Pattern[str]:
    """Matches '<CODE> <number>' as a standalone token, e.g. 'CLS 313' but not 'CLS 3130' or 'XCLS 313'."""
    code, number = accepted.split()
    return re.compile(rf"(?<![A-Za-z0-9]){re.escape(code)}\s*{re.escape(number)}(?!\d)", re.IGNORECASE)


def pick_block_candidate(candidates: list[Candidate], accepted_codes: list[str]) -> Candidate | None:
    """First hit (any OSM class) whose display name carries one of the accepted block tokens."""
    patterns = [block_token_pattern(accepted) for accepted in accepted_codes]
    for candidate in candidates:
        display = candidate.get("display_name", "")
        if any(pattern.search(display) for pattern in patterns):
            return candidate
    return None


def resolve_block(restaurant: dict[str, Any], lookup: Lookup) -> tuple[float, float] | None:
    parsed = parse_block_code(restaurant)
    if parsed is None:
        return None
    code, number = parsed
    accepted = [f"{sector} {number}" for sector in block_codes(code)]
    for query in block_queries(code, number):
        candidate = pick_block_candidate(lookup(query), accepted)
        if candidate:
            return candidate["lat"], candidate["lon"]
    return None


def neighborhood_centroid(records: list[dict[str, Any]], neighborhood: str) -> tuple[float, float] | None:
    points = [
        (record["lat"], record["lon"])
        for record in records
        if record.get("neighborhood") == neighborhood
        and record.get("geo_precision") == "address"
        and has_coordinates(record)
    ]
    if len(points) < MIN_CENTROID_POINTS:
        return None
    lat = sum(point[0] for point in points) / len(points)
    lon = sum(point[1] for point in points) / len(points)
    return round(lat, 6), round(lon, 6)


def resolve_neighborhood(
    restaurant: dict[str, Any], records: list[dict[str, Any]], lookup: Lookup
) -> tuple[float, float] | None:
    neighborhood = restaurant.get("neighborhood")
    if not neighborhood:
        return None
    centroid = neighborhood_centroid(records, neighborhood)
    if centroid:
        return centroid
    candidate = pick_area_candidate(lookup(f"{neighborhood}, {CITY_SUFFIX}"))
    if candidate:
        return candidate["lat"], candidate["lon"]
    return None


def set_coordinates(record: dict[str, Any], lat: float, lon: float, precision: str) -> None:
    record["lat"] = round(float(lat), 6)
    record["lon"] = round(float(lon), 6)
    record["geo_precision"] = precision


def apply_coordinates(records: list[dict[str, Any]], lookup: Lookup) -> int:
    """Fill lat/lon/geo_precision in place. Returns how many restaurants gained coordinates."""
    added = 0
    for record in records:
        if has_coordinates(record):
            continue
        hit = resolve_address(record, lookup)
        if hit:
            set_coordinates(record, *hit, "address")
            added += 1
    # Block pass: also upgrades neighborhood centroids; "address" and "block" results are final.
    for record in records:
        if record.get("geo_precision") in ("address", "block"):
            continue
        hit = resolve_block(record, lookup)
        if hit:
            set_coordinates(record, *hit, "block")
            added += 1
    for record in records:
        if has_coordinates(record):
            continue
        hit = resolve_neighborhood(record, records, lookup)
        if hit:
            set_coordinates(record, *hit, "neighborhood")
            added += 1
    return added


def dump_catalog(records: list[dict[str, Any]]) -> str:
    return json.dumps(records, indent=2, ensure_ascii=False) + "\n"


def write_atomic(path: Path, text: str) -> None:
    tmp = path.parent / (path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def load_cache(path: Path) -> dict[str, list[Candidate]]:
    if not path.is_file():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))


def nominatim_search(query: str) -> list[dict[str, Any]]:
    params = {
        "q": query,
        "format": "json",
        "countrycodes": "br",
        "viewbox": VIEWBOX,
        "bounded": "1",
        "addressdetails": "1",
        "limit": "5",
    }
    request = urllib.request.Request(
        f"{NOMINATIM_URL}?{urllib.parse.urlencode(params)}",
        headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        data = json.loads(response.read().decode("utf-8"))
    if not isinstance(data, list):
        raise ValueError("resposta inesperada do Nominatim")
    return data


class CachedNominatim:
    """Callable lookup: query -> candidates inside the DF, cached on disk and rate limited."""

    def __init__(self, cache_path: Path, search=nominatim_search, clock=time.monotonic, sleep=time.sleep):
        self.cache_path = cache_path
        self.cache = load_cache(cache_path)
        self._search = search
        self._clock = clock
        self._sleep = sleep
        self._last_request: float | None = None
        self.requests = 0

    def __call__(self, query: str) -> list[Candidate]:
        if query not in self.cache:
            raw = self._fetch(query)
            self.requests += 1
            self.cache[query] = filter_candidates(raw)
            write_atomic(self.cache_path, json.dumps(self.cache, ensure_ascii=False, indent=1, sort_keys=True))
        return self.cache[query]

    def _respect_rate_limit(self) -> None:
        if self._last_request is not None:
            wait = MIN_REQUEST_INTERVAL - (self._clock() - self._last_request)
            if wait > 0:
                self._sleep(wait)
        self._last_request = self._clock()

    def _fetch(self, query: str) -> list[dict[str, Any]]:
        for attempt in range(1, MAX_ATTEMPTS + 1):
            self._respect_rate_limit()
            try:
                return self._search(query)
            except urllib.error.HTTPError as exc:
                retryable, reason = exc.code == 429 or exc.code >= 500, f"HTTP {exc.code}"
            except OSError as exc:
                retryable, reason = True, str(exc)
            except ValueError as exc:
                retryable, reason = False, str(exc)
            if not retryable or attempt == MAX_ATTEMPTS:
                raise GeocodeError(f"{query!r}: {reason}")
            self._sleep(2**attempt)
        raise AssertionError("unreachable")


def duplicate_groups(records: list[dict[str, Any]]) -> list[tuple[tuple[float, float], list[str]]]:
    groups: dict[tuple[float, float], list[str]] = defaultdict(list)
    for record in records:
        if has_coordinates(record):
            groups[(record["lat"], record["lon"])].append(record["id"])
    duplicates = [(coords, ids) for coords, ids in groups.items() if len(ids) > 1]
    return sorted(duplicates, key=lambda item: -len(item[1]))


def print_summary(records: list[dict[str, Any]]) -> None:
    print(f"Total: {len(records)}")
    precisions = Counter(
        record.get("geo_precision", "?") if has_coordinates(record) else "sem coordenada"
        for record in records
    )
    for precision, count in sorted(precisions.items()):
        print(f"  {precision}: {count}")
    missing = [record["id"] for record in records if not has_coordinates(record)]
    print(f"Sem coordenada ({len(missing)}): {', '.join(missing) if missing else '-'}")
    duplicates = duplicate_groups(records)
    repeated = sum(len(ids) for _, ids in duplicates)
    print(f"Coordenadas repetidas: {len(duplicates)} grupos, {repeated} restaurantes")
    for (lat, lon), ids in duplicates[:10]:
        print(f"  ({lat}, {lon}) x{len(ids)}: {', '.join(ids)}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Geocode catalog restaurants without lat/lon via Nominatim.")
    parser.add_argument("--catalog", type=Path, default=CATALOG_PATH)
    parser.add_argument("--cache", type=Path, default=CACHE_PATH)
    args = parser.parse_args(argv)

    records = json.loads(args.catalog.read_text(encoding="utf-8"))
    print(f"{len(records)} restaurantes, {sum(not has_coordinates(r) for r in records)} sem coordenada")

    lookup = CachedNominatim(args.cache)
    try:
        added = apply_coordinates(records, lookup)
    except GeocodeError as exc:
        print(f"Falha no Nominatim; catálogo não alterado, cache preservado (rode de novo): {exc}", file=sys.stderr)
        return 2

    if added:
        write_atomic(args.catalog, dump_catalog(records))
    print(f"{added} coordenadas novas; {lookup.requests} requisições ao Nominatim")
    print_summary(records)
    return 0


if __name__ == "__main__":
    sys.exit(main())
