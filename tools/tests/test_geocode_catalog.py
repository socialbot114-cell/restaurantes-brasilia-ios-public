import contextlib
import io
import json
import math
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import geocode_catalog as gc
from geocode_catalog import CachedNominatim, GeocodeError

CATALOG_PATH = Path(__file__).resolve().parents[2] / "Resources" / "Catalog" / "catalog.json"


def hit(lat, lon, cls="amenity", state="Distrito Federal", display=""):
    result = {"lat": str(lat), "lon": str(lon), "class": cls, "type": "restaurant", "display_name": display}
    if state is not None:
        result["address"] = {"state": state}
    return result


def candidate(lat, lon, cls="amenity", display="", extent=None):
    return {
        "lat": lat,
        "lon": lon,
        "osm_class": cls,
        "osm_type": "restaurant",
        "display_name": display,
        "extent_km": extent,
    }


class FakeLookup:
    """Stands in for CachedNominatim: maps a query to candidates and records the queries asked."""

    def __init__(self, answers=None):
        self.answers = answers or {}
        self.queries = []

    def __call__(self, query):
        self.queries.append(query)
        return self.answers.get(query, [])


class DfBoxTests(unittest.TestCase):
    def test_accepts_points_inside_the_box(self):
        self.assertTrue(gc.in_df_box(-15.7939, -47.8828))

    def test_accepts_the_box_edges(self):
        self.assertTrue(gc.in_df_box(-16.1, -48.3))
        self.assertTrue(gc.in_df_box(-15.45, -47.3))

    def test_rejects_points_outside_the_box(self):
        self.assertFalse(gc.in_df_box(-23.55, -46.63))  # Sao Paulo
        self.assertFalse(gc.in_df_box(-16.68, -49.26))  # Goiania
        self.assertFalse(gc.in_df_box(-16.2, -47.9))  # just south
        self.assertFalse(gc.in_df_box(-15.9, -47.2))  # just east

    def test_rejects_missing_or_invalid_values(self):
        self.assertFalse(gc.in_df_box(None, -47.8))
        self.assertFalse(gc.in_df_box("abc", -47.8))
        self.assertFalse(gc.in_df_box(math.nan, -47.8))


class CandidateTests(unittest.TestCase):
    def test_parses_nominatim_string_coordinates_and_rounds_to_six_decimals(self):
        result = gc.to_candidate(hit("-15.79391234567", "-47.8828"))

        self.assertEqual(result["lat"], -15.793912)
        self.assertEqual(result["lon"], -47.8828)
        self.assertEqual(result["osm_class"], "amenity")

    def test_drops_hits_outside_the_box(self):
        self.assertIsNone(gc.to_candidate(hit(-23.55, -46.63)))

    def test_drops_hits_from_another_state(self):
        self.assertIsNone(gc.to_candidate(hit(-15.9, -47.9, state="Goiás")))

    def test_keeps_hits_without_state_information_when_inside_the_box(self):
        self.assertIsNotNone(gc.to_candidate(hit(-15.9, -47.9, state=None)))

    def test_drops_hits_without_coordinates(self):
        self.assertIsNone(gc.to_candidate({"class": "amenity"}))


class FallbackChoiceTests(unittest.TestCase):
    def test_name_plus_address_query_is_tried_first(self):
        restaurant = {"name": "313 Drink Bar", "address": "Asa Sul CLS 313 bloco B loja 1", "neighborhood": "Asa Sul"}
        lookup = FakeLookup(
            {
                "313 Drink Bar, Asa Sul CLS 313 bloco B loja 1, Brasília, DF": [
                    candidate(-15.8, -47.9, display="313 Drink Bar, CLS 313, Asa Sul")
                ]
            }
        )

        found = gc.resolve_address(restaurant, lookup)

        self.assertEqual(found, (-15.8, -47.9))
        self.assertEqual(lookup.queries, ["313 Drink Bar, Asa Sul CLS 313 bloco B loja 1, Brasília, DF"])

    def test_falls_back_to_address_only_when_name_query_misses(self):
        restaurant = {"name": "Nome", "address": "CLN 109 Norte", "neighborhood": "Asa Norte"}
        lookup = FakeLookup({"CLN 109 Norte, Brasília, DF": [candidate(-15.77, -47.88, display="CLN 109, Asa Norte")]})

        found = gc.resolve_address(restaurant, lookup)

        self.assertEqual(found, (-15.77, -47.88))
        self.assertEqual(len(lookup.queries), 2)

    def test_area_results_are_not_accepted_as_address(self):
        restaurant = {"name": "Nome", "address": "CLN 109 Norte", "neighborhood": "Asa Norte"}
        lookup = FakeLookup(
            {"CLN 109 Norte, Brasília, DF": [candidate(-15.77, -47.88, cls="place", display="CLN 109, Asa Norte")]}
        )

        self.assertIsNone(gc.resolve_address(restaurant, lookup))

    def test_nearby_block_with_another_number_is_rejected(self):
        restaurant = {"name": "", "address": "CLN 109 Norte", "neighborhood": "Asa Norte"}
        lookup = FakeLookup({"CLN 109 Norte, Brasília, DF": [candidate(-15.75, -47.88, display="CLN 410, Asa Norte")]})

        self.assertIsNone(gc.resolve_address(restaurant, lookup))

    def test_house_number_is_first_standalone_number(self):
        self.assertEqual(gc.house_number("Asa Sul CLS 313 bloco B loja 1"), "313")
        self.assertEqual(gc.house_number("Comércio Local Norte, 105 - BL B 52"), "105")
        self.assertIsNone(gc.house_number("SDN, CNB"))

    def test_no_address_means_no_address_queries(self):
        self.assertEqual(gc.address_queries({"name": "Nome", "address": ""}), [])

    def test_neighborhood_name_geocode_prefers_administrative_area(self):
        candidates = [
            candidate(-15.81, -47.94, cls="amenity", display="Octogonal, bus shelter"),
            candidate(-15.80, -47.92, cls="boundary", display="Sudoeste e Octogonal"),
        ]

        self.assertEqual(gc.pick_area_candidate(candidates)["osm_class"], "boundary")

    def test_neighborhood_centroid_uses_only_address_precision_points(self):
        records = [
            {"neighborhood": "Asa Sul", "lat": -15.80, "lon": -47.90, "geo_precision": "address"},
            {"neighborhood": "Asa Sul", "lat": -15.82, "lon": -47.92, "geo_precision": "address"},
            {"neighborhood": "Asa Sul", "lat": -15.00, "lon": -47.00, "geo_precision": "neighborhood"},
        ]

        self.assertEqual(gc.neighborhood_centroid(records, "Asa Sul"), (-15.81, -47.91))

    def test_neighborhood_centroid_needs_at_least_two_points(self):
        records = [{"neighborhood": "Octogonal", "lat": -15.8, "lon": -47.9, "geo_precision": "address"}]

        self.assertIsNone(gc.neighborhood_centroid(records, "Octogonal"))

    def test_neighborhood_falls_back_to_geocoding_the_neighborhood_name(self):
        restaurant = {"name": "Nome", "address": "", "neighborhood": "Octogonal"}
        records = [restaurant]
        lookup = FakeLookup({"Octogonal, Brasília, DF": [candidate(-15.9, -47.95, cls="place")]})

        found = gc.resolve_neighborhood(restaurant, records, lookup)

        self.assertEqual(found, (-15.9, -47.95))

    def test_neighborhood_without_name_is_skipped_without_lookup(self):
        lookup = FakeLookup()

        self.assertIsNone(gc.resolve_neighborhood({"name": "Nome", "neighborhood": None}, [], lookup))
        self.assertEqual(lookup.queries, [])


