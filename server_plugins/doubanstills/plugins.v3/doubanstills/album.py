"""把豆瓣返回的照片映射成 MPLite 的相册页。"""

import re
from urllib.parse import urlsplit


def _image_url(value):
    if not isinstance(value, dict):
        return None
    url = value.get("url")
    if not isinstance(url, str) or "\\" in url or any(c.isspace() for c in url):
        return None
    try:
        parts = urlsplit(url)
        if (
            parts.scheme == "https"
            and parts.netloc == parts.hostname
            and (parts.hostname or "").endswith(".doubanio.com")
            and parts.path.startswith("/view/photo/")
        ):
            return url
    except ValueError:
        pass
    return None


def album_page(data, subject_id, kind, start, count):
    """翻页位置以豆瓣实际消费的条数为准，避免跳过或重复过滤掉的记录。"""
    if not isinstance(data, dict) or not isinstance(data.get("photos"), list):
        raise ValueError("豆瓣剧照暂不可用")
    rows = data["photos"]
    owner = f"douban://douban.com/{kind}/{subject_id}"
    seen = set()
    photos = []
    for item in rows:
        if not isinstance(item, dict) or item.get("owner_uri") != owner:
            continue
        photo_id = str(item.get("id", ""))
        if not re.fullmatch(r"[1-9][0-9]{0,15}", photo_id) or photo_id in seen:
            continue
        image = item.get("image")
        if not isinstance(image, dict):
            continue
        normal = _image_url(image.get("normal"))
        large = _image_url(image.get("large"))
        thumb = normal or _image_url(image.get("small")) or large
        if thumb:
            photos.append({"id": photo_id, "thumb": thumb, "large": large or thumb})
            seen.add(photo_id)

    # 豆瓣提供的移动 CDN 图更适合原生客户端。保留同组原序及原始签名。
    photos.sort(key=lambda p: not urlsplit(p["thumb"]).hostname.endswith("-sign.doubanio.com"))
    next_start = start + len(rows)
    total = data.get("total")
    more = next_start < total if type(total) is int and total >= 0 else len(rows) >= count
    return {"photos": photos, "next_start": next_start, "has_more": bool(rows) and more}
