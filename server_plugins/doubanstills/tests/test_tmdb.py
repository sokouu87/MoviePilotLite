import sys
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, Mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "plugins.v3" / "doubanstills"))
from tmdb import tmdb_page


class TmdbAlbumTest(unittest.IsolatedAsyncioTestCase):
    async def test_native_tmdb_id_selects_only_backdrops_and_preserves_page(self):
        tmdb = Mock()
        tmdb.async_get_movie_images = AsyncMock(return_value={
            "posters": [{"file_path": "/poster.jpg"}],
            "logos": [{"file_path": "/logo.jpg"}],
            "backdrops": [
                {"file_path": "/text.jpg", "iso_639_1": "en"}, {"file_path": "/scene.jpg"},
                {"file_path": "//untrusted.example/path"}, {"file_path": "/scene.jpg"},
            ],
        })
        first = await tmdb_page(tmdb, None, None, "movie", 42, None, 0, 1)
        second = await tmdb_page(tmdb, None, None, "movie", 42, None, 1, 1)
        self.assertEqual(first["photos"], [{
            "id": "scene.jpg", "thumb": "https://image.tmdb.org/t/p/w780/scene.jpg",
            "large": "https://image.tmdb.org/t/p/w1280/scene.jpg",
        }])
        self.assertTrue(first["has_more"])
        self.assertEqual(first["next_start"], 1)
        self.assertEqual(second["photos"][0]["id"], "text.jpg")
        self.assertFalse(second["has_more"])

    async def test_distinguishes_two_same_name_tv_series_by_season_air_year(self):
        douban = Mock()
        douban.async_tv_detail = AsyncMock(return_value={
            "id": "12", "title": "万物生灵 第七季", "original_title": "All Creatures Season 7", "year": "2026",
        })
        tmdb = Mock()
        tmdb.async_search_tvs = AsyncMock(return_value=[{"id": 17, "name": "万物生灵"}, {"id": 18, "name": "万物生灵"}])
        def season_result(mid, season):
            return {"season_number": season, "air_date": "1990-04-01" if mid == 17 else "2026-09-17",
                    "episodes": [{"still_path": None}, {"still_path": f"/series{mid}.jpg"}]}
        tmdb.async_get_tv_season_detail = AsyncMock(side_effect=season_result)
        page = await tmdb_page(tmdb, douban, "12", "tv", None, None, 0, 32)
        self.assertEqual([p["id"] for p in page["photos"]], ["series18.jpg"])
        tmdb.async_get_tv_images.assert_not_called()
        conflict = await tmdb_page(tmdb, douban, "12", "tv", None, 2, 0, 32)
        self.assertEqual(conflict["photos"], [])

    async def test_ambiguous_or_wrong_year_stays_empty(self):
        douban = Mock()
        douban.async_movie_detail = AsyncMock(return_value={"id": "1", "title": "春", "year": "2024"})
        tmdb = Mock()
        for ids, year in [([1, 2], "2024"), ([1], "2020")]:
            tmdb.async_search_movies = AsyncMock(return_value=[
                {"id": mid, "title": "春", "release_date": year + "-01-01"} for mid in ids
            ])
            page = await tmdb_page(tmdb, douban, "1", "movie", None, None, 0, 32)
            self.assertEqual(page["photos"], [])
        tmdb.async_get_movie_images.assert_not_called()

    async def test_season_without_stills_never_uses_series_images(self):
        tmdb = Mock()
        tmdb.async_get_tv_season_detail = AsyncMock(return_value={
            "season_number": 5, "episodes": [{"still_path": None}]
        })
        page = await tmdb_page(tmdb, None, None, "tv", 42, 5, 0, 32)
        self.assertEqual(page["photos"], [])
        tmdb.async_get_tv_images.assert_not_called()