class ProcessingTests(unittest.TestCase):
    def test_preserves_field_order_values_and_appends_coordinates(self):
        original = {
            "id": "a",
            "name": "Brasília Bar",
            "neighborhood": "Asa Sul",
            "address": "CLS 307",
            "phone": None,
            "rating": 4.5,
        }
        records = [dict(original)]
        lookup = FakeLookup({"Brasília Bar, CLS 307, Brasília, DF": [candidate(-15.8, -47.9, display="Brasília Bar, CLS 307")]})

        added = gc.apply_coordinates(records, lookup)

        self.assertEqual(added, 1)
        self.assertEqual(list(records[0].keys()), list(original.keys()) + ["lat", "lon", "geo_precision"])
        for key, value in original.items():
            self.assertEqual(records[0][key], value)
        self.assertEqual(records[0]["lat"], -15.8)
        self.assertEqual(records[0]["lon"], -47.9)
        self.assertEqual(records[0]["geo_precision"], "address")

    def test_existing_coordinates_are_kept_and_not_queried(self):
        record = {"id": "a", "name": "X", "address": "Y", "neighborhood": "Asa Sul", "lat": -15.7, "lon": -47.8, "geo_precision": "address"}
        lookup = FakeLookup()

        gc.apply_coordinates([record], lookup)

        self.assertEqual(lookup.queries, [])
        self.assertEqual((record["lat"], record["lon"]), (-15.7, -47.8))

    def test_omits_all_coordinate_fields_when_nothing_is_reliable(self):
        record = {"id": "a", "name": "X", "address": "Y", "neighborhood": None}
        records = [record]

        added = gc.apply_coordinates(records, FakeLookup())

        self.assertEqual(added, 0)
        self.assertNotIn("lat", records[0])
        self.assertNotIn("lon", records[0])
        self.assertNotIn("geo_precision", records[0])

    def test_neighborhood_layer_uses_centroid_of_addresses_resolved_in_same_run(self):
        records = [
            {"id": "a", "name": "A", "address": "QI 1", "neighborhood": "Octogonal"},
            {"id": "b", "name": "B", "address": "QI 2", "neighborhood": "Octogonal"},
            {"id": "c", "name": "C", "address": "", "neighborhood": "Octogonal"},
        ]
        lookup = FakeLookup(
            {
                "A, QI 1, Brasília, DF": [candidate(-15.80, -47.90, display="A, QI 1")],
                "B, QI 2, Brasília, DF": [candidate(-15.82, -47.92, display="B, QI 2")],
            }
        )

        gc.apply_coordinates(records, lookup)

        self.assertEqual(records[2]["geo_precision"], "neighborhood")
        self.assertEqual((records[2]["lat"], records[2]["lon"]), (-15.81, -47.91))

    def test_catalog_writer_reproduces_the_current_file_byte_for_byte(self):
        if not CATALOG_PATH.is_file():
            self.skipTest("catalog not present")
        text = CATALOG_PATH.read_text(encoding="utf-8")

        self.assertEqual(gc.dump_catalog(json.loads(text)), text)


def in_neighborhood(address, neighborhood="Asa Sul"):
    return {"name": "Nome", "address": address, "neighborhood": neighborhood}


class BlockCodeParsingTests(unittest.TestCase):
    def test_parses_commercial_block_in_asa_sul_address(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("Asa Sul CLS 313 bloco B loja 1")), ("CLS", "313"))

    def test_parses_long_commercial_form(self):
        restaurant = in_neighborhood("Asa Norte Comércio Local Norte 403", "Asa Norte")

        self.assertEqual(gc.parse_block_code(restaurant), ("CLN", "403"))

    def test_parses_scln_as_north_commercial_sector(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("SCLN 310", "Asa Norte")), ("CLN", "310"))

    def test_parses_block_followed_by_text(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("CLN 109 Norte", "Asa Norte")), ("CLN", "109"))

    def test_parses_residential_and_w_codes_and_is_case_insensitive(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("SQS 208")), ("SQS", "208"))
        self.assertEqual(gc.parse_block_code(in_neighborhood("CRN 706/707", "Cruzeiro")), ("CRN", "706"))
        self.assertEqual(gc.parse_block_code(in_neighborhood("Asa Sul, cls 313")), ("CLS", "313"))
        self.assertEqual(gc.parse_block_code(in_neighborhood("CLSW 103")), ("CLSW", "103"))

    def test_first_code_in_the_address_wins(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("SQS 312 e CLS 313")), ("SQS", "312"))

    def test_rejects_neighborhoods_outside_plano_piloto(self):
        self.assertIsNone(gc.parse_block_code(in_neighborhood("QS 5 Lote 1", "Águas Claras")))
        self.assertIsNone(gc.parse_block_code(in_neighborhood("CLS 313", "Taguatinga")))

    def test_rejects_addresses_without_a_block_code(self):
        self.assertIsNone(gc.parse_block_code(in_neighborhood("SHIS QI 5 Bloco B loja 1")))
        self.assertIsNone(gc.parse_block_code(in_neighborhood("")))
        self.assertIsNone(gc.parse_block_code({"name": "Nome", "address": "CLS 313", "neighborhood": None}))

    def test_rejects_numbers_longer_than_three_digits(self):
        self.assertIsNone(gc.parse_block_code(in_neighborhood("CLS 3130")))


class BlockQueryTests(unittest.TestCase):
    def test_commercial_sector_queries_itself_then_its_residential_twin(self):
        self.assertEqual(
            gc.block_queries("CLS", "313"),
            ["CLS 313, Brasília, DF", "SQS 313, Brasília, DF"],
        )

    def test_north_sectors_use_sqn_as_residential_twin(self):
        self.assertEqual(gc.block_queries("CLN", "109"), ["CLN 109, Brasília, DF", "SQN 109, Brasília, DF"])
        self.assertEqual(gc.block_queries("EQN", "110"), ["EQN 110, Brasília, DF", "SQN 110, Brasília, DF"])

    def test_residential_sector_has_a_single_query(self):
        self.assertEqual(gc.block_queries("SQS", "208"), ["SQS 208, Brasília, DF"])

    def test_queries_have_no_duplicates(self):
        for code in gc.BLOCK_CODES:
            queries = gc.block_queries(code, "105")
            self.assertEqual(len(queries), len(set(queries)), code)


