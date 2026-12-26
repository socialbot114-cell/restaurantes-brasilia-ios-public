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


def candidate(lat, lon, cls="amenity", display=""):
    return {"lat": lat, "lon": lon, "osm_class": cls, "osm_type": "restaurant", "display_name": display}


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


if __name__ == "__main__":
    unittest.main()
