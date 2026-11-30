"""严格匹配豆瓣作品，并用 MoviePilot 自带的 TMDB 客户端读取图片。"""

import asyncio
import re
import unicodedata


_SEASON = re.compile(r"(?:\bseason\s*(\d+)|第\s*([零〇一二三四五六七八九十两\d]+)\s*季)\s*$", re.I)
_PHOTO = re.compile(r"/([a-zA-Z0-9_-]{1,128}\.(?:jpg|jpeg|png|webp))")
_EMPTY = {"photos": [], "next_start": 0, "has_more": False}


def _season_number(value):
    if value.isdecimal():
        return int(value)
    digits = {v: str(k) for k, v in enumerate("零一二三四五六七八九")}
    digits.update({"〇": "0", "两": "2"})
    if "十" in value:
        tens, ones = value.split("十", 1)
        if (tens and tens not in digits) or (ones and ones not in digits):
            return None
        return 10 * int(digits.get(tens, "1")) + int(digits.get(ones, "0"))
    return int("".join(digits[ch] for ch in value))


def _normalize(title):
    return "".join(c for c in unicodedata.normalize("NFKC", title or "").casefold() if c.isalnum())


def _subject_identity(detail, kind):
    titles = []
    seasons = set()
    for key in ("title", "original_title"):
        title = str(detail.get(key) or "").strip()
        if kind == "tv":
            match = _SEASON.search(title)
            if match:
                season = _season_number(match.group(1) or match.group(2))
                if season is None:
                    return None
                seasons.add(season)
                title = title[:match.start()].strip()
        if title and title not in titles:
            titles.append(title)
    year = str(detail.get("year") or "")
    if len(seasons) > 1 or not titles or not re.fullmatch(r"[12]\d{3}", year):
        return None
    return titles, year, next(iter(seasons), None)


async def _match(tmdb, kind, identity):
    titles, year, subject_season = identity
    names = {_normalize(title) for title in titles}
    search = tmdb.async_search_movies if kind == "movie" else tmdb.async_search_tvs
    # 分季条目的年份是该季首播年，TMDB 的搜索年份却是整剧首播年。
    query_year = year if subject_season is None else ""
    pages = await asyncio.gather(*(search(title, query_year) for title in titles))
    ids = set()
    for page in pages:
        for hit in page or []:
            if not isinstance(hit, dict):
                continue
            fields = ("title", "original_title") if kind == "movie" else ("name", "original_name")
            if not names.intersection(_normalize(hit.get(k)) for k in fields):
                continue
            date = hit.get("release_date" if kind == "movie" else "first_air_date") or ""
            if subject_season is None and date[:4] != year:
                continue
            identifier = hit.get("id")
            if type(identifier) is int and identifier > 0:
                ids.add(identifier)
    if subject_season is None:
        return (ids.pop(), None) if len(ids) == 1 else (None, None)
    if not 0 < len(ids) <= 8:
        return None, None
    candidates = list(ids)
    details = await asyncio.gather(
        *(tmdb.async_get_tv_season_detail(media_id, subject_season) for media_id in candidates)
    )
    matches = [
        (media_id, detail) for media_id, detail in zip(candidates, details)
        if detail and detail.get("season_number") == subject_season
        and (detail.get("air_date") or "")[:4] == year
    ]
    return matches[0] if len(matches) == 1 else (None, None)


def _image_page(paths, is_season, start, count):
    photos = []
    seen = set()
    for path in paths:
        match = _PHOTO.fullmatch(path or "")
        if not match or path in seen:
            continue
        seen.add(path)
        base = "https://image.tmdb.org/t/p/"
        photos.append({"id": match[1], "thumb": base + ("w300" if is_season else "w780") + path,
                       "large": base + ("original" if is_season else "w1280") + path})
    page = photos[start:start + count]
    next_start = start + len(page)
    return {"photos": page, "next_start": next_start, "has_more": next_start < len(photos)}


async def tmdb_page(tmdb, douban, subject_id, kind, tmdb_id, season, start, count):
    season_detail = None
    if kind == "movie" and season is not None:
        return _EMPTY
    if tmdb_id is None:
        detail_fn = douban.async_movie_detail if kind == "movie" else douban.async_tv_detail
        detail = await detail_fn(subject_id)
        if not isinstance(detail, dict) or str(detail.get("id")) != str(subject_id):
            return _EMPTY
        identity = _subject_identity(detail, kind)
        if identity is None:
            return _EMPTY
        subject_season = identity[2]
        if subject_season is not None:
            if season is not None and season != subject_season:
                return _EMPTY
            season = subject_season
        tmdb_id, season_detail = await _match(tmdb, kind, identity)
        if tmdb_id is None:
            return _EMPTY

    if season is not None:
        season_detail = season_detail or await tmdb.async_get_tv_season_detail(tmdb_id, season)
        if not season_detail or season_detail.get("season_number") != season:
            return _EMPTY
        paths = [episode.get("still_path") for episode in season_detail.get("episodes", [])]
    else:
        get_images = tmdb.async_get_movie_images if kind == "movie" else tmdb.async_get_tv_images
        images = await get_images(tmdb_id)
        backdrops = (images or {}).get("backdrops") or []
        ordered = sorted(backdrops, key=lambda image: bool(image.get("iso_639_1")))
        paths = [image.get("file_path") for image in ordered]
    return _image_page(paths, season is not None, start, count)
