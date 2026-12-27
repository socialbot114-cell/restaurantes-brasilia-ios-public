#!/usr/bin/env python3
"""Geocode catalog restaurants that have no coordinates, using Nominatim (OpenStreetMap).

Layers, tried in order. A record keeps the first precision it earns; "address" and "block"
results are final and are never downgraded or overwritten by a later layer:
  1. geo_precision "address" (restaurants without lat/lon): "<name>, <address>, Brasília, DF",
     then "<address>, Brasília, DF".
  2. geo_precision "address" via POI: the restaurant itself, found by its name in its neighborhood
     ("Alfredo's Pizzaria (Asa Sul)"), and only when the hit also agrees with the restaurant's
     parenthetical hint and block number. See resolve_poi and poi_accepts.
  3. geo_precision "block" via landmark: well-known venues named in the name or address
     ("Park Shopping", "Aeroporto", "Venâncio", ...). See LANDMARKS and resolve_landmark.
  4. geo_precision "block" (~150 m): restaurants in a Plano Piloto neighborhood whose address
     carries a Brasília block code ("CLS 313", "SCLN 310", "SHCGN 711", "Superquadra Sudoeste 101",
     ...). The code is geocoded as "CLS 313, Brasília, DF" and, for commercial sectors, as the
     residential twin "SQS 313, Brasília, DF". A hit counts only when its display name carries
     the same code and number as a standalone token. See parse_block_code.
  5. geo_precision "block" via regional quadras (Guará "QE 40", Taguatinga "QSB 08") and via
     street names ("Rua Alecrim", "Praça Condor"). See resolve_regional and resolve_street.
  6. geo_precision "neighborhood" (restaurants still without lat/lon): centroid of the "address"
     restaurants in the same neighborhood (needs at least 2 of them), else a geocode of
     "<neighborhood>, Brasília, DF".
Restaurants without a reliable result keep no lat/lon/geo_precision.

Every result must lie inside the Federal District box and, when Nominatim reports a state, inside
"Distrito Federal". The new layers (2, 3 and 5) also check the candidate's size: its bounding box
diagonal must fit the layer's maximum extent, and it must lie within MAX_REFERENCE_KM (POI_MAX_REFERENCE_KM
for layer 2) of where the restaurant's neighborhood is known to be (see reference_point and within_guards).
Results are cached in tools/.geocode_cache.json, so reruns reuse answers and an interrupted run can
be resumed. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
import time
import unicodedata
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
# Precisions that later layers never overwrite.
FINAL_PRECISIONS = ("address", "block")
KM_PER_DEGREE = 111.0
EARTH_RADIUS_KM = 6371.0088
# New layers: a candidate must lie this close to the neighborhood's known points.
MAX_REFERENCE_KM = 8.0
# The POI layer is stricter: a same-named place farther than this is most likely another branch.
POI_MAX_REFERENCE_KM = 3.0
# Only these neighborhoods use the Plano Piloto block codes; elsewhere "CLS", "QS", ... are ambiguous.
PLANO_PILOTO_NEIGHBORHOODS = {"Asa Sul", "Asa Norte", "Sudoeste", "Noroeste", "Octogonal", "Cruzeiro"}
# Longer codes come first so that alternation prefers "CLSW" over "CLS".
BLOCK_CODES = ("SCLN", "SCLS", "CLSW", "CRSW", "SQSW", "SQNW", "CRNW", "CLS", "CLN", "SQS", "SQN", "CRS", "CRN", "EQS", "EQN")
BLOCK_ALIASES = {"SCLN": "CLN", "SCLS": "CLS"}
# Residential sector with the same block numbers, tried after the commercial sector.
RESIDENTIAL_TWIN = {
    "CLS": "SQS",
    "CRS": "SQS",
    "EQS": "SQS",
    "CLN": "SQN",
    "CRN": "SQN",
    "EQN": "SQN",
    "CLSW": "SQSW",
    "CRSW": "SQSW",
}
BLOCK_PATTERN = re.compile(
    r"(?<![A-Za-z0-9])"
    r"(?:Com[ée]rcio\s+Local\s+(?P<side>Norte|Sul)|(?P<code>" + "|".join(BLOCK_CODES) + r"))"
    r"[\s.\-]*(?P<number>\d{1,3})(?!\d)",
    re.IGNORECASE,
)


def _block_alias(template: str, sector: str) -> tuple[re.Pattern[str], str]:
    """Plano Piloto spellings of a block code; the number must be a whole number, not a prefix."""
    pattern = re.compile(r"(?<![A-Za-z0-9])" + template + r"(?!\d)", re.IGNORECASE)
    return pattern, sector


# (pattern with a "number" group, sector code). Searched alongside BLOCK_PATTERN; first code wins.
BLOCK_ALIAS_PATTERNS: list[tuple[re.Pattern[str], str]] = [
    _block_alias(r"SHCS\s+CLS?\s+(?:quadra\s+|qd\s+)?(?P<number>\d{3})", "CLS"),
    _block_alias(r"SHCS\s+Quadra\s+(?P<number>\d{3})", "CLS"),
    _block_alias(r"SHCS\s+(?P<number>\d{3})", "CLS"),
    _block_alias(r"SHCN\s+(?:QD\s+)?(?P<number>\d{3})", "CLN"),
    _block_alias(r"SCL\\N\s+QD\s+(?P<number>\d{3})", "CLN"),
    _block_alias(r"SHCGN\s+(?P<number>\d{3})", "CRN"),
    _block_alias(r"SCRN\s+(?P<number>\d{3})", "CRN"),
    _block_alias(r"SHCGN\s+Entrequadra\s+Norte\s+(?P<number>\d{3})", "EQN"),
    _block_alias(r"Superquadra\s+Sudoeste\s+(?P<number>\d{2,3})", "SQSW"),
    _block_alias(r"QRSW\s*(?P<number>\d+)", "QRSW"),
    _block_alias(r"CCSW\s*(?P<number>\d+)", "CCSW"),
    # "302 Norte, Bloco D" / "305 Sul": only when the address starts with the superquadra number.
    _block_alias(r"^(?P<number>\d{3})\s+Norte\b", "SQN"),
    _block_alias(r"^(?P<number>\d{3})\s+Sul\b", "SQS"),
]

# Regional quadras outside the Plano Piloto: (neighborhoods, code pattern, query templates).
REGIONAL_RULES: list[tuple[frozenset[str], re.Pattern[str], tuple[str, ...]]] = [
    (
        frozenset({"Guará"}),
        re.compile(r"\b(?P<code>Q[EI])\s*(?P<number>\d{1,2})\b", re.IGNORECASE),
        ("{code} {number}, Guará, Brasília", "{code} {number} Guará II, Brasília"),
    ),
    (
        frozenset({"Taguatinga", "Taguatinga Sul"}),
        re.compile(r"\b(?P<code>QS[A-E]|CN[A-C])\s*0*(?P<number>\d{1,2})\b", re.IGNORECASE),
        ("{code} {number}, Taguatinga, Brasília",),
    ),
]
REGIONAL_MAX_EXTENT_KM = 0.6

# Street phrase at the start of an address: "Rua Alecrim, 15", "Av. Pau Brasil, 10", "Praça Condor - R. Alecrim".
STREET_PATTERN = re.compile(
    r"^(?P<prefix>Av\.?|Avenida|Rua|R\.|Alameda|Pra[çc]a)\s+(?P<rest>[^,\-–(]+?)"
    r"(?=\s*(?:,|-|–|\(|$|\d{1,4}\s*$))",
    re.IGNORECASE,
)
STREET_SEPARATOR = re.compile(r",|\s+[-–]\s+")
# Words that start the lot/block/shop part of an address, not the street name (normalized forms).
STREET_STOP_WORDS = frozenset({"chacara", "chac", "lote", "lt", "loja", "lj", "bloco", "bl", "conjunto", "conj", "sala", "sl"})
STREET_CLASSES = frozenset({"highway", "place", "leisure"})
STREET_MAX_EXTENT_KM = 0.6

POI_CLASSES = frozenset({"amenity", "shop", "tourism", "leisure"})
POI_MAX_EXTENT_KM = 0.15
NAME_STOPWORDS = frozenset(
    {"restaurante", "bar", "cafe", "cafeteria", "pizzaria", "e", "de", "do", "da", "dos", "das", "the", "gastronomia"}
)
PARENTHESES = re.compile(r"\(([^()]*)\)")
# Hint words that cannot tell two branches apart: neighborhood words and generic place words.
HINT_GENERIC_WORDS = frozenset({"sul", "norte", "asa", "lago", "brasilia", "distrito", "federal", "presencial", "retirada"})
HINT_STOPWORDS = NAME_STOPWORDS | frozenset({"com", "nos", "nas", "por", "para", "uma", "and", "of"})

# (keys, queries, max extent km). A landmark applies when a key is a whole word of the normalized
# name + address. Keys that are ambiguous outside one neighborhood are listed in LANDMARK_KEY_NEIGHBORHOODS.
LANDMARKS: list[tuple[tuple[str, ...], tuple[str, ...], float]] = [
    (("park shopping", "smas trecho 1"), ("Park Shopping, Brasília",), 0.8),
    (("botanic mall",), ("Botanic Mall, Jardim Botânico, Brasília",), 0.8),
    (("alameda shopping",), ("Alameda Shopping, Taguatinga, Brasília",), 0.8),
    (("terraco shopping",), ("Terraço Shopping, Brasília",), 0.8),
    (("deck norte",), ("Deck Norte Shopping, Brasília", "Shopping Deck Norte, Lago Norte"), 0.8),
    (
        ("venancio", "b60", "scs quadra 8", "scs q 6 quadra 8"),
        ("Venâncio Shopping, Brasília", "Edifício Venâncio 2000, Brasília"),
        0.6,
    ),
    (("conjunto nacional", "cnb", "sdn"), ("Conjunto Nacional, Brasília",), 0.8),
    (("aeroporto",), ("Aeroporto Internacional de Brasília, Brasília",), 4.0),
    (("pier 21", "pier sul", "pier norte"), ("Pier 21, Brasília",), 0.8),
    (("manhattan shopping",), ("Manhattan Shopping, Brasília",), 0.8),
    (("shopping id", "id shopping"), ("ID Shopping, Brasília",), 0.8),
    (("golden tulip",), ("Golden Tulip Brasília Alvorada, Brasília",), 0.6),
    (("pontao",), ("Pontão do Lago Sul, Brasília",), 0.8),
]
# "cnb" is only the Conjunto Nacional abbreviation in Asa Norte.
LANDMARK_KEY_NEIGHBORHOODS: dict[str, frozenset[str]] = {"cnb": frozenset({"Asa Norte"})}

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


def bounding_extent_km(bounding_box: Any, lat: float) -> float | None:
    """Diagonal in km of Nominatim's boundingbox [south, north, west, east] (strings); None if unusable."""
    try:
        south, north, west, east = (float(value) for value in bounding_box)
    except (TypeError, ValueError):
        return None
    if not all(math.isfinite(value) for value in (south, north, west, east)):
        return None
    height_km = (north - south) * KM_PER_DEGREE
    width_km = (east - west) * KM_PER_DEGREE * math.cos(math.radians(lat))
    return math.hypot(height_km, width_km)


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
        "extent_km": bounding_extent_km(result.get("boundingbox"), lat),
    }