class BlockCandidateTests(unittest.TestCase):
    def test_picks_the_highway_carrying_the_block_token(self):
        candidates = [
            candidate(-15.8300, -47.9300, cls="highway", display="CLS 3130, SQS 3131, Asa Sul"),
            candidate(-15.8242, -47.9188, cls="highway", display="CLS 313, SQS 312, Asa Sul"),
        ]

        found = gc.pick_block_candidate(candidates, ["CLS 313", "SQS 313"])

        self.assertEqual((found["lat"], found["lon"]), (-15.8242, -47.9188))

    def test_rejects_other_block_numbers_and_sectors(self):
        candidates = [
            candidate(-15.80, -47.90, cls="highway", display="CLS 3130, Asa Sul"),
            candidate(-15.81, -47.91, cls="highway", display="CLS 31, Asa Sul"),
            candidate(-15.82, -47.92, cls="landuse", display="CLN 313, Asa Norte"),
            candidate(-15.83, -47.93, cls="highway", display="XCLS 313, Asa Sul"),
        ]

        self.assertIsNone(gc.pick_block_candidate(candidates, ["CLS 313"]))

    def test_accepts_the_residential_twin_and_any_osm_class(self):
        candidates = [candidate(-15.82, -47.92, cls="place", display="SQS 313, Asa Sul")]

        found = gc.pick_block_candidate(candidates, ["CLS 313", "SQS 313"])

        self.assertEqual(found["osm_class"], "place")

    def test_landuse_hits_are_accepted_when_they_carry_the_token(self):
        candidates = [candidate(-15.77, -47.88, cls="landuse", display="CLN 109/110, Asa Norte")]

        self.assertIsNotNone(gc.pick_block_candidate(candidates, ["CLN 109", "SQN 109"]))


class ResolveBlockTests(unittest.TestCase):
    def test_uses_residential_twin_when_commercial_query_misses(self):
        restaurant = in_neighborhood("Asa Sul CLS 313 bloco B loja 1")
        lookup = FakeLookup({"SQS 313, Brasília, DF": [candidate(-15.82, -47.92, cls="place", display="SQS 313, Asa Sul")]})

        found = gc.resolve_block(restaurant, lookup)

        self.assertEqual(found, (-15.82, -47.92))
        self.assertEqual(lookup.queries, ["CLS 313, Brasília, DF", "SQS 313, Brasília, DF"])

    def test_returns_none_when_no_query_carries_the_token(self):
        restaurant = in_neighborhood("CLS 313")
        lookup = FakeLookup({"CLS 313, Brasília, DF": [candidate(-15.8, -47.9, display="CLS 3130, Asa Sul")]})

        self.assertIsNone(gc.resolve_block(restaurant, lookup))
        self.assertEqual(len(lookup.queries), 2)

    def test_no_lookup_without_a_block_code(self):
        lookup = FakeLookup()

        self.assertIsNone(gc.resolve_block(in_neighborhood("SHIS QI 5"), lookup))
        self.assertEqual(lookup.queries, [])


class BlockLayerTests(unittest.TestCase):
    def test_upgrades_neighborhood_centroid_to_block(self):
        record = {
            "id": "a",
            "name": "A",
            "neighborhood": "Asa Sul",
            "address": "Asa Sul CLS 313 bloco B",
            "lat": -15.81,
            "lon": -47.91,
            "geo_precision": "neighborhood",
        }
        lookup = FakeLookup(
            {"CLS 313, Brasília, DF": [candidate(-15.8242, -47.9188, cls="highway", display="CLS 313, SQS 312, Asa Sul")]}
        )

        added = gc.apply_coordinates([record], lookup)

        self.assertEqual(added, 1)
        self.assertEqual(record["geo_precision"], "block")
        self.assertEqual((record["lat"], record["lon"]), (-15.8242, -47.9188))

    def test_address_records_are_left_untouched_and_not_queried(self):
        record = {
            "id": "a",
            "name": "A",
            "neighborhood": "Asa Sul",
            "address": "Asa Sul CLS 313 bloco B",
            "lat": -15.7939,
            "lon": -47.8828,
            "geo_precision": "address",
        }
        lookup = FakeLookup({"CLS 313, Brasília, DF": [candidate(-15.8242, -47.9188, display="CLS 313, Asa Sul")]})

        added = gc.apply_coordinates([record], lookup)

        self.assertEqual(added, 0)
        self.assertEqual(record["geo_precision"], "address")
        self.assertEqual((record["lat"], record["lon"]), (-15.7939, -47.8828))
        self.assertEqual(lookup.queries, [])

    def test_block_beats_neighborhood_centroid_for_records_without_coordinates(self):
        records = [
            {"id": "a", "name": "A", "neighborhood": "Asa Sul", "address": "QI 1", "lat": -15.80, "lon": -47.90, "geo_precision": "address"},
            {"id": "b", "name": "B", "neighborhood": "Asa Sul", "address": "QI 2", "lat": -15.82, "lon": -47.92, "geo_precision": "address"},
            {"id": "c", "name": "C", "neighborhood": "Asa Sul", "address": "CLS 313 bloco B"},
        ]
        lookup = FakeLookup({"CLS 313, Brasília, DF": [candidate(-15.8242, -47.9188, display="CLS 313, Asa Sul")]})

        added = gc.apply_coordinates(records, lookup)

        self.assertEqual(added, 1)
        self.assertEqual(records[2]["geo_precision"], "block")
        self.assertEqual((records[2]["lat"], records[2]["lon"]), (-15.8242, -47.9188))

    def test_falls_back_to_neighborhood_centroid_only_when_block_fails(self):
        records = [
            {"id": "a", "name": "A", "neighborhood": "Asa Sul", "address": "QI 1", "lat": -15.80, "lon": -47.90, "geo_precision": "address"},
            {"id": "b", "name": "B", "neighborhood": "Asa Sul", "address": "QI 2", "lat": -15.82, "lon": -47.92, "geo_precision": "address"},
            {"id": "c", "name": "C", "neighborhood": "Asa Sul", "address": "CLS 313 bloco B"},
        ]
        lookup = FakeLookup({"CLS 313, Brasília, DF": [candidate(-15.9, -47.95, display="CLS 3130, Asa Sul")]})

        added = gc.apply_coordinates(records, lookup)

        self.assertEqual(added, 1)
        self.assertEqual(records[2]["geo_precision"], "neighborhood")
        self.assertEqual((records[2]["lat"], records[2]["lon"]), (-15.81, -47.91))

    def test_existing_block_is_never_overwritten_by_centroid_or_requeried(self):
        records = [
            {"id": "a", "name": "A", "neighborhood": "Asa Sul", "address": "QI 1", "lat": -15.80, "lon": -47.90, "geo_precision": "address"},
            {"id": "b", "name": "B", "neighborhood": "Asa Sul", "address": "QI 2", "lat": -15.82, "lon": -47.92, "geo_precision": "address"},
            {"id": "c", "name": "C", "neighborhood": "Asa Sul", "address": "CLS 313 bloco B", "lat": -15.8242, "lon": -47.9188, "geo_precision": "block"},
        ]
        lookup = FakeLookup()

        added = gc.apply_coordinates(records, lookup)

        self.assertEqual(added, 0)
        self.assertEqual(records[2]["geo_precision"], "block")
        self.assertEqual((records[2]["lat"], records[2]["lon"]), (-15.8242, -47.9188))
        self.assertEqual(lookup.queries, [])

    def test_summary_counts_block_precision(self):
        records = [
            {"id": "a", "name": "A", "neighborhood": "Asa Sul", "address": "CLS 313", "lat": -15.8242, "lon": -47.9188, "geo_precision": "block"},
        ]
        output = io.StringIO()

        with contextlib.redirect_stdout(output):
            gc.print_summary(records)

        self.assertIn("  block: 1", output.getvalue())


class CacheAndRateLimitTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.cache_path = Path(self._tmp.name) / "cache.json"

    def tearDown(self):
        self._tmp.cleanup()

    def test_repeated_query_is_served_from_cache_across_instances(self):
        calls = []

        def search(query):
            calls.append(query)
            return [hit(-15.8, -47.9)]

        first = CachedNominatim(self.cache_path, search=search, clock=lambda: 0.0, sleep=lambda s: None)
        self.assertEqual(first("Q"), [candidate(-15.8, -47.9)])
        first("Q")
        second = CachedNominatim(self.cache_path, search=search, clock=lambda: 0.0, sleep=lambda s: None)
        second("Q")

        self.assertEqual(calls, ["Q"])
        self.assertEqual(second.requests, 0)

    def test_waits_between_consecutive_requests(self):
        sleeps = []
        lookup = CachedNominatim(
            self.cache_path, search=lambda q: [], clock=lambda: 0.0, sleep=sleeps.append
        )

        lookup("one")
        lookup("two")

        self.assertEqual(sleeps, [1.0])

    def test_retries_rate_limited_response_then_succeeds(self):
        responses = [urllib.error.HTTPError("u", 429, "Too Many", None, None), [hit(-15.8, -47.9)]]
        sleeps = []

        def search(query):
            value = responses.pop(0)
            if isinstance(value, Exception):
                raise value
            return value

        lookup = CachedNominatim(self.cache_path, search=search, clock=lambda: 0.0, sleep=sleeps.append)

        self.assertEqual(lookup("Q"), [candidate(-15.8, -47.9)])
        self.assertIn(2, sleeps)

    def test_unexpected_response_raises_without_caching(self):
        def search(query):
            raise ValueError("resposta inesperada")

        lookup = CachedNominatim(self.cache_path, search=search, clock=lambda: 0.0, sleep=lambda s: None)

        with self.assertRaises(GeocodeError):
            lookup("Q")
        self.assertFalse(self.cache_path.exists())


def bounded_hit(lat, lon, box, cls="amenity", display=""):
    """A raw Nominatim hit with a boundingbox [south, north, west, east]."""
    return {
        "lat": str(lat),
        "lon": str(lon),
        "class": cls,
        "type": "restaurant",
        "display_name": display,
        "address": {"state": "Distrito Federal"},
        "boundingbox": [str(value) for value in box],
    }


class GeometryTests(unittest.TestCase):
    def test_to_candidate_extent_is_the_bounding_box_diagonal_in_km(self):
        result = bounded_hit(-15.8, -47.9, [-15.85, -15.75, -47.95, -47.85])

        expected = math.hypot(0.1 * 111.0, 0.1 * 111.0 * math.cos(math.radians(-15.8)))
        self.assertAlmostEqual(gc.to_candidate(result)["extent_km"], expected, places=6)

    def test_to_candidate_extent_is_none_without_or_with_bad_boundingbox(self):
        self.assertIsNone(gc.to_candidate(hit(-15.8, -47.9))["extent_km"])
        self.assertIsNone(gc.to_candidate(bounded_hit(-15.8, -47.9, [-15.85, -15.75, -47.95]))["extent_km"])
        broken = bounded_hit(-15.8, -47.9, [-15.85, -15.75, -47.95, -47.85])
        broken["boundingbox"] = ["x", "y", "z", "w"]
        self.assertIsNone(gc.to_candidate(broken)["extent_km"])

    def test_haversine_matches_known_distances(self):
        self.assertAlmostEqual(gc.haversine_km(0.0, 0.0, 0.0, 1.0), 111.195, delta=0.01)
        self.assertEqual(gc.haversine_km(-15.8, -47.9, -15.8, -47.9), 0.0)

    def test_reference_point_is_the_mean_of_other_address_and_block_points(self):
        target = {"id": "t", "neighborhood": "Asa Sul", "lat": -15.5, "lon": -47.5, "geo_precision": "neighborhood"}
        records = [
            {"id": "a", "neighborhood": "Asa Sul", "lat": -15.80, "lon": -47.90, "geo_precision": "address"},
            {"id": "b", "neighborhood": "Asa Sul", "lat": -15.82, "lon": -47.92, "geo_precision": "block"},
            {"id": "c", "neighborhood": "Asa Sul", "lat": -15.00, "lon": -47.00, "geo_precision": "neighborhood"},
            {"id": "d", "neighborhood": "Asa Norte", "lat": -15.70, "lon": -47.80, "geo_precision": "address"},
        ]

        lat, lon = gc.reference_point(target, records + [target])

        self.assertAlmostEqual(lat, -15.81)
        self.assertAlmostEqual(lon, -47.91)

    def test_reference_point_falls_back_to_own_point_then_to_none(self):
        target = {"id": "t", "neighborhood": "Asa Sul", "lat": -15.5, "lon": -47.5, "geo_precision": "neighborhood"}
        self.assertEqual(gc.reference_point(target, [target]), (-15.5, -47.5))

        bare = {"id": "n", "neighborhood": "Asa Sul"}
        self.assertIsNone(gc.reference_point(bare, [bare]))

    def test_within_guards_checks_extent_and_distance(self):
        near = candidate(-15.80, -47.90, extent=0.1)
        far = candidate(-15.80, -47.60, extent=0.1)

        self.assertTrue(gc.within_guards(near, 0.15, (-15.80, -47.90)))
        self.assertTrue(gc.within_guards(near, 0.1, None))
        self.assertFalse(gc.within_guards(near, 0.05, None))
        self.assertFalse(gc.within_guards(candidate(-15.80, -47.90), 0.15, None))
        self.assertFalse(gc.within_guards(far, 0.15, (-15.80, -47.90)))


