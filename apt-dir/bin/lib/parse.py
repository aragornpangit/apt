#!/usr/bin/env python3
"""SPEC YAML/结构解析的单一工具（W3 门聚合）。

原先 A14/A15/A16 各自写一份「从 SPEC markdown 里取 ```yaml verification 围栏并解析」
的代码，字段名、占位符判定与 sha256 取法各自漂移。本模块集中这些纯函数，门模块
通过 `sys.path` 引入；不改任何门的断言口径，只消除重复实现。

公开函数：
- spec_verification_block(path) -> (dict, str): 返回 SPEC verification 块与正文
- verification_block_from_text(body) -> dict
- is_valid(value, placeholders=None) -> bool
- text(value) -> str
- sha256_of(path) -> str
"""
import hashlib
import re
import sys

try:
    import yaml
except ImportError:  # 由调用门先做依赖闸，这里只在直接调用时报明确错误
    yaml = None

DEFAULT_PLACEHOLDERS = {"", "-", "TBD", "待填", "N/A", "n/a"}
_FENCE_RE = re.compile(r"^```yaml\s*$\s*verification\s*:([\s\S]*?)^```\s*$", re.M)


def text(value):
    """稳定字符串化：None → 空串，其他按原样 str。"""
    return "" if value is None else str(value)


def is_valid(value, placeholders=None):
    """非空判定：list 必须非空；其他类型不得落在占位符集合内。"""
    ph = DEFAULT_PLACEHOLDERS if placeholders is None else set(placeholders)
    if isinstance(value, list):
        return bool(value)
    return text(value).strip() not in ph


def verification_block_from_text(body):
    """从 SPEC markdown 正文里取 ```yaml verification: ... ``` 围栏块。"""
    if yaml is None:
        raise RuntimeError("需要 PyYAML")
    match = _FENCE_RE.search(body or "")
    if not match:
        return {}
    doc = yaml.safe_load("verification:" + match.group(1)) or {}
    return doc.get("verification") or {}


def spec_verification_block(path):
    """读 SPEC 文件并返回 (verification 块, 正文)；文件不存在返回 ({}, '')。"""
    try:
        with open(path, encoding="utf-8") as fh:
            body = fh.read()
    except OSError:
        return {}, ""
    return verification_block_from_text(body), body


def sha256_of(path):
    """文件内容 sha256（十六进制）；文件不存在返回 40+ 个 0 的占位值交给调用方判红。"""
    try:
        with open(path, "rb") as fh:
            return hashlib.sha256(fh.read()).hexdigest()
    except OSError:
        return ""