def filter_candidates(results: Iterable[dict[str, Any]]) -> list[Candidate]:
    return [candidate for candidate in map(to_candidate, results) if candidate is not None]


def normalize_text(text: str) -> str:
    """Lowercase, without accents, as single-space separated [a-z0-9] words."""
    decomposed = unicodedata.normalize("NFKD", text)
    plain = "".join(char for char in decomposed if not unicodedata.combining(char))
    return " ".join(re.findall(r"[a-z0-9]+", plain.lower()))


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    lat1_rad, lat2_rad = math.radians(lat1), math.radians(lat2)
    delta_lat = lat2_rad - lat1_rad
    delta_lon = math.radians(lon2 - lon1)
    a = math.sin(delta_lat / 2) ** 2 + math.cos(lat1_rad) * math.cos(lat2_rad) * math.sin(delta_lon / 2) ** 2
    return 2 * EARTH_RADIUS_KM * math.asin(math.sqrt(a))


def reference_point(record: dict[str, Any], records: list[dict[str, Any]]) -> tuple[float, float] | None:
    """Where the record's neighborhood is known to be: the mean of the other address/block points of the
    same neighborhood, else the record's own current point (its centroid), else None."""
    neighborhood = record.get("neighborhood")
    if neighborhood:
        points = [
            (other["lat"], other["lon"])
            for other in records
            if other is not record
            and other.get("neighborhood") == neighborhood
            and other.get("geo_precision") in FINAL_PRECISIONS
            and has_coordinates(other)
        ]
        if points:
            lat = sum(point[0] for point in points) / len(points)
            lon = sum(point[1] for point in points) / len(points)
            return lat, lon
    if has_coordinates(record):
        return record["lat"], record["lon"]
    return None