class PoiTests(unittest.TestCase):
    def restaurant(self, **overrides):
        record = {"name": "Alfredo's Pizzaria (Asa Sul)", "address": "CRS 506 Bloco A Loja 67", "neighborhood": "Asa Sul"}
        record.update(overrides)
        return record

    def test_split_name_removes_parentheses_and_keeps_the_first_hint(self):
        self.assertEqual(gc.split_name("Alfredo's Pizzaria (Asa Sul)"), ("Alfredo's Pizzaria", "Asa Sul"))
        self.assertEqual(gc.split_name("Mr. Nutty® (Taguatinga)"), ("Mr. Nutty®", "Taguatinga"))
        self.assertEqual(gc.split_name("Bar Sem Parênteses"), ("Bar Sem Parênteses", ""))

    def test_queries_are_hint_then_neighborhood_then_city_without_duplicates(self):
        self.assertEqual(
            gc.poi_queries(self.restaurant(name="Pecorino (Park Shopping)", neighborhood="Guará")),
            ["Pecorino, Park Shopping, Brasília", "Pecorino, Guará, Brasília", "Pecorino, Brasília"],
        )
        self.assertEqual(
            gc.poi_queries(self.restaurant()),
            ["Alfredo's Pizzaria, Asa Sul, Brasília", "Alfredo's Pizzaria, Brasília"],
        )

    def test_accepts_matching_amenity_within_the_guard(self):
        lookup = FakeLookup(
            {
                "Alfredo's Pizzaria, Asa Sul, Brasília": [
                    candidate(-15.8001, -47.9002, cls="amenity", display="Alfredos Pizzaria, CRS 506, Asa Sul, Brasília", extent=0.05)
                ]
            }
        )

        found = gc.resolve_poi(self.restaurant(), lookup, [])

        self.assertEqual(found, (-15.8001, -47.9002))

    def test_rejects_a_different_name(self):
        lookup = FakeLookup(
            {
                "Alfredo's Pizzaria, Asa Sul, Brasília": [
                    candidate(-15.80, -47.90, display="Outro Lugar, Asa Sul, Brasília", extent=0.05)
                ],
                "Alfredo's Pizzaria, Brasília": [
                    candidate(-15.80, -47.90, display="Outro Lugar, Brasília", extent=0.05)
                ],
            }
        )

        self.assertIsNone(gc.resolve_poi(self.restaurant(), lookup, []))

    def test_rejects_a_large_extent(self):
        lookup = FakeLookup(
            {"Alfredo's Pizzaria, Asa Sul, Brasília": [candidate(-15.80, -47.90, display="Alfredos Pizzaria", extent=0.5)]}
        )

        self.assertIsNone(gc.resolve_poi(self.restaurant(), lookup, []))

    def test_rejects_a_point_far_from_the_neighborhood(self):
        record = self.restaurant(lat=-15.80, lon=-47.90, geo_precision="neighborhood")
        lookup = FakeLookup(
            {"Alfredo's Pizzaria, Asa Sul, Brasília": [candidate(-15.80, -47.60, display="Alfredos Pizzaria", extent=0.05)]}
        )

        self.assertIsNone(gc.resolve_poi(record, lookup, [record]))

    def test_rejects_non_poi_classes(self):
        lookup = FakeLookup(
            {"Alfredo's Pizzaria, Asa Sul, Brasília": [candidate(-15.80, -47.90, cls="highway", display="Alfredos Pizzaria", extent=0.05)]}
        )

        self.assertIsNone(gc.resolve_poi(self.restaurant(), lookup, []))


def poi_found(record, display, lat=-15.80, lon=-47.90, cls="amenity", records=None):
    """resolve_poi with every POI query of the record answering one candidate."""
    answer = [candidate(lat, lon, cls=cls, display=display, extent=0.05)]
    lookup = FakeLookup({query: answer for query in gc.poi_queries(record)})
    return gc.resolve_poi(record, lookup, [] if records is None else records)


class PoiConsistencyTests(unittest.TestCase):
    def test_neighborhood_must_match_as_a_whole_phrase(self):
        record = {"name": "Alfredo's Pizzaria (Asa Sul)", "address": "", "neighborhood": "Asa Sul"}

        self.assertIsNone(poi_found(record, "Alfredos Pizzaria, Asa Norte, Brasília"))
        self.assertEqual(poi_found(record, "Alfredos Pizzaria, Asa Sul, Brasília"), (-15.80, -47.90))

    def test_phrase_match_uses_whole_words(self):
        self.assertTrue(gc.phrase_in("Asa Sul", "Alfredos Pizzaria, Asa Sul, Brasília"))
        self.assertFalse(gc.phrase_in("Asa Sul", "Restaurante Casa Sul, Brasília"))
        self.assertFalse(gc.phrase_in("", "Qualquer coisa, Brasília"))

    def test_same_named_branch_in_another_neighborhood_is_rejected(self):
        cases = [
            ({"name": "Kimura (Águas Claras)", "address": "", "neighborhood": "Águas Claras"}, "Kimura, Vicente Pires, Brasília"),
            ({"name": "Grand Cru", "address": "", "neighborhood": "Lago Sul"}, "Grand Cru, Asa Sul, Brasília"),
        ]
        for record, display in cases:
            with self.subTest(display=display):
                self.assertIsNone(poi_found(record, display))

    def test_neighborhood_match_ignores_accents_and_case(self):
        record = {"name": "Kimura (Águas Claras)", "address": "", "neighborhood": "Águas Claras"}

        self.assertEqual(poi_found(record, "Kimura, AGUAS CLARAS, Brasília"), (-15.80, -47.90))

    def test_hint_place_name_satisfies_the_neighborhood(self):
        record = {"name": "Refinatto (Vicente Pires)", "address": "", "neighborhood": "Taguatinga"}

        self.assertEqual(poi_found(record, "Refinatto, Vicente Pires, Brasília"), (-15.80, -47.90))
        self.assertIsNone(poi_found(record, "Refinatto, Águas Claras, Brasília"))

    def test_hint_words_are_required_even_when_the_neighborhood_matches(self):
        record = {"name": "Refinatto (Vicente Pires)", "address": "", "neighborhood": "Taguatinga"}

        self.assertIsNone(poi_found(record, "Refinatto, Taguatinga, Brasília"))

    def test_hint_word_must_appear_in_the_display_name(self):
        record = {"name": "Living HNK (Píer Sul)", "address": "", "neighborhood": "Lago Sul"}

        self.assertIsNone(poi_found(record, "Living HNK, Lago Sul, Brasília"))
        self.assertEqual(poi_found(record, "Living HNK, Píer Sul, Lago Sul, Brasília"), (-15.80, -47.90))

    def test_shopping_hint_is_rejected_without_the_word_shopping(self):
        record = {"name": "Chicago Prime (Shopping ID)", "address": "", "neighborhood": "Asa Norte"}

        self.assertIsNone(poi_found(record, "Chicago Prime, Asa Norte, Brasília"))
        self.assertEqual(poi_found(record, "Chicago Prime, Shopping ID, Asa Norte, Brasília"), (-15.80, -47.90))

    def test_airport_hint_is_accepted_through_the_terminal_road(self):
        record = {
            "name": "Hot Dog Club (Aeroporto Internacional de Brasília - Portão 10)",
            "address": "Setor de Habitações Individuais Sul",
            "neighborhood": "Lago Sul",
        }

        self.assertEqual(
            poi_found(record, "Hot Dog Club, Estrada Parque Aeroporto, Lago Sul, Brasília"), (-15.80, -47.90)
        )

    def test_block_number_must_appear_as_a_standalone_token(self):
        record = {"name": "Tio Gu Creperia (Asa Sul)", "address": "SHCS 408", "neighborhood": "Asa Sul"}

        self.assertIsNone(poi_found(record, "Tio Gu Creperia, CLS 412/413, Asa Sul, Brasília"))
        self.assertIsNone(poi_found(record, "Tio Gu Creperia, CLS 4080, Asa Sul, Brasília"))
        self.assertEqual(poi_found(record, "Tio Gu Creperia, CLS 408, Asa Sul, Brasília"), (-15.80, -47.90))

    def test_block_number_is_compared_without_leading_zeros(self):
        record = {"name": "Padoca Real (Asa Norte)", "address": "CLN 05", "neighborhood": "Asa Norte"}

        self.assertEqual(poi_found(record, "Padoca Real, CLN 5, Asa Norte, Brasília"), (-15.80, -47.90))
        self.assertIsNone(poi_found(record, "Padoca Real, CLN 105, Asa Norte, Brasília"))

    def test_poi_distance_limit_is_3_km_not_the_general_8_km(self):
        record = {
            "name": "Alfredo's Pizzaria (Asa Sul)",
            "address": "",
            "neighborhood": "Asa Sul",
            "lat": -15.80,
            "lon": -47.90,
            "geo_precision": "neighborhood",
        }

        # About 2.2 km and 5.0 km north of the restaurant's own point.
        self.assertEqual(
            poi_found(record, "Alfredos Pizzaria, Asa Sul, Brasília", lat=-15.78, records=[record]), (-15.78, -47.90)
        )
        self.assertIsNone(poi_found(record, "Alfredos Pizzaria, Asa Sul, Brasília", lat=-15.755, records=[record]))

    def test_within_guards_takes_a_custom_distance_limit(self):
        far = candidate(-15.755, -47.90, extent=0.05)
        reference = (-15.80, -47.90)

        self.assertTrue(gc.within_guards(far, 0.15, reference))
        self.assertFalse(gc.within_guards(far, 0.15, reference, max_reference_km=gc.POI_MAX_REFERENCE_KM))


