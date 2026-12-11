# ユーザーが評価した例（依頼文とページ）の置き場。test_brief_check と test_page_check が使う。
# 非公開の資料を引いているので、このリポジトリには置かない。場所は DOC_EXAMPLES で変えられる
from __future__ import annotations

import os
import unittest

DIR = os.environ.get("DOC_EXAMPLES", os.path.expanduser("~/.local/share/doc/examples"))


def path(*parts: str) -> str:
    return os.path.join(DIR, *parts)


def needs(folder: str):
    """例のフォルダが無ければ、場所を出してテストを飛ばす（黙って通さない）。"""
    where = path(folder)
    return unittest.skipUnless(os.path.isdir(where), f"例のフォルダが無いので飛ばした: {where}（DOC_EXAMPLES で変えられる）")