def within_guards(
    candidate: Candidate,
    max_extent_km: float,
    reference: tuple[float, float] | None,
    max_reference_km: float = MAX_REFERENCE_KM,
) -> bool:
    """Size and distance guard for the new layers: a small candidate close to the reference point."""
    extent = candidate.get("extent_km")
    if extent is None or extent > max_extent_km:
        return False
    if reference is None:
        return True
    return haversine_km(candidate["lat"], candidate["lon"], reference[0], reference[1]) <= max_reference_km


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


def split_name(name: str) -> tuple[str, str]:
    """Base name and first parenthetical hint: ("Alfredo's Pizzaria", "Asa Sul") for "Alfredo's Pizzaria (Asa Sul)"."""
    hints = [hint.strip() for hint in PARENTHESES.findall(name) if hint.strip()]
    base = " ".join(PARENTHESES.sub(" ", name).split())
    return base, (hints[0] if hints else "")


def poi_queries(record: dict[str, Any]) -> list[str]:
    base, hint = split_name(record.get("name") or "")
    if not base:
        return []
    queries = []
    if hint:
        queries.append(f"{base}, {hint}, Brasília")
    if record.get("neighborhood"):
        queries.append(f"{base}, {record['neighborhood']}, Brasília")
    queries.append(f"{base}, Brasília")
    return list(dict.fromkeys(queries))