class LandmarkTests(unittest.TestCase):
    def test_landmark_keys_must_be_whole_words(self):
        self.assertTrue(gc.landmark_applies(("pontao",), {"name": "Pontão Bar", "address": ""}))
        self.assertFalse(gc.landmark_applies(("pontao",), {"name": "Pontaozinho Bar", "address": ""}))

    def test_cnb_is_a_standalone_key_only_in_asa_norte(self):
        keys = ("conjunto nacional", "cnb", "sdn")

        self.assertTrue(gc.landmark_applies(keys, {"name": "Bistrozin", "address": "SDN, CNB", "neighborhood": "Asa Norte"}))
        self.assertFalse(gc.landmark_applies(keys, {"name": "Bistrozin", "address": "CNB 2", "neighborhood": "Asa Sul"}))
        self.assertFalse(gc.landmark_applies(keys, {"name": "Bistrozin", "address": "CNBX 2", "neighborhood": "Asa Norte"}))

    def test_park_shopping_key_queries_the_mall_and_accepts_its_block(self):
        record = {"name": "Pecorino (Park Shopping)", "address": "SMAS Trecho 1", "neighborhood": "Guará"}
        lookup = FakeLookup(
            {"Park Shopping, Brasília": [candidate(-15.79, -47.98, cls="shop", display="Park Shopping", extent=0.4)]}
        )

        self.assertEqual(gc.resolve_landmark(record, lookup, [record]), (-15.79, -47.98))
        self.assertEqual(lookup.queries, ["Park Shopping, Brasília"])

    def test_venancio_uses_its_second_query_and_a_0_6_km_limit(self):
        record = {
            "name": "Confraria do Camarão (Venâncio Shopping)",
            "address": "ST SCS N°8 BLOCO B60 LOJA 85",
            "neighborhood": "Asa Sul",
        }
        lookup = FakeLookup(
            {
                "Venâncio Shopping, Brasília": [candidate(-15.80, -47.92, cls="shop", display="Venâncio", extent=0.7)],
                "Edifício Venâncio 2000, Brasília": [candidate(-15.81, -47.93, cls="building", display="Venâncio 2000", extent=0.4)],
            }
        )

        self.assertEqual(gc.resolve_landmark(record, lookup, [record]), (-15.81, -47.93))
        self.assertEqual(len(lookup.queries), 2)

    def test_airport_allows_four_km(self):
        record = {"name": "Hot Dog Club (Aeroporto Internacional de Brasília - Portão 10)", "address": "Setor X", "neighborhood": "Lago Sul"}
        accepted = FakeLookup({"Aeroporto Internacional de Brasília, Brasília": [candidate(-15.87, -47.92, cls="aeroway", extent=3.5)]})
        rejected = FakeLookup({"Aeroporto Internacional de Brasília, Brasília": [candidate(-15.87, -47.92, cls="aeroway", extent=4.5)]})

        self.assertEqual(gc.resolve_landmark(record, accepted, [record]), (-15.87, -47.92))
        self.assertIsNone(gc.resolve_landmark(record, rejected, [record]))

    def test_no_landmark_means_no_query(self):
        lookup = FakeLookup()

        self.assertIsNone(gc.resolve_landmark({"name": "Padaria", "address": "CLS 313", "neighborhood": "Asa Sul"}, lookup, []))
        self.assertEqual(lookup.queries, [])


