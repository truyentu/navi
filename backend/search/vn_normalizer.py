"""Vietnamese query normalizer: d/Đ/Ð/ð folding, multi-slash alleys, and 63<->34 provinces."""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass

ALLEY_PREFIX_RE = re.compile(
    r"^(?:(?:so|hem|ngo)\s+)?(\d+[a-z]?(?:/\d+[a-z]?)*)(?:\s+(?:ngach|hem)\s+\d+[a-z]?(?:/\d+[a-z]?)*)*\s+(.+)$"
)
ROAD_PREFIX_RE = re.compile(r"^(?:duong|pho)\s+")
ABBR_MAP: dict[str, str] = {
    "bv": "benh vien", "dh": "dai hoc", "sb": "san bay", "bx": "ben xe",
    "kcn": "khu cong nghiep", "cc": "chung cu", "ql": "quoc lo", "tp": "thanh pho",
    "tx": "thi xa", "tt": "thi tran", "ubnd": "uy ban nhan dan",
}

# Official Resolution 202/2025/QH15 mapping: 34 new provinces -> merged 63 legacy province names
PROVINCE_34_LEGACY_MAP: dict[str, tuple[str, ...]] = {
    "Ho Chi Minh": ("Binh Duong", "Ba Ria Vung Tau", "Vung Tau"),
    "Hai Phong": ("Hai Duong",), "Da Nang": ("Quang Nam",),
    "Hue": ("Thua Thien Hue",), "Can Tho": ("Soc Trang", "Hau Giang"),
    "Lao Cai": ("Yen Bai",), "Tuyen Quang": ("Ha Giang",),
    "Thai Nguyen": ("Bac Kan",), "Phu Tho": ("Vinh Phuc", "Hoa Binh"),
    "Bac Ninh": ("Bac Giang",), "Hung Yen": ("Thai Binh",),
    "Ninh Binh": ("Ha Nam", "Nam Dinh"), "Quang Tri": ("Quang Binh",),
    "Quang Ngai": ("Kon Tum",), "Gia Lai": ("Binh Dinh",),
    "Dak Lak": ("Phu Yen",), "Khanh Hoa": ("Ninh Thuan",),
    "Lam Dong": ("Dak Nong", "Binh Thuan"), "Dong Nai": ("Binh Phuoc",),
    "Tay Ninh": ("Long An",), "Dong Thap": ("Tien Giang",),
    "Vinh Long": ("Ben Tre", "Tra Vinh"), "An Giang": ("Kien Giang",),
    "Ca Mau": ("Bac Lieu",),
}


def fold_vn(text: str) -> str:
    """Fold Vietnamese diacritics plus d/Đ (U+0111/U+0110) and Eth Ð/ð (U+00D0/U+00F0) to ASCII."""
    folded = text.replace("đ", "d").replace("Đ", "D").replace("\u00d0", "D").replace("\u00f0", "d")
    nfd = unicodedata.normalize("NFD", folded)
    stripped = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    return re.sub(r"\s+", " ", stripped.lower()).strip()


def _hyphen_space(text: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[-–—]+", " ", text)).strip()


LEGACY_TO_PROVINCE_34: dict[str, tuple[str, str]] = {
    fold_vn(legacy): (legacy, prov34)
    for prov34, legacies in PROVINCE_34_LEGACY_MAP.items()
    for legacy in legacies
}
_LEGACY_KEYS_BY_LEN = tuple(sorted(LEGACY_TO_PROVINCE_34.keys(), key=len, reverse=True))


@dataclass(frozen=True)
class NormalizedQuery:
    raw: str
    folded: str
    alley_prefix: str | None
    search_q: str
    matched_legacy_63: str | None
    mapped_province_34: str | None


def _expand_token(tok: str) -> str:
    clean = tok.rstrip(",.;:")
    suffix = tok[len(clean):]
    return f"{ABBR_MAP.get(clean, clean)}{suffix}"


def _detect_legacy_province(folded: str) -> tuple[str | None, str | None]:
    normalized = _hyphen_space(folded)
    for key in _LEGACY_KEYS_BY_LEN:
        if re.search(rf"(?<!\w){re.escape(key)}(?!\w)", normalized):
            return LEGACY_TO_PROVINCE_34[key]
    return None, None


def rewrite_legacy_to_34(search_q: str, legacy_63: str, province_34: str) -> str:
    """Replace a matched 63-province phrase (including hyphenated variants) with its 34-province name."""
    parts = [re.escape(p) for p in fold_vn(legacy_63).split()]
    pattern = r"(?<!\w)" + r"[\s\-–—]+".join(parts) + r"(?!\w)"
    return re.sub(r"\s+", " ", re.sub(pattern, fold_vn(province_34), search_q)).strip()


def normalize_search_query(raw_q: str, *, include_legacy_63: bool = True) -> NormalizedQuery:
    """Normalize a Vietnamese place query for Meilisearch (d/ð fold, alleys, abbreviations, 63<->34)."""
    folded = fold_vn(raw_q)
    alley_prefix: str | None = None
    body = folded
    match = ALLEY_PREFIX_RE.match(folded)
    if match:
        alley_prefix = match.group(1)
        body = match.group(2).strip()
    body = ROAD_PREFIX_RE.sub("", body).strip()
    expanded = " ".join(_expand_token(tok) for tok in body.split()) if body else folded
    search_q = expanded or folded
    matched_legacy, mapped_34 = _detect_legacy_province(folded) if include_legacy_63 else (None, None)
    return NormalizedQuery(
        raw=raw_q, folded=folded, alley_prefix=alley_prefix,
        search_q=search_q, matched_legacy_63=matched_legacy, mapped_province_34=mapped_34,
    )


def resolve_legacy_province(
    province_34: str,
    raw_legacy: str | None,
    *,
    matched_legacy_63: str | None = None,
    mapped_province_34: str | None = None,
    include_legacy_63: bool = True,
) -> str | None:
    """Resolve optional legacy_province_63 without guessing or leaking multi-alias index blobs."""
    if not include_legacy_63:
        return None
    prov34_fold = fold_vn(province_34)
    if matched_legacy_63 and mapped_province_34 and prov34_fold == fold_vn(mapped_province_34):
        return matched_legacy_63
    if raw_legacy and raw_legacy.strip():
        cand = _hyphen_space(fold_vn(raw_legacy))
        if cand in LEGACY_TO_PROVINCE_34 and fold_vn(LEGACY_TO_PROVINCE_34[cand][1]) == prov34_fold:
            return LEGACY_TO_PROVINCE_34[cand][0]
        if cand == prov34_fold:
            return province_34.strip()
    return None