def name_tokens(text: str) -> list[str]:
    cleaned = re.sub(r"['’`]", "", text)
    return [token for token in normalize_text(cleaned).split() if token not in NAME_STOPWORDS]


def name_matches(base: str, display_name: str) -> bool:
    """The first comma-separated part of the display name carries at least 60% of the base name's tokens."""
    wanted = name_tokens(base)
    if not wanted:
        return False
    found = set(name_tokens(display_name.split(",")[0]))
    matched = sum(1 for token in wanted if token in found)
    return matched >= 1 and matched * 5 >= len(wanted) * 3


def phrase_in(phrase: str, text: str) -> bool:
    """The normalized phrase occurs in the normalized text as whole words: 'asa sul' is not in 'asa norte'."""
    wanted = normalize_text(phrase)
    return bool(wanted) and f" {wanted} " in f" {normalize_text(text)} "


def poi_place_matches(record: dict[str, Any], hint: str, display: str) -> bool:
    """The display names the restaurant's neighborhood, or its parenthetical hint (e.g. 'Vicente Pires')."""
    return phrase_in(record.get("neighborhood") or "", display) or phrase_in(hint, display)


def poi_hint_words(hint: str, neighborhood: str) -> list[str]:
    """Distinctive words of a hint that names a place other than the neighborhood ('pier' for 'Píer Sul')."""
    if not hint or normalize_text(hint) == normalize_text(neighborhood):
        return []
    return [
        word
        for word in normalize_text(hint).split()
        if len(word) >= 3 and word not in HINT_STOPWORDS and word not in HINT_GENERIC_WORDS
    ]


def poi_hint_matches(record: dict[str, Any], hint: str, display: str) -> bool:
    """At least one distinctive hint word appears as a whole word in the display name."""
    words = poi_hint_words(hint, record.get("neighborhood") or "")
    if not words:
        return True
    display_words = set(normalize_text(display).split())
    return any(word in display_words for word in words)


def block_number_matches(record: dict[str, Any], display: str) -> bool:
    """A Plano Piloto address with a block code needs that number as a standalone token in the display name."""
    parsed = parse_block_code(record)
    if parsed is None:
        return True
    number = int(parsed[1])
    return re.search(rf"(?<![0-9])0*{number}(?![0-9])", display) is not None