class BlockAliasTests(unittest.TestCase):
    def test_each_plano_piloto_alias_gives_its_sector(self):
        cases = [
            ("Asa Sul", "SHCS CL quadra 405 BLOCO D loja 12", ("CLS", "405")),
            ("Asa Sul", "SHCS CLS 313", ("CLS", "313")),
            ("Asa Sul", "SHCS Quadra 206 BL A", ("CLS", "206")),
            ("Asa Sul", "Quadra, SHCS Cls Qd 201", ("CLS", "201")),
            ("Asa Sul", "SHCS 408", ("CLS", "408")),
            ("Asa Norte", "SHCN QD 209 BL D Lojas 05, 09 e 67", ("CLN", "209")),
            ("Asa Norte", "SHCN 110 - Bloco C", ("CLN", "110")),
            ("Asa Norte", "SCL\\N QD 205 bloco C loja 25", ("CLN", "205")),
            ("Asa Norte", "SHCGN 711 bloco E", ("CRN", "711")),
            ("Asa Norte", "SCRN 702/703 BLOCO H", ("CRN", "702")),
            ("Asa Norte", "SHCGN Entrequadra Norte 110/111 BL H", ("EQN", "110")),
            ("Sudoeste", "St. Sudoeste Superquadra Sudoeste 101", ("SQSW", "101")),
            ("Sudoeste", "St. Sudoeste QRSW 2", ("QRSW", "2")),
            ("Sudoeste", "CCSW 5 LOTE 1 Bloco A", ("CCSW", "5")),
            ("Asa Norte", "302 Norte, Bloco D", ("SQN", "302")),
            ("Asa Sul", "305 Sul, Bloco A", ("SQS", "305")),
        ]
        for neighborhood, address, expected in cases:
            with self.subTest(address=address):
                self.assertEqual(gc.parse_block_code(in_neighborhood(address, neighborhood)), expected)

    def test_alias_numbers_must_be_whole(self):
        self.assertIsNone(gc.parse_block_code(in_neighborhood("SHCS 3130")))
        self.assertIsNone(gc.parse_block_code(in_neighborhood("SHCN 1101", "Asa Norte")))

    def test_norte_and_sul_numbers_count_only_at_the_start_of_the_address(self):
        self.assertIsNone(gc.parse_block_code(in_neighborhood("Asa Norte, 302 Norte", "Asa Norte")))

    def test_first_code_wins_across_generic_and_alias_forms(self):
        self.assertEqual(gc.parse_block_code(in_neighborhood("SQS 312 e SHCS 408")), ("SQS", "312"))
        self.assertEqual(gc.parse_block_code(in_neighborhood("SHCS 408 e SQS 312")), ("CLS", "408"))

    def test_alias_block_is_geocoded_with_its_residential_twin(self):
        restaurant = in_neighborhood("SHCS 408")
        lookup = FakeLookup({"SQS 408, Brasília, DF": [candidate(-15.83, -47.92, cls="highway", display="SQS 408, Asa Sul")]})

        self.assertEqual(gc.resolve_block(restaurant, lookup), (-15.83, -47.92))
        self.assertEqual(lookup.queries, ["CLS 408, Brasília, DF", "SQS 408, Brasília, DF"])

    def test_clsw_and_crsw_have_the_sqsw_residential_twin(self):
        self.assertEqual(gc.block_codes("CLSW"), ["CLSW", "SQSW"])
        self.assertEqual(gc.block_codes("CRSW"), ["CRSW", "SQSW"])
        self.assertEqual(gc.block_queries("CRSW", "106"), ["CRSW 106, Brasília, DF", "SQSW 106, Brasília, DF"])
        self.assertEqual(gc.block_queries("QRSW", "2"), ["QRSW 2, Brasília, DF"])


class RegionalTests(unittest.TestCase):
    def test_guara_quadra_is_found_by_code_and_neighborhood(self):
        restaurant = {"name": "Doctor Smash", "address": "Guará II QE 40 RUA 02 LOTE 03", "neighborhood": "Guará"}
        lookup = FakeLookup(
            {"QE 40, Guará, Brasília": [candidate(-15.83, -47.98, cls="highway", display="Quadra QE 40, Guará, Brasília", extent=0.3)]}
        )

        found = gc.resolve_regional(restaurant, lookup, [restaurant])

        self.assertEqual(found, (-15.83, -47.98))
        self.assertEqual(lookup.queries, ["QE 40, Guará, Brasília"])

    def test_guara_second_query_names_guara_ii(self):
        restaurant = {"name": "Doctor Smash", "address": "Guará II QE 40 RUA 02", "neighborhood": "Guará"}
        lookup = FakeLookup(
            {"QE 40 Guará II, Brasília": [candidate(-15.83, -47.98, cls="place", display="QE 40, Guará II", extent=0.2)]}
        )

        self.assertEqual(gc.resolve_regional(restaurant, lookup, [restaurant]), (-15.83, -47.98))
        self.assertEqual(len(lookup.queries), 2)

    def test_guara_rejects_a_display_without_the_neighborhood(self):
        restaurant = {"name": "Doctor Smash", "address": "QE 40", "neighborhood": "Guará"}
        lookup = FakeLookup({"QE 40, Guará, Brasília": [candidate(-15.83, -47.98, display="QE 40, Lago Sul", extent=0.2)]})

        self.assertIsNone(gc.resolve_regional(restaurant, lookup, [restaurant]))

    def test_taguatinga_quadra_also_tries_the_zero_padded_form(self):
        restaurant = {"name": "BAHEA", "address": "QSB 08 Setor B Lote 40", "neighborhood": "Taguatinga Sul"}
        lookup = FakeLookup(
            {"QSB 08, Taguatinga, Brasília": [candidate(-15.84, -48.06, cls="highway", display="QSB 08, Taguatinga", extent=0.2)]}
        )

        found = gc.resolve_regional(restaurant, lookup, [restaurant])

        self.assertEqual(found, (-15.84, -48.06))
        self.assertEqual(lookup.queries, ["QSB 8, Taguatinga, Brasília", "QSB 08, Taguatinga, Brasília"])

    def test_regional_hits_over_0_6_km_are_rejected(self):
        restaurant = {"name": "BAHEA", "address": "QSB 08", "neighborhood": "Taguatinga Sul"}
        lookup = FakeLookup({"QSB 8, Taguatinga, Brasília": [candidate(-15.84, -48.06, display="QSB 8, Taguatinga", extent=0.9)]})

        self.assertIsNone(gc.resolve_regional(restaurant, lookup, [restaurant]))

    def test_neighborhoods_without_a_regional_rule_are_not_queried(self):
        restaurant = {"name": "X", "address": "QS 5 Rua 312", "neighborhood": "Águas Claras"}
        lookup = FakeLookup()

        self.assertIsNone(gc.resolve_regional(restaurant, lookup, [restaurant]))
        self.assertEqual(lookup.queries, [])


class StreetTests(unittest.TestCase):
    def test_street_names_normalize_abbreviations_and_drop_the_house_number(self):
        self.assertEqual(gc.street_names("Av. Pau Brasil, 10 - Loja 17"), ["Avenida Pau Brasil"])
        self.assertEqual(gc.street_names("Rua Alecrim, 15"), ["Rua Alecrim"])
        self.assertEqual(gc.street_names("Av. das Araucárias, 1525"), ["Avenida das Araucárias"])
        self.assertEqual(gc.street_names("Rua Maranhao (Acamp Pacheco Fernandes), 08"), ["Rua Maranhao"])
        self.assertEqual(gc.street_names("Rua 8 CHACARA 230A LOTE 2A"), ["Rua 8"])
        self.assertEqual(gc.street_names("Rua 13 chác 4 Lago Oeste"), ["Rua 13"])

    def test_street_names_also_try_the_phrase_after_a_dash_or_comma(self):
        self.assertEqual(gc.street_names("Praça Condor - R. Alecrim"), ["Praça Condor", "Rua Alecrim"])
        self.assertEqual(gc.street_names("Quadra 107, Alameda dos Eucaliptos, 11"), ["Alameda dos Eucaliptos"])

    def test_addresses_without_a_street_phrase_give_no_names(self):
        self.assertEqual(gc.street_names("CLS 313 bloco B"), [])

    def test_resolve_street_accepts_a_short_street_of_the_neighborhood(self):
        restaurant = {"name": "Filo", "address": "Rua Alecrim, 15", "neighborhood": "Águas Claras"}
        lookup = FakeLookup(
            {"Rua Alecrim, Águas Claras, Brasília": [candidate(-15.82, -48.03, cls="highway", display="Rua Alecrim, Águas Claras, Brasília", extent=0.3)]}
        )

        self.assertEqual(gc.resolve_street(restaurant, lookup, [restaurant]), (-15.82, -48.03))

    def test_resolve_street_rejects_a_3_km_extent(self):
        restaurant = {"name": "Filo", "address": "Rua Alecrim, 15", "neighborhood": "Águas Claras"}
        lookup = FakeLookup(
            {"Rua Alecrim, Águas Claras, Brasília": [candidate(-15.82, -48.03, cls="highway", display="Rua Alecrim, Águas Claras, Brasília", extent=3.0)]}
        )

        self.assertIsNone(gc.resolve_street(restaurant, lookup, [restaurant]))

    def test_resolve_street_needs_the_distinctive_word_and_a_street_class(self):
        restaurant = {"name": "Filo", "address": "Rua Alecrim, 15", "neighborhood": "Águas Claras"}
        wrong_word = FakeLookup(
            {"Rua Alecrim, Águas Claras, Brasília": [candidate(-15.82, -48.03, cls="highway", display="Rua Jatobá, Águas Claras", extent=0.3)]}
        )
        wrong_class = FakeLookup(
            {"Rua Alecrim, Águas Claras, Brasília": [candidate(-15.82, -48.03, cls="amenity", display="Rua Alecrim, Águas Claras", extent=0.3)]}
        )

        self.assertIsNone(gc.resolve_street(restaurant, wrong_word, [restaurant]))
        self.assertIsNone(gc.resolve_street(restaurant, wrong_class, [restaurant]))


