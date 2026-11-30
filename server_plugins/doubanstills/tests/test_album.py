import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "plugins.v3" / "doubanstills"))
from album import album_page


def photo(photo_id, host="img3.doubanio.com", owner="douban://douban.com/tv/123"):
    return {
        "id": photo_id,
        "owner_uri": owner,
        "image": {"normal": {"url": f"https://{host}/view/photo/m/{photo_id}.webp?x=1"}},
    }


class AlbumPageTest(unittest.TestCase):
    def test_preserves_signatures_and_uses_upstream_offset(self):
        mobile = photo("2", "qnmob3-sign.doubanio.com")
        rows = [photo("1"), mobile, photo("2"), photo("3", owner="douban://douban.com/tv/999")]
        page = album_page({"photos": rows, "total": 20}, "123", "tv", 8, 4)
        self.assertEqual([p["id"] for p in page["photos"]], ["2", "1"])
        self.assertEqual(page["photos"][0]["large"], mobile["image"]["normal"]["url"])
        self.assertEqual((page["next_start"], page["has_more"]), (12, True))

    def test_only_original_https_image_urls_are_exposed(self):
        rows = [photo("1", h) for h in (
            "example.org", "img3.doubanio.com:443", "a@img3.doubanio.com",
            "evil.example\\@img3.doubanio.com", "bad.doubanio.com.example.org",
        )] + [photo("bad-id"), {"id": "8"}, None]
        page = album_page({"photos": rows, "total": len(rows)}, "123", "tv", 0, 32)
        self.assertEqual(page, {"photos": [], "next_start": len(rows), "has_more": False})

    def test_empty_album_differs_from_upstream_failure(self):
        self.assertFalse(album_page({"photos": [], "total": 100}, "1", "movie", 0, 32)["has_more"])
        with self.assertRaises(ValueError):
            album_page(None, "1", "movie", 0, 32)


if __name__ == "__main__":
    unittest.main()
