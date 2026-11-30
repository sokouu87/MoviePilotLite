"""通过 MoviePilot 已安装的豆瓣客户端读取剧照。"""

import asyncio
from typing import Annotated, Literal

from fastapi import HTTPException, Query

from app.modules.douban.apiv2 import DoubanApi
from app.modules.themoviedb.tmdbapi import TmdbApi
from app.sdk.plugin import _PluginBase

from .album import album_page
from .tmdb import tmdb_page


class DoubanStills(_PluginBase):
    plugin_name = "豆瓣剧照"
    plugin_desc = "在 MPLite 详情页浏览电影和剧集的豆瓣剧照。"
    plugin_icon = "Moviepilot_A.png"
    plugin_version = "1.1.0"
    plugin_author = "local"
    plugin_config_prefix = "doubanstills_"
    auth_level = 1

    def init_plugin(self, config=None):
        pass

    def get_state(self):
        return True

    def get_form(self):
        return [], {}

    def get_page(self):
        return []

    def stop_service(self):
        pass

    def get_api(self):
        return [{
            "path": "/photos",
            "methods": ["GET"],
            "auth": "bear",
            "summary": "读取豆瓣剧照",
            "endpoint": self.photos,
        }, {
            "path": "/tmdb_photos",
            "methods": ["GET"],
            "auth": "bear",
            "summary": "读取同一作品的 TMDB 背景图或当季剧集截图",
            "endpoint": self.tmdb_photos,
        }]

    async def tmdb_photos(
        self,
        kind: Literal["movie", "tv"],
        subject_id: Annotated[str | None, Query(pattern=r"^[1-9][0-9]{0,15}$")] = None,
        tmdb_id: Annotated[int | None, Query(ge=1, le=2147483647)] = None,
        season: Annotated[int | None, Query(ge=0, le=1000)] = None,
        start: Annotated[int, Query(ge=0, le=1000000)] = 0,
        count: Annotated[int, Query(ge=1, le=50)] = 32,
    ):
        if subject_id is None and tmdb_id is None:
            raise HTTPException(422, "需要作品 ID")
        try:
            return await asyncio.wait_for(
                tmdb_page(TmdbApi(), DoubanApi(), subject_id, kind, tmdb_id, season, start, count), 15
            )
        except (ValueError, TimeoutError, OSError) as error:
            raise HTTPException(502, "TMDB 图片暂不可用") from error

    async def photos(
        self,
        subject_id: Annotated[str, Query(pattern=r"^[1-9][0-9]{0,15}$")],
        kind: Literal["movie", "tv"],
        start: Annotated[int, Query(ge=0, le=1000000)] = 0,
        count: Annotated[int, Query(ge=1, le=50)] = 32,
    ):
        api = DoubanApi()
        fetch = api.async_movie_photos if kind == "movie" else api.async_tv_photos
        try:
            data = await asyncio.wait_for(fetch(subject_id, start=start, count=count), 10)
            return album_page(data, subject_id, kind, start, count)
        except (ValueError, TimeoutError, OSError) as error:
            raise HTTPException(502, "豆瓣剧照暂不可用") from error