class ApplyOrderTests(unittest.TestCase):
    def pecorino(self, **overrides):
        record = {
            "id": "p",
            "name": "Pecorino (Park Shopping)",
            "address": "SMAS Trecho 1",
            "neighborhood": "Guará",
            "lat": -15.80,
            "lon": -47.98,
            "geo_precision": "neighborhood",
        }
        record.update(overrides)
        return record

    def test_poi_upgrades_a_centroid_to_address(self):
        record = self.pecorino()
        lookup = FakeLookup(
            {"Pecorino, Park Shopping, Brasília": [candidate(-15.8005, -47.9803, cls="amenity", display="Pecorino, Park Shopping", extent=0.05)]}
        )

        gc.apply_coordinates([record], lookup)

        self.assertEqual(record["geo_precision"], "address")
        self.assertEqual((record["lat"], record["lon"]), (-15.8005, -47.9803))
        self.assertEqual(lookup.queries, ["Pecorino, Park Shopping, Brasília"])

    def test_landmark_upgrades_a_centroid_to_block(self):
        record = self.pecorino()
        lookup = FakeLookup(
            {"Park Shopping, Brasília": [candidate(-15.79, -47.98, cls="shop", display="Park Shopping, Brasília", extent=0.4)]}
        )

        gc.apply_coordinates([record], lookup)

        self.assertEqual(record["geo_precision"], "block")
        self.assertEqual((record["lat"], record["lon"]), (-15.79, -47.98))

    def test_poi_wins_over_the_landmark_and_the_landmark_is_not_asked(self):
        record = self.pecorino()
        lookup = FakeLookup(
            {
                "Pecorino, Park Shopping, Brasília": [candidate(-15.8005, -47.9803, display="Pecorino, Park Shopping", extent=0.05)],
                "Park Shopping, Brasília": [candidate(-15.79, -47.98, cls="shop", display="Park Shopping", extent=0.4)],
            }
        )

        gc.apply_coordinates([record], lookup)

        self.assertEqual(record["geo_precision"], "address")
        self.assertNotIn("Park Shopping, Brasília", lookup.queries)

    def test_address_and_block_records_are_never_touched_or_queried(self):
        final_address = self.pecorino(id="a", lat=-15.7, lon=-47.9, geo_precision="address")
        final_block = self.pecorino(id="b", lat=-15.6, lon=-47.8, geo_precision="block")
        lookup = FakeLookup(
            {
                "Pecorino, Park Shopping, Brasília": [candidate(-15.0, -47.0, display="Pecorino", extent=0.05)],
                "Park Shopping, Brasília": [candidate(-15.0, -47.0, cls="shop", display="Park Shopping", extent=0.4)],
            }
        )

        added = gc.apply_coordinates([final_address, final_block], lookup)

        self.assertEqual(added, 0)
        self.assertEqual((final_address["lat"], final_address["geo_precision"]), (-15.7, "address"))
        self.assertEqual((final_block["lat"], final_block["geo_precision"]), (-15.6, "block"))
        self.assertEqual(lookup.queries, [])

    def test_record_without_coordinates_gets_poi_address_and_unmatched_ones_get_the_centroid(self):
        address_a = {"id": "a", "name": "A", "neighborhood": "Guará", "address": "QI 1", "lat": -15.80, "lon": -47.98, "geo_precision": "address"}
        address_b = {"id": "b", "name": "B", "neighborhood": "Guará", "address": "QI 2", "lat": -15.82, "lon": -47.96, "geo_precision": "address"}
        poi_record = {"id": "c", "name": "Pecorino (Park Shopping)", "neighborhood": "Guará", "address": ""}
        unmatched = {"id": "d", "name": "Sem Par", "neighborhood": "Guará", "address": ""}
        lookup = FakeLookup(
            {"Pecorino, Park Shopping, Brasília": [candidate(-15.81, -47.97, display="Pecorino, Park Shopping", extent=0.05)]}
        )

        gc.apply_coordinates([address_a, address_b, poi_record, unmatched], lookup)

        self.assertEqual(poi_record["geo_precision"], "address")
        self.assertEqual(unmatched["geo_precision"], "neighborhood")
        self.assertEqual((unmatched["lat"], unmatched["lon"]), (-15.81, -47.97))


class CacheRefreshTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.cache_path = Path(self._tmp.name) / "cache.json"

    def tearDown(self):
        self._tmp.cleanup()

    def test_answers_cached_before_extent_km_are_fetched_again(self):
        old = {"Q": [{"lat": -15.8, "lon": -47.9, "osm_class": "amenity", "osm_type": "restaurant", "display_name": "Q"}]}
        self.cache_path.write_text(json.dumps(old), encoding="utf-8")
        calls = []

        def search(query):
            calls.append(query)
            return [bounded_hit(-15.8, -47.9, [-15.81, -15.79, -47.91, -47.89], display="Q")]

        lookup = CachedNominatim(self.cache_path, search=search, clock=lambda: 0.0, sleep=lambda s: None)

        result = lookup("Q")

        self.assertEqual(calls, ["Q"])
        self.assertIsNotNone(result[0]["extent_km"])

    def test_current_answers_are_served_from_cache(self):
        current = {"Q": [candidate(-15.8, -47.9, extent=0.1)]}
        self.cache_path.write_text(json.dumps(current), encoding="utf-8")
        calls = []
        lookup = CachedNominatim(self.cache_path, search=lambda q: calls.append(q) or [], clock=lambda: 0.0, sleep=lambda s: None)

        lookup("Q")

        self.assertEqual(calls, [])


if __name__ == "__main__":
    unittest.main()
