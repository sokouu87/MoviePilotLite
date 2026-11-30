"""通过 MoviePilot 已安装的豆瓣客户端读取剧照。"""

import asyncio
from typing import Annotated, Literal

from fastapi import HTTPException, Query

from app.modules.douban.apiv2 import DoubanApi
from app.sdk.plugin import _PluginBase

from .album import album_page


class DoubanStills(_PluginBase):
    plugin_name = "豆瓣剧照"
    plugin_desc = "在 MPLite 详情页浏览电影和剧集的豆瓣剧照。"
    plugin_icon = "Moviepilot_A.png"
    plugin_version = "1.0.0"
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
        }]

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