def poi_accepts(record: dict[str, Any], candidate: Candidate, reference: tuple[float, float] | None) -> bool:
    """One POI-layer hit: POI class, matching name, the same neighborhood and hint, the same block number,
    and a small extent within POI_MAX_REFERENCE_KM of the neighborhood."""
    base, hint = split_name(record.get("name") or "")
    display = candidate.get("display_name", "")
    return (
        candidate.get("osm_class") in POI_CLASSES
        and name_matches(base, display)
        and poi_place_matches(record, hint, display)
        and poi_hint_matches(record, hint, display)
        and block_number_matches(record, display)
        and within_guards(candidate, POI_MAX_EXTENT_KM, reference, max_reference_km=POI_MAX_REFERENCE_KM)
    )


def resolve_poi(
    record: dict[str, Any], lookup: Lookup, records: list[dict[str, Any]]
) -> tuple[float, float] | None:
    """The restaurant's own point, found by its name: the first hit that passes poi_accepts."""
    reference = reference_point(record, records)
    for query in poi_queries(record):
        for candidate in lookup(query):
            if poi_accepts(record, candidate, reference):
                return candidate["lat"], candidate["lon"]
    return None


def landmark_applies(keys: tuple[str, ...], record: dict[str, Any]) -> bool:
    text = normalize_text(f"{record.get('name') or ''} {record.get('address') or ''}")
    padded = f" {text} "
    for key in keys:
        normalized = normalize_text(key)
        allowed = LANDMARK_KEY_NEIGHBORHOODS.get(normalized)
        if allowed is not None and record.get("neighborhood") not in allowed:
            continue
        if f" {normalized} " in padded:
            return True
    return False


def resolve_landmark(
    record: dict[str, Any], lookup: Lookup, records: list[dict[str, Any]]
) -> tuple[float, float] | None:
    reference = reference_point(record, records)
    for keys, queries, max_extent_km in LANDMARKS:
        if not landmark_applies(keys, record):
            continue
        for query in queries:
            for candidate in lookup(query):
                if within_guards(candidate, max_extent_km, reference):
                    return candidate["lat"], candidate["lon"]
    return None


def parse_block_code(restaurant: dict[str, Any]) -> tuple[str, str] | None:
    """First Brasília block code in a Plano Piloto address, e.g. ('CLS', '313') for 'Asa Sul CLS 313 bloco B'."""
    if restaurant.get("neighborhood") not in PLANO_PILOTO_NEIGHBORHOODS:
        return None
    address = restaurant.get("address") or ""
    hits: list[tuple[int, str, str]] = []
    match = BLOCK_PATTERN.search(address)
    if match:
        if match.group("code"):
            code = match.group("code").upper()
            code = BLOCK_ALIASES.get(code, code)
        else:
            code = "CLN" if match.group("side").lower() == "norte" else "CLS"
        hits.append((match.start(), code, match.group("number")))
    for pattern, sector in BLOCK_ALIAS_PATTERNS:
        alias = pattern.search(address)
        if alias:
            hits.append((alias.start(), sector, alias.group("number")))
    if not hits:
        return None
    _, code, number = min(hits, key=lambda hit: hit[0])
    return code, number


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


def regional_numbers(number: str) -> list[str]:
    """The quadra number as written and zero-padded: '8' -> ['8', '08'], '40' -> ['40']."""
    return list(dict.fromkeys([str(int(number)), f"{int(number):02d}"]))


def regional_token_pattern(code: str, numbers: list[str]) -> re.Pattern[str]:
    alternatives = "|".join(re.escape(number) for number in numbers)
    return re.compile(rf"(?<![A-Za-z0-9]){re.escape(code)}\s*(?:{alternatives})(?!\d)", re.IGNORECASE)


def resolve_regional(
    record: dict[str, Any], lookup: Lookup, records: list[dict[str, Any]]
) -> tuple[float, float] | None:
    """Guará "QE 40" and Taguatinga "QSB 08": the display name must carry the quadra and the neighborhood."""
    neighborhood = record.get("neighborhood") or ""
    rules = [rule for rule in REGIONAL_RULES if neighborhood in rule[0]]
    if not rules:
        return None
    district_word = normalize_text(neighborhood).split()[0]
    address = record.get("address") or ""
    reference = reference_point(record, records)
    for _, pattern, templates in rules:
        for match in pattern.finditer(address):
            code = match.group("code").upper()
            numbers = regional_numbers(match.group("number"))
            token = regional_token_pattern(code, numbers)
            for template in templates:
                for number in numbers:
                    for candidate in lookup(template.format(code=code, number=number)):
                        display = candidate.get("display_name", "")
                        if not token.search(display) or district_word not in normalize_text(display).split():
                            continue
                        if within_guards(candidate, REGIONAL_MAX_EXTENT_KM, reference):
                            return candidate["lat"], candidate["lon"]
    return None


