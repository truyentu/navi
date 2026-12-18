"""Official 34 Vietnam Provinces (Resolution 202/2025/QH15) BBoxes, Centers & 63->34 Legacy Aliases."""

from __future__ import annotations

# (south, west, north, east, center_lat, center_lon)
PROVINCE_34_META: dict[str, tuple[float, float, float, float, float, float]] = {
    "An Giang": (9.88, 103.40, 10.95, 105.55, 10.38, 105.14),
    "Bac Ninh": (21.02, 105.90, 21.62, 107.02, 21.18, 106.07),
    "Ca Mau": (8.55, 104.70, 9.65, 105.85, 9.18, 105.15),
    "Cao Bang": (22.35, 105.25, 23.12, 106.85, 22.66, 106.26),
    "Can Tho": (9.20, 105.22, 10.32, 106.30, 10.04, 105.78),
    "Da Nang": (14.95, 107.22, 16.22, 108.75, 16.05, 108.20),
    "Dak Lak": (12.16, 107.48, 13.70, 109.45, 12.67, 108.04),
    "Dien Bien": (20.90, 102.14, 22.55, 103.60, 21.39, 103.02),
    "Dong Nai": (10.58, 106.52, 12.30, 107.60, 10.95, 106.84),
    "Dong Thap": (10.15, 105.18, 10.95, 106.48, 10.46, 105.63),
    "Gia Lai": (13.02, 107.33, 14.70, 109.45, 13.98, 108.00),
    "Ha Noi": (20.56, 105.28, 21.39, 106.03, 21.03, 105.85),
    "Ha Tinh": (17.90, 105.12, 18.76, 106.50, 18.34, 105.90),
    "Hai Phong": (20.55, 106.10, 21.25, 107.12, 20.86, 106.68),
    "Hue": (15.99, 107.01, 16.75, 108.20, 16.46, 107.59),
    "Hung Yen": (20.28, 105.88, 21.00, 106.66, 20.65, 106.05),
    "Khanh Hoa": (11.30, 108.60, 12.88, 109.48, 12.24, 109.19),
    "Lai Chau": (21.68, 102.31, 22.82, 103.98, 22.39, 103.47),
    "Lang Son": (21.32, 106.10, 22.46, 107.36, 21.85, 106.76),
    "Lao Cai": (21.33, 103.52, 22.85, 105.10, 22.48, 103.97),
    "Lam Dong": (10.55, 107.20, 12.75, 109.02, 11.94, 108.44),
    "Nghe An": (18.55, 103.87, 19.99, 105.82, 18.67, 105.68),
    "Ninh Binh": (19.86, 105.54, 20.72, 106.60, 20.25, 105.97),
    "Phu Tho": (20.30, 104.80, 21.72, 105.82, 21.32, 105.40),
    "Quang Ngai": (13.92, 107.34, 15.42, 109.16, 15.12, 108.80),
    "Quang Ninh": (20.68, 106.43, 21.67, 108.08, 20.96, 107.07),
    "Quang Tri": (16.30, 105.62, 18.08, 107.40, 16.82, 107.10),
    "Son La": (20.65, 103.18, 22.04, 105.03, 21.33, 103.91),
    "Tay Ninh": (10.38, 105.50, 11.78, 106.68, 11.31, 106.10),
    "Thai Nguyen": (21.32, 105.42, 22.74, 106.25, 21.59, 105.84),
    "Thanh Hoa": (19.30, 104.38, 20.67, 106.08, 19.81, 105.78),
    "Ho Chi Minh": (10.30, 106.35, 11.50, 107.60, 10.78, 106.70),
    "Tuyen Quang": (21.50, 104.32, 23.39, 105.60, 21.82, 105.21),
    "Vinh Long": (9.55, 105.68, 10.36, 106.80, 10.25, 105.97),
}
PROVINCE_34_BOXES = {k: v[:4] for k, v in PROVINCE_34_META.items()}

LEGACY_MAP: dict[str, list[str]] = {
    "Ho Chi Minh": ["Binh Duong", "Ba Ria Vung Tau", "Vung Tau", "Thu Duc", "Thuan An", "Di An"],
    "Hai Phong": ["Hai Duong"], "Da Nang": ["Quang Nam", "Tam Ky", "Hoi An"],
    "Can Tho": ["Soc Trang", "Hau Giang"], "Lao Cai": ["Yen Bai", "Sa Pa"],
    "Tuyen Quang": ["Ha Giang"], "Thai Nguyen": ["Bac Kan"], "Phu Tho": ["Vinh Phuc", "Hoa Binh", "Viet Tri"],
    "Bac Ninh": ["Bac Giang"], "Hung Yen": ["Thai Binh"], "Ninh Binh": ["Ha Nam", "Nam Dinh", "Phu Ly"],
    "Quang Tri": ["Quang Binh", "Dong Hoi"], "Quang Ngai": ["Kon Tum"],
    "Gia Lai": ["Binh Dinh", "Quy Nhon", "Pleiku"], "Dak Lak": ["Phu Yen", "Tuy Hoa", "Buon Ma Thuot"],
    "Khanh Hoa": ["Ninh Thuan", "Nha Trang", "Cam Ranh", "Phan Rang"],
    "Lam Dong": ["Dak Nong", "Binh Thuan", "Da Lat", "Phan Thiet"],
    "Dong Nai": ["Binh Phuoc", "Bien Hoa", "Long Thanh"], "Tay Ninh": ["Long An", "Tan An"],
    "Dong Thap": ["Tien Giang", "My Tho"], "Vinh Long": ["Ben Tre", "Tra Vinh"],
    "An Giang": ["Kien Giang", "Phu Quoc", "Rach Gia"], "Ca Mau": ["Bac Lieu"],
}


def guess_province(lat: float, lon: float) -> str:
    best, best_d2 = "Viet Nam", 1e9
    for name, (s, w, n, e, clat, clon) in PROVINCE_34_META.items():
        if s <= lat <= n and w <= lon <= e:
            d2 = (lat - clat) ** 2 + (lon - clon) ** 2
            if d2 < best_d2:
                best, best_d2 = name, d2
    return best