def normalize_street(prefix: str, rest: str) -> str:
    """'Av. Pau Brasil' -> 'Avenida Pau Brasil'; 'R. Alecrim' -> 'Rua Alecrim'; a trailing house number is dropped."""
    kind = {"av": "Avenida", "avenida": "Avenida", "r": "Rua", "rua": "Rua", "alameda": "Alameda"}.get(
        normalize_text(prefix), "Praça"
    )
    # Stop at the first lot, block or chácara marker: "Rua 8 CHACARA 230A LOTE 2A" -> "Rua 8".
    kept: list[str] = []
    for word in rest.split():
        if normalize_text(word) in STREET_STOP_WORDS:
            break
        kept.append(word)
    phrase = re.sub(r"\s+\d{1,4}$", "", " ".join(kept))
    return f"{kind} {phrase}" if phrase else ""


def street_names(address: str) -> list[str]:
    """Street phrases of an address: the leading one first, then the ones after a comma or dash."""
    texts = [address.strip()] + [part.strip() for part in STREET_SEPARATOR.split(address)]
    names: list[str] = []
    for text in texts:
        match = STREET_PATTERN.match(text)
        if not match:
            continue
        name = normalize_street(match.group("prefix"), match.group("rest"))
        if name and name not in names:
            names.append(name)
    return names


def resolve_street(
    record: dict[str, Any], lookup: Lookup, records: list[dict[str, Any]]
) -> tuple[float, float] | None:
    """A short street or square of the neighborhood; the display name must carry the street's last word."""
    neighborhood = record.get("neighborhood")
    if not neighborhood:
        return None
    reference = reference_point(record, records)
    for street in street_names(record.get("address") or ""):
        distinctive = normalize_text(street).split()[-1]
        for candidate in lookup(f"{street}, {neighborhood}, Brasília"):
            if candidate.get("osm_class") not in STREET_CLASSES:
                continue
            if distinctive not in normalize_text(candidate.get("display_name", "")).split():
                continue
            if within_guards(candidate, STREET_MAX_EXTENT_KM, reference):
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


def upgrade_pass(
    records: list[dict[str, Any]],
    precision: str,
    find: Callable[[dict[str, Any]], tuple[float, float] | None],
) -> int:
    """Give `precision` coordinates to every record not yet final. Returns how many gained them."""
    added = 0
    for record in records:
        if record.get("geo_precision") in FINAL_PRECISIONS:
            continue
        hit = find(record)
        if hit:
            set_coordinates(record, *hit, precision)
            added += 1
    return added


def apply_coordinates(records: list[dict[str, Any]], lookup: Lookup) -> int:
    """Fill lat/lon/geo_precision in place. Returns how many restaurants gained coordinates.

    Passes run in order; each one only touches records that are not final ("address"/"block") yet,
    so a later pass never overwrites an earlier result.
    """
    added = 0
    for record in records:
        if has_coordinates(record):
            continue
        hit = resolve_address(record, lookup)
        if hit:
            set_coordinates(record, *hit, "address")
            added += 1
    added += upgrade_pass(records, "address", lambda record: resolve_poi(record, lookup, records))
    added += upgrade_pass(records, "block", lambda record: resolve_landmark(record, lookup, records))
    added += upgrade_pass(records, "block", lambda record: resolve_block(record, lookup))
    added += upgrade_pass(
        records,
        "block",
        lambda record: resolve_regional(record, lookup, records) or resolve_street(record, lookup, records),
    )
    # Neighborhood centroids come last and only fill records that still have no coordinates.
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
        if not self._is_current(query):
            raw = self._fetch(query)
            self.requests += 1
            self.cache[query] = filter_candidates(raw)
            write_atomic(self.cache_path, json.dumps(self.cache, ensure_ascii=False, indent=1, sort_keys=True))
        return self.cache[query]

    def _is_current(self, query: str) -> bool:
        """Answers cached before candidates carried extent_km are fetched again, or the size guard rejects them."""
        if query not in self.cache:
            return False
        return all("extent_km" in candidate for candidate in self.cache[query])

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
