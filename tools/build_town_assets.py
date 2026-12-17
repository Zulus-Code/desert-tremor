#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Perfection town modular 3D assets.

Builds faceted vertex-colored town buildings and street props into:
- assets/models/town_props.glb

Meshes (front faces -Y in Blender, i.e. +Z in Godot):
- TownHouseA, TownHouseB, TownHouseC
- TownShop
- TownOfficeA, TownOfficeB
- TownStreetLamp, TownWaterTower, TownEntranceArch

Usage:
    blender -b --factory-startup --python tools/build_town_assets.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from build_pss_assets import (  # noqa: E402
    COL_BLUE_TANK,
    COL_CARD_CREAM,
    COL_CONCRETE,
    COL_CONCRETE_DARK,
    COL_CONCRETE_LIGHT,
    COL_DISH_WHITE,
    COL_PSS_AMBER,
    COL_PSS_BLUE,
    COL_PSS_CYAN,
    COL_RED_PAINT,
    COL_RUST_DARK,
    COL_RUST_ROOF,
    COL_SAND_WALL,
    COL_SAND_WALL_ALT,
    COL_STEEL_DARK,
    COL_STEEL_LIGHT,
    COL_STEEL_MID,
    COL_WINDOW_COOL,
    COL_WINDOW_WARM,
    COL_WOOD,
    MeshBuilder,
    _ensure_landmark_material,
)

OUT_GLB = ROOT / "assets" / "models" / "town_props.glb"

# Town palette (sRGB, matches the shared PSS desert-industrial look)
COL_ADOBE = (0.74, 0.62, 0.46)
COL_ADOBE_LIGHT = (0.83, 0.73, 0.57)
COL_ADOBE_RED = (0.64, 0.43, 0.32)
COL_PLASTER_BLUE = (0.55, 0.63, 0.66)
COL_PLASTER_GREEN = (0.58, 0.63, 0.52)
COL_ROOF_FLAT = (0.45, 0.41, 0.36)
COL_ROOF_RIM = (0.65, 0.57, 0.47)
COL_GLASS_DARK = (0.15, 0.21, 0.25)
COL_DOOR_TEAL = (0.18, 0.42, 0.46)
COL_DOOR_WOOD = (0.43, 0.28, 0.16)
COL_CANVAS_RED = (0.68, 0.26, 0.18)
COL_TOWER_STEEL = (0.58, 0.60, 0.59)
COL_SKIN_LIGHT = (0.74, 0.55, 0.41)
COL_SKIN_TAN = (0.59, 0.41, 0.29)
COL_HAIR_DARK = (0.17, 0.13, 0.11)
COL_HAIR_GRAY = (0.58, 0.56, 0.52)
COL_EARL_SHIRT = (0.46, 0.50, 0.37)
COL_EARL_DENIM = (0.22, 0.35, 0.49)
COL_RHONDA_JACKET = (0.17, 0.29, 0.45)
COL_RHONDA_PANTS = (0.24, 0.25, 0.29)
COL_HAT_STRAW = (0.78, 0.66, 0.44)
COL_VILLAGER_RED = (0.64, 0.29, 0.20)
COL_VILLAGER_CREAM = (0.80, 0.72, 0.57)
COL_APRON_GREEN = (0.33, 0.47, 0.35)
COL_FENCE_CREAM = (0.84, 0.80, 0.70)
COL_FENCE_ALT = (0.76, 0.71, 0.60)


def _front_window(
    b: MeshBuilder,
    x: float,
    face_y: float,
    z: float,
    w: float,
    h: float,
    glass: tuple[float, float, float],
    mullions: int = 1,
) -> None:
    """Window recessed into a facade facing -Y (front)."""
    b.box((x, face_y - 0.03, z), (w + 0.22, 0.12, h + 0.22), COL_STEEL_DARK)
    b.box((x, face_y - 0.09, z), (w, 0.05, h), glass)
    b.box((x, face_y - 0.13, z - h * 0.5 - 0.05), (w + 0.34, 0.24, 0.12), COL_CONCRETE_LIGHT)
    for i in range(mullions):
        if mullions == 1:
            mx = x
        else:
            mx = x - w * 0.5 + (float(i) + 1.0) * w / float(mullions + 1)
        b.box((mx, face_y - 0.12, z), (0.07, 0.05, h), COL_STEEL_DARK)


def _back_window(
    b: MeshBuilder,
    x: float,
    face_y: float,
    z: float,
    w: float,
    h: float,
    glass: tuple[float, float, float],
) -> None:
    b.box((x, face_y + 0.03, z), (w + 0.20, 0.10, h + 0.20), COL_STEEL_DARK)
    b.box((x, face_y + 0.09, z), (w, 0.05, h), glass)


def _side_window(
    b: MeshBuilder,
    face_x: float,
    side: float,
    y: float,
    z: float,
    w: float,
    h: float,
    glass: tuple[float, float, float],
) -> None:
    b.box((face_x + side * 0.03, y, z), (0.10, w + 0.20, h + 0.20), COL_STEEL_DARK)
    b.box((face_x + side * 0.09, y, z), (0.05, w, h), glass)
    b.box((face_x + side * 0.12, y, z), (0.05, 0.07, h), COL_STEEL_DARK)


def _front_door(
    b: MeshBuilder,
    x: float,
    face_y: float,
    z_floor: float,
    w: float,
    h: float,
    color: tuple[float, float, float],
) -> None:
    zc = z_floor + h * 0.5
    b.box((x, face_y - 0.03, zc), (w + 0.22, 0.12, h + 0.10), COL_STEEL_DARK)
    b.box((x, face_y - 0.10, zc), (w, 0.06, h), color)
    b.box((x, face_y - 0.15, zc + h * 0.28), (w * 0.58, 0.04, h * 0.28), COL_GLASS_DARK)
    b.box((x + w * 0.32, face_y - 0.16, zc - 0.05), (0.07, 0.06, 0.22), COL_STEEL_LIGHT)


def _roof_ac(b: MeshBuilder, x: float, y: float, z: float, sx: float = 1.3, sy: float = 0.95) -> None:
    b.box((x, y, z + 0.32), (sx, sy, 0.62), COL_STEEL_LIGHT)
    b.box((x, y, z + 0.66), (sx * 0.82, sy * 0.82, 0.08), COL_STEEL_DARK)
    for i in range(3):
        b.box((x - sx * 0.28 + float(i) * sx * 0.28, y, z + 0.64), (0.06, sy * 0.74, 0.05), COL_STEEL_MID)


def _build_town_house_a(mat: bpy.types.Material) -> bpy.types.Object:
    """Single-storey 8x7m adobe house with porch awning and flat parapet roof."""
    b = MeshBuilder("TownHouseA")
    body_cy = 0.30
    front_y = -2.70
    back_y = 3.30
    side_x = 3.70

    b.box((0.0, 0.0, -0.20), (8.0, 7.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (7.7, 6.6, 0.18), COL_CONCRETE)
    b.box((0.0, body_cy, 1.74), (side_x * 2.0, back_y - front_y, 3.04), COL_ADOBE)
    for cy in (front_y, back_y):
        for cx in (-side_x, side_x):
            b.box((cx, cy, 1.74), (0.40, 0.26, 3.04), COL_ADOBE_RED)
    b.box((0.0, body_cy, 3.40), (7.8, 6.4, 0.24), COL_ROOF_FLAT)
    rim_z = 3.66
    b.box((0.0, front_y - 0.22, rim_z), (7.9, 0.22, 0.44), COL_ROOF_RIM)
    b.box((0.0, back_y + 0.22, rim_z), (7.9, 0.22, 0.44), COL_ROOF_RIM)
    b.box((-side_x - 0.12, body_cy, rim_z), (0.22, 6.3, 0.44), COL_ROOF_RIM)
    b.box((side_x + 0.12, body_cy, rim_z), (0.22, 6.3, 0.44), COL_ROOF_RIM)

    # Front porch, steps and awning
    b.box((0.0, -3.10, 0.14), (4.3, 1.25, 0.26), COL_CONCRETE_LIGHT)
    b.box((0.0, -3.60, 0.07), (4.3, 0.40, 0.16), COL_CONCRETE)
    for px in (-1.90, 1.90):
        b.box((px, -3.40, 0.36), (0.30, 0.30, 0.42), COL_CONCRETE_DARK)
        b.box((px, -3.40, 1.76), (0.17, 0.17, 2.82), COL_WOOD)
    b.box((0.0, -3.18, 3.10), (4.50, 1.30, 0.13), COL_RUST_ROOF, rot_deg=(9.0, 0.0, 0.0))
    b.box((0.0, -3.80, 3.02), (4.52, 0.14, 0.18), COL_RUST_DARK)

    _front_door(b, -1.10, front_y, 0.27, 0.95, 2.00, COL_DOOR_TEAL)
    _front_window(b, 0.85, front_y, 1.78, 1.35, 1.15, COL_WINDOW_WARM)
    _front_window(b, 2.55, front_y, 1.78, 1.15, 1.15, COL_WINDOW_COOL)

    _side_window(b, -side_x, -1.0, 0.55, 1.80, 1.35, 1.10, COL_WINDOW_WARM)
    _side_window(b, side_x, 1.0, 0.55, 1.80, 1.35, 1.10, COL_WINDOW_COOL)
    _back_window(b, -1.70, back_y, 1.85, 1.20, 1.05, COL_WINDOW_COOL)
    _back_window(b, 1.40, back_y, 1.85, 1.35, 1.05, COL_WINDOW_WARM)
    b.box((2.55, back_y + 0.06, 1.30), (0.92, 0.08, 2.05), COL_DOOR_WOOD)

    # Rooftop cooler, vent stack and small dish
    _roof_ac(b, -2.25, 1.45, 3.52, 1.35, 0.95)
    b.cyl((2.20, 1.80, 3.94), 0.20, 0.16, 0.82, 8, COL_STEEL_MID)
    b.cyl((2.20, 1.80, 4.36), 0.30, 0.24, 0.10, 8, COL_STEEL_DARK)
    b.cyl((2.95, -1.35, 3.82), 0.05, 0.05, 0.74, 6, COL_STEEL_LIGHT)
    b.cyl((2.95, -1.35, 4.22), 0.36, 0.34, 0.10, 10, COL_DISH_WHITE, rot_deg=(58.0, 0.0, 24.0))
    return b.build_object(mat)


def _build_town_house_b(mat: bpy.types.Material) -> bpy.types.Object:
    """Larger 10x8m family house with hipped rust roof and covered porch."""
    b = MeshBuilder("TownHouseB")
    body_cy = 0.25
    front_y = -3.15
    back_y = 3.65
    side_x = 4.50

    b.box((0.0, 0.0, -0.20), (10.0, 8.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (9.7, 7.7, 0.18), COL_CONCRETE)
    b.box((0.0, body_cy, 1.64), (side_x * 2.0, 6.8, 2.80), COL_ADOBE_LIGHT)
    b.box((0.0, body_cy, 3.12), (side_x * 2.0 + 0.16, 6.96, 0.32), COL_PLASTER_BLUE)
    b.box((0.0, body_cy, 3.66), (side_x * 2.0, 6.8, 0.78), COL_ADOBE)

    # Hipped rust roof with deep eave slab
    b.box((0.0, body_cy, 4.12), (9.92, 7.72, 0.18), COL_RUST_DARK)
    b.tapered_box((0.0, body_cy, 4.86), (9.86, 7.66), (8.60, 0.75), 1.36, COL_RUST_ROOF)
    b.box((0.0, body_cy, 5.56), (8.62, 0.30, 0.14), COL_RUST_DARK)

    # Covered front porch
    b.box((0.0, -3.58, 0.14), (4.90, 1.30, 0.26), COL_CONCRETE_LIGHT)
    b.box((0.0, -3.96, 0.07), (4.90, 0.36, 0.16), COL_CONCRETE)
    for px in (-2.20, 2.20):
        b.box((px, -3.82, 0.38), (0.30, 0.30, 0.48), COL_CONCRETE_DARK)
        b.box((px, -3.82, 1.80), (0.18, 0.18, 2.92), COL_WOOD)
    b.box((0.0, -3.62, 3.30), (5.10, 1.10, 0.14), COL_RUST_ROOF, rot_deg=(8.0, 0.0, 0.0))

    _front_door(b, -0.85, front_y, 0.27, 0.98, 2.05, COL_DOOR_WOOD)
    _front_window(b, 0.85, front_y, 1.80, 1.25, 1.15, COL_WINDOW_WARM)
    _front_window(b, 2.85, front_y, 1.80, 1.20, 1.15, COL_WINDOW_COOL)
    _front_window(b, -2.85, front_y, 1.80, 1.15, 1.15, COL_WINDOW_COOL)

    _side_window(b, -side_x, -1.0, -1.35, 1.75, 1.28, 1.10, COL_WINDOW_WARM)
    _side_window(b, -side_x, -1.0, 0.95, 1.75, 1.28, 1.10, COL_WINDOW_COOL)
    _side_window(b, side_x, 1.0, -1.35, 1.75, 1.28, 1.10, COL_WINDOW_COOL)
    _side_window(b, side_x, 1.0, 0.95, 1.75, 1.28, 1.10, COL_WINDOW_WARM)
    _back_window(b, -2.20, back_y, 1.85, 1.30, 1.05, COL_WINDOW_COOL)
    _back_window(b, 2.10, back_y, 1.85, 1.30, 1.05, COL_WINDOW_WARM)
    b.box((0.10, back_y + 0.06, 1.32), (0.95, 0.08, 2.08), COL_DOOR_TEAL)

    _roof_ac(b, -2.85, 2.10, 3.98, 1.40, 1.00)
    b.cyl((2.85, 2.35, 4.38), 0.46, 0.46, 1.15, 12, COL_BLUE_TANK)
    b.cyl((2.85, 2.35, 5.00), 0.48, 0.42, 0.12, 12, COL_STEEL_DARK)
    b.cyl((-2.10, -1.10, 4.30), 0.05, 0.05, 1.05, 6, COL_STEEL_LIGHT)
    return b.build_object(mat)


def _build_town_house_c(mat: bpy.types.Material) -> bpy.types.Object:
    """Narrow two-storey 7x8m townhouse with flat roof and balcony rails."""
    b = MeshBuilder("TownHouseC")
    body_cy = 0.30
    front_y = -3.20
    back_y = 3.80
    side_x = 3.25

    b.box((0.0, 0.0, -0.20), (7.0, 8.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (6.7, 7.6, 0.18), COL_CONCRETE)
    b.box((0.0, body_cy, 1.62), (side_x * 2.0, 7.0, 2.96), COL_ADOBE)
    b.box((0.0, body_cy, 3.18), (side_x * 2.0 + 0.16, 7.16, 0.24), COL_ROOF_RIM)
    b.box((0.0, body_cy, 4.58), (side_x * 2.0, 7.0, 2.60), COL_ADOBE_LIGHT)
    b.box((0.0, front_y - 0.04, 5.58), (5.4, 0.10, 0.36), COL_PLASTER_BLUE)
    b.box((0.0, body_cy, 6.00), (6.8, 7.2, 0.24), COL_ROOF_FLAT)
    rim_z = 6.26
    b.box((0.0, front_y - 0.10, rim_z), (6.9, 0.22, 0.42), COL_ROOF_RIM)
    b.box((0.0, back_y + 0.10, rim_z), (6.9, 0.22, 0.42), COL_ROOF_RIM)
    b.box((-side_x - 0.06, body_cy, rim_z), (0.22, 7.1, 0.42), COL_ROOF_RIM)
    b.box((side_x + 0.06, body_cy, rim_z), (0.22, 7.1, 0.42), COL_ROOF_RIM)

    # Ground floor front: door, storefront window and awning
    b.box((0.0, -3.50, 0.12), (4.8, 0.60, 0.22), COL_CONCRETE_LIGHT)
    _front_door(b, -1.85, front_y, 0.24, 0.92, 2.02, COL_DOOR_TEAL)
    _front_window(b, 0.55, front_y, 1.66, 1.65, 1.30, COL_WINDOW_WARM, 2)
    _front_window(b, 2.15, front_y, 1.66, 1.05, 1.30, COL_WINDOW_COOL)
    b.box((0.25, -3.55, 2.72), (4.6, 0.95, 0.12), COL_RUST_ROOF, rot_deg=(12.0, 0.0, 0.0))
    b.box((0.25, -4.00, 2.60), (4.62, 0.12, 0.16), COL_RUST_DARK)

    # Second floor front: twin windows + juliet balcony
    _front_window(b, -1.45, front_y, 4.62, 1.20, 1.35, COL_WINDOW_WARM)
    _front_window(b, 1.35, front_y, 4.62, 1.35, 1.35, COL_WINDOW_COOL)
    b.box((1.35, -3.56, 3.76), (1.85, 0.52, 0.12), COL_CONCRETE_LIGHT)
    for rx in (-0.45, 0.0, 0.45):
        b.box((1.35 + rx, -3.80, 4.10), (0.05, 0.05, 0.70), COL_STEEL_DARK)
    b.box((1.35, -3.80, 4.45), (1.75, 0.07, 0.07), COL_STEEL_DARK)

    # Side and back windows
    for zc, gy in ((1.75, COL_WINDOW_COOL), (4.65, COL_WINDOW_WARM)):
        _side_window(b, -side_x, -1.0, 0.30, zc, 1.65, 1.12, gy)
        _side_window(b, side_x, 1.0, 0.30, zc, 1.65, 1.12, gy)
    _side_window(b, side_x, 1.0, 2.25, 4.65, 1.20, 1.02, COL_WINDOW_COOL)
    _back_window(b, -1.35, back_y, 1.78, 1.15, 1.10, COL_WINDOW_WARM)
    _back_window(b, 1.45, back_y, 4.65, 1.25, 1.15, COL_WINDOW_COOL)
    b.box((1.45, back_y + 0.06, 1.30), (0.92, 0.08, 2.05), COL_DOOR_WOOD)

    _roof_ac(b, -1.75, 1.65, 6.12, 1.25, 0.90)
    b.cyl((1.85, -1.45, 6.55), 0.16, 0.14, 0.80, 8, COL_STEEL_MID)
    b.cyl((1.85, -1.45, 6.98), 0.26, 0.22, 0.10, 8, COL_STEEL_DARK)
    return b.build_object(mat)


def _build_town_shop(mat: bpy.types.Material) -> bpy.types.Object:
    """Single-storey 10x8m storefront with striped awning and tall sign fascia."""
    b = MeshBuilder("TownShop")
    body_cy = 0.20
    front_y = -3.20
    back_y = 3.60
    side_x = 4.60

    b.box((0.0, 0.0, -0.20), (10.0, 8.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (9.7, 7.7, 0.18), COL_CONCRETE)
    b.box((0.0, body_cy, 1.82), (side_x * 2.0, 6.8, 3.30), COL_SAND_WALL)
    for cx in (-side_x, side_x):
        b.box((cx, front_y, 1.82), (0.42, 0.28, 3.30), COL_ADOBE_RED)

    # Roof + parapet
    b.box((0.0, body_cy, 3.54), (9.4, 7.0, 0.20), COL_ROOF_FLAT)
    rim_z = 3.82
    b.box((0.0, back_y + 0.10, rim_z), (9.5, 0.22, 0.46), COL_ROOF_RIM)
    b.box((-side_x - 0.06, body_cy, rim_z), (0.22, 7.1, 0.46), COL_ROOF_RIM)
    b.box((side_x + 0.06, body_cy, rim_z), (0.22, 7.1, 0.46), COL_ROOF_RIM)

    # Tall front sign fascia
    b.box((0.0, front_y - 0.10, 3.94), (9.6, 0.36, 1.20), COL_STEEL_DARK)
    b.box((0.0, front_y - 0.30, 3.98), (8.4, 0.08, 0.76), COL_PSS_BLUE)
    b.box((0.0, front_y - 0.35, 4.30), (8.0, 0.05, 0.10), COL_PSS_AMBER)
    for sx, sc in ((-2.2, COL_CARD_CREAM), (-1.2, COL_PSS_AMBER), (0.2, COL_CARD_CREAM), (1.7, COL_PSS_CYAN)):
        b.box((sx, front_y - 0.35, 3.92), (0.65 if sx > 1.0 else 0.85, 0.06, 0.26), sc)

    # Sloped striped awning
    awning_strips = 6
    strip_w = 9.25 / float(awning_strips)
    for i in range(awning_strips):
        sx = -4.625 + (float(i) + 0.5) * strip_w
        col = COL_PSS_AMBER if i % 2 == 0 else COL_CARD_CREAM
        b.box((sx, -3.62, 2.86), (strip_w * 0.98, 1.00, 0.08), col, rot_deg=(16.0, 0.0, 0.0))
    b.box((0.0, -4.05, 2.72), (9.35, 0.10, 0.18), COL_RUST_DARK)

    # Storefront glazing + double door
    for wx, ww in ((-2.65, 2.35), (0.05, 2.35)):
        b.box((wx, front_y - 0.03, 1.72), (ww + 0.22, 0.12, 1.90), COL_STEEL_DARK)
        b.box((wx, front_y - 0.09, 1.72), (ww, 0.05, 1.68), COL_WINDOW_COOL)
        b.box((wx, front_y - 0.13, 1.72), (0.08, 0.05, 1.68), COL_STEEL_DARK)
        b.box((wx, front_y - 0.13, 1.72), (ww, 0.05, 0.08), COL_STEEL_DARK)
        b.box((wx, front_y - 0.12, 0.86), (ww, 0.06, 0.34), COL_RUST_ROOF)
    b.box((3.25, front_y - 0.03, 1.42), (1.20, 0.12, 2.42), COL_STEEL_DARK)
    b.box((3.25, front_y - 0.10, 1.42), (0.96, 0.06, 2.20), COL_DOOR_TEAL)
    b.box((3.25, front_y - 0.14, 1.96), (0.66, 0.04, 0.72), COL_GLASS_DARK)
    b.box((3.25, -3.62, 0.10), (1.60, 0.60, 0.20), COL_CONCRETE_LIGHT)

    _side_window(b, -side_x, -1.0, -0.25, 2.30, 1.45, 1.20, COL_WINDOW_WARM)
    _side_window(b, side_x, 1.0, -0.25, 2.30, 1.45, 1.20, COL_WINDOW_COOL)
    _back_window(b, -2.30, back_y, 1.90, 1.20, 1.05, COL_WINDOW_COOL)
    b.box((1.95, back_y + 0.06, 1.40), (1.05, 0.08, 2.15), COL_DOOR_WOOD)
    b.box((3.55, back_y + 0.35, 0.60), (0.75, 0.65, 0.80), COL_WOOD)

    _roof_ac(b, -2.60, 1.40, 3.64, 1.40, 1.00)
    _roof_ac(b, 0.20, 1.90, 3.64, 1.20, 0.90)
    b.cyl((2.95, 1.40, 4.12), 0.20, 0.16, 0.90, 8, COL_STEEL_MID)
    return b.build_object(mat)


def _build_town_office_a(mat: bpy.types.Material) -> bpy.types.Object:
    """Two-storey 12x9m office block with glazed lobby and rooftop equipment."""
    b = MeshBuilder("TownOfficeA")
    ground_front = -3.65
    second_front = -3.15
    back_y = 4.05

    b.box((0.0, 0.0, -0.20), (12.0, 9.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (11.7, 8.7, 0.18), COL_CONCRETE)
    b.box((0.0, 0.25, 1.84), (11.0, 7.8, 3.38), COL_SAND_WALL)
    for cx in (-5.35, 5.35):
        b.box((cx, ground_front, 1.84), (0.50, 0.30, 3.42), COL_CONCRETE_LIGHT)
        b.box((cx, back_y, 1.84), (0.50, 0.30, 3.42), COL_CONCRETE_LIGHT)

    # Floor cornice + second storey (set back slightly)
    b.box((0.0, 0.25, 3.56), (11.45, 8.20, 0.28), COL_STEEL_DARK)
    b.box((0.0, 0.45, 4.94), (10.2, 7.2, 2.72), COL_ADOBE_LIGHT)
    b.box((0.0, 0.45, 3.82), (10.5, 7.5, 0.22), COL_PLASTER_BLUE)
    b.box((0.0, 0.45, 6.42), (10.7, 7.65, 0.24), COL_ROOF_FLAT)
    rim_z = 6.74
    b.box((0.0, 0.45 - 3.72, rim_z), (10.8, 0.22, 0.46), COL_ROOF_RIM)
    b.box((0.0, 0.45 + 3.72, rim_z), (10.8, 0.22, 0.46), COL_ROOF_RIM)
    b.box((-5.24, 0.45, rim_z), (0.22, 7.55, 0.46), COL_ROOF_RIM)
    b.box((5.24, 0.45, rim_z), (0.22, 7.55, 0.46), COL_ROOF_RIM)
    for px in (-5.10, -1.75, 1.75, 5.10):
        b.box((px, second_front + 0.06, 5.04), (0.28, 0.24, 2.62), COL_CONCRETE_LIGHT)

    # Entrance lobby, canopy and steps
    b.box((0.0, ground_front - 0.04, 1.62), (2.15, 0.16, 2.62), COL_STEEL_DARK)
    b.box((-0.48, ground_front - 0.12, 1.62), (0.86, 0.06, 2.36), COL_WINDOW_COOL)
    b.box((0.48, ground_front - 0.12, 1.62), (0.86, 0.06, 2.36), COL_WINDOW_COOL)
    b.box((0.0, ground_front - 0.16, 1.62), (0.10, 0.06, 2.36), COL_STEEL_DARK)
    b.box((0.0, -4.02, 0.13), (4.2, 0.80, 0.24), COL_CONCRETE_LIGHT)
    b.box((0.0, -4.38, 0.07), (4.2, 0.35, 0.14), COL_CONCRETE)
    b.box((0.0, -4.08, 3.12), (4.3, 1.25, 0.15), COL_RUST_ROOF, rot_deg=(7.0, 0.0, 0.0))
    for px in (-1.90, 1.90):
        b.box((px, -4.28, 1.62), (0.20, 0.20, 2.94), COL_STEEL_MID)
        b.box((px, -4.28, 0.32), (0.34, 0.34, 0.42), COL_CONCRETE_DARK)

    _front_window(b, -3.75, ground_front, 1.92, 2.20, 1.55, COL_WINDOW_WARM, 2)
    _front_window(b, 3.75, ground_front, 1.92, 2.20, 1.55, COL_WINDOW_COOL, 2)
    for wx, gc in ((-3.85, COL_WINDOW_COOL), (-1.28, COL_WINDOW_WARM), (1.28, COL_WINDOW_COOL), (3.85, COL_WINDOW_WARM)):
        _front_window(b, wx, second_front, 5.05, 1.30, 1.38, gc)
    _front_window(b, 0.0, second_front, 5.05, 1.30, 1.38, COL_WINDOW_COOL)

    for face_x, side in ((-5.5, -1.0), (5.5, 1.0)):
        _side_window(b, face_x, side, -1.65, 1.85, 1.75, 1.28, COL_WINDOW_WARM)
        _side_window(b, face_x, side, 1.45, 1.85, 1.75, 1.28, COL_WINDOW_COOL)
    for face_x, side in ((-5.10, -1.0), (5.10, 1.0)):
        _side_window(b, face_x, side, -1.40, 5.02, 1.55, 1.25, COL_WINDOW_COOL)
        _side_window(b, face_x, side, 1.85, 5.02, 1.55, 1.25, COL_WINDOW_WARM)
    _back_window(b, -2.80, back_y, 1.92, 1.40, 1.25, COL_WINDOW_COOL)
    _back_window(b, 2.40, back_y, 1.92, 1.40, 1.25, COL_WINDOW_WARM)
    b.box((0.0, back_y + 0.06, 1.55), (1.10, 0.08, 2.35), COL_STEEL_MID)

    _roof_ac(b, -2.85, 1.65, 6.54, 2.25, 1.55)
    b.cyl((2.60, 2.25, 7.24), 0.78, 0.78, 1.42, 12, COL_BLUE_TANK)
    b.cyl((2.60, 2.25, 7.98), 0.82, 0.70, 0.14, 12, COL_STEEL_DARK)
    b.cyl((4.20, -1.10, 7.45), 0.06, 0.035, 2.45, 8, COL_STEEL_LIGHT)
    b.box((4.20, -1.10, 8.20), (0.92, 0.09, 0.09), COL_PSS_AMBER)
    b.box((0.90, 1.60, 6.68), (0.85, 0.85, 0.24), COL_CONCRETE_DARK)
    return b.build_object(mat)


def _build_town_office_b(mat: bpy.types.Material) -> bpy.types.Object:
    """Three-storey 12x9m town administration office with stepped parapet and beacon mast."""
    b = MeshBuilder("TownOfficeB")
    front_g = -3.75
    front_2 = -3.35
    front_3 = -3.05
    back = 4.25

    b.box((0.0, 0.0, -0.20), (12.0, 9.0, 0.50), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.14), (11.7, 8.7, 0.18), COL_CONCRETE)
    b.box((0.0, 0.25, 1.76), (11.2, 8.0, 3.24), COL_ADOBE)
    b.box((0.0, 0.25, 3.42), (11.55, 8.35, 0.26), COL_STEEL_DARK)
    b.box((0.0, 0.45, 4.82), (10.6, 7.6, 2.60), COL_ADOBE_LIGHT)
    b.box((0.0, 0.45, 6.16), (10.9, 7.9, 0.24), COL_STEEL_DARK)
    b.box((0.0, 0.65, 7.56), (10.0, 7.2, 2.56), COL_PLASTER_BLUE)
    b.box((0.0, 0.65, 8.88), (10.4, 7.6, 0.22), COL_ROOF_FLAT)
    rim_z = 9.24
    b.box((0.0, 0.65 - 3.70, rim_z), (10.5, 0.22, 0.52), COL_ROOF_RIM)
    b.box((0.0, 0.65 + 3.70, rim_z), (10.5, 0.22, 0.52), COL_ROOF_RIM)
    b.box((-5.15, 0.65, rim_z), (0.22, 7.50, 0.52), COL_ROOF_RIM)
    b.box((5.15, 0.65, rim_z), (0.22, 7.50, 0.52), COL_ROOF_RIM)
    b.box((0.0, front_3 + 0.04, 9.42), (5.2, 0.30, 0.78), COL_PSS_BLUE)
    b.box((0.0, front_3 - 0.13, 9.62), (4.8, 0.06, 0.14), COL_PSS_AMBER)
    for px in (-5.0, -1.75, 1.75, 5.0):
        b.box((px, front_2 + 0.04, 4.84), (0.30, 0.24, 2.52), COL_CONCRETE_LIGHT)
    for px in (-4.7, -1.65, 1.65, 4.7):
        b.box((px, front_3 + 0.04, 7.58), (0.28, 0.24, 2.48), COL_CONCRETE_LIGHT)

    # Ground-floor entrance with canopy and steps
    b.box((0.0, front_g - 0.04, 1.58), (2.20, 0.16, 2.55), COL_STEEL_DARK)
    b.box((-0.50, front_g - 0.12, 1.58), (0.88, 0.06, 2.30), COL_WINDOW_WARM)
    b.box((0.50, front_g - 0.12, 1.58), (0.88, 0.06, 2.30), COL_WINDOW_WARM)
    b.box((0.0, front_g - 0.16, 1.58), (0.10, 0.06, 2.30), COL_STEEL_DARK)
    b.box((0.0, -4.10, 0.13), (4.4, 0.80, 0.24), COL_CONCRETE_LIGHT)
    b.box((0.0, -4.45, 0.06), (4.4, 0.30, 0.14), COL_CONCRETE)
    b.box((0.0, -4.14, 3.08), (4.5, 1.25, 0.15), COL_RUST_ROOF, rot_deg=(7.0, 0.0, 0.0))
    for px in (-2.0, 2.0):
        b.box((px, -4.30, 1.62), (0.20, 0.20, 2.94), COL_STEEL_MID)
        b.box((px, -4.30, 0.32), (0.34, 0.34, 0.42), COL_CONCRETE_DARK)

    _front_window(b, -3.85, front_g, 1.85, 2.15, 1.50, COL_WINDOW_COOL, 2)
    _front_window(b, 3.85, front_g, 1.85, 2.15, 1.50, COL_WINDOW_WARM, 2)
    for wx, gc in ((-3.85, COL_WINDOW_WARM), (-1.28, COL_WINDOW_COOL), (1.28, COL_WINDOW_WARM), (3.85, COL_WINDOW_COOL)):
        _front_window(b, wx, front_2, 4.92, 1.32, 1.30, gc)
    for wx, gc in ((-3.35, COL_WINDOW_COOL), (-1.12, COL_WINDOW_WARM), (1.12, COL_WINDOW_COOL), (3.35, COL_WINDOW_WARM)):
        _front_window(b, wx, front_3, 7.66, 1.18, 1.26, gc)

    for face_x, side in ((-5.6, -1.0), (5.6, 1.0)):
        _side_window(b, face_x, side, -1.50, 1.85, 1.75, 1.28, COL_WINDOW_COOL)
        _side_window(b, face_x, side, 1.40, 1.85, 1.75, 1.28, COL_WINDOW_WARM)
    for face_x, side in ((-5.3, -1.0), (5.3, 1.0)):
        _side_window(b, face_x, side, -1.35, 4.92, 1.62, 1.22, COL_WINDOW_WARM)
        _side_window(b, face_x, side, 1.65, 4.92, 1.62, 1.22, COL_WINDOW_COOL)
    for face_x, side in ((-5.0, -1.0), (5.0, 1.0)):
        _side_window(b, face_x, side, -1.10, 7.63, 1.45, 1.18, COL_WINDOW_COOL)
        _side_window(b, face_x, side, 1.85, 7.63, 1.45, 1.18, COL_WINDOW_WARM)
    _back_window(b, -2.90, back, 7.66, 1.35, 1.20, COL_WINDOW_COOL)
    _back_window(b, 2.60, back, 1.85, 1.35, 1.15, COL_WINDOW_COOL)
    _back_window(b, -2.90, back, 4.92, 1.35, 1.15, COL_WINDOW_WARM)
    b.box((2.60, back + 0.06, 1.55), (1.10, 0.08, 2.30), COL_STEEL_MID)

    # Rooftop mechanical penthouse, water tank, mast with red beacon
    b.box((-1.90, 1.85, 9.56), (3.20, 2.40, 1.12), COL_CONCRETE_LIGHT)
    b.box((-1.90, 1.85, 10.16), (3.45, 2.65, 0.16), COL_STEEL_DARK)
    b.box((-1.90, 0.60, 9.62), (0.90, 0.10, 1.78), COL_STEEL_MID)
    b.cyl((2.70, 2.45, 9.98), 0.78, 0.78, 1.48, 12, COL_BLUE_TANK)
    b.cyl((2.70, 2.45, 10.76), 0.82, 0.70, 0.14, 12, COL_STEEL_DARK)
    b.cyl((4.30, -1.25, 10.10), 0.07, 0.04, 2.70, 8, COL_STEEL_LIGHT)
    b.box((4.30, -1.25, 10.80), (0.95, 0.09, 0.09), COL_PSS_AMBER)
    b.cyl((4.30, -1.25, 11.56), 0.15, 0.12, 0.22, 8, COL_RED_PAINT)
    return b.build_object(mat)


def _build_town_street_lamp(mat: bpy.types.Material) -> bpy.types.Object:
    """6m street lamp with arm reaching toward -Y (Godot +Z)."""
    b = MeshBuilder("TownStreetLamp")
    b.cyl((0.0, 0.0, 0.14), 0.32, 0.28, 0.28, 10, COL_CONCRETE_DARK)
    b.cyl((0.0, 0.0, 0.48), 0.20, 0.16, 0.42, 10, COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 2.95), 0.11, 0.075, 4.70, 8, COL_STEEL_MID)
    b.strut((0.0, 0.0, 5.28), (0.0, -0.82, 5.78), 0.06, COL_STEEL_MID)
    b.strut((0.0, 0.0, 4.86), (0.0, -0.62, 5.66), 0.035, COL_STEEL_DARK)
    b.box((0.0, -1.02, 5.74), (0.38, 0.66, 0.18), COL_STEEL_DARK)
    b.box((0.0, -1.16, 5.62), (0.28, 0.42, 0.06), COL_WINDOW_WARM)
    return b.build_object(mat)


def _build_town_water_tower(mat: bpy.types.Material) -> bpy.types.Object:
    """10m town water tower with braced legs, ladder and PSS banded tank."""
    b = MeshBuilder("TownWaterTower")
    feet = [(-1.85, -1.85), (1.85, -1.85), (1.85, 1.85), (-1.85, 1.85)]
    tops = [(-1.25, -1.25), (1.25, -1.25), (1.25, 1.25), (-1.25, 1.25)]
    for fx, fy in feet:
        b.box((fx, fy, 0.20), (0.85, 0.85, 0.40), COL_CONCRETE_DARK)
    for i in range(4):
        f0, f1 = feet[i], feet[(i + 1) % 4]
        t0, t1 = tops[i], tops[(i + 1) % 4]
        b.strut((f0[0], f0[1], 0.35), (t0[0], t0[1], 5.35), 0.12, COL_STEEL_MID)
        for z0, z1 in ((1.55, 3.25), (3.25, 5.20)):
            p0 = (f0[0] + (t0[0] - f0[0]) * (z0 / 5.35), f0[1] + (t0[1] - f0[1]) * (z0 / 5.35), z0)
            p1 = (f1[0] + (t1[0] - f1[0]) * (z1 / 5.35), f1[1] + (t1[1] - f1[1]) * (z1 / 5.35), z1)
            q0 = (f1[0] + (t1[0] - f1[0]) * (z0 / 5.35), f1[1] + (t1[1] - f1[1]) * (z0 / 5.35), z0)
            q1 = (f0[0] + (t0[0] - f0[0]) * (z1 / 5.35), f0[1] + (t0[1] - f0[1]) * (z1 / 5.35), z1)
            b.strut(p0, p1, 0.045, COL_STEEL_DARK)
            b.strut(q0, q1, 0.045, COL_STEEL_DARK)
        b.strut((t0[0], t0[1], 5.30), (t1[0], t1[1], 5.30), 0.06, COL_STEEL_DARK)

    b.cyl((0.0, 0.0, 5.42), 2.05, 2.05, 0.16, 16, COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 7.30), 2.15, 2.15, 3.40, 16, COL_TOWER_STEEL)
    b.cyl((0.0, 0.0, 6.55), 2.19, 2.19, 0.42, 16, COL_PSS_BLUE)
    b.cyl((0.0, 0.0, 6.20), 2.18, 2.18, 0.12, 16, COL_PSS_AMBER)
    b.cyl((0.0, 0.0, 9.42), 2.34, 0.14, 0.90, 16, COL_RUST_ROOF)
    b.cyl((0.0, 0.0, 10.05), 0.08, 0.05, 0.60, 6, COL_STEEL_LIGHT)

    # Ladder on front (-Y)
    for lx in (-0.32, 0.32):
        b.box((lx, -2.22, 5.15), (0.07, 0.07, 9.70), COL_STEEL_DARK)
    for rung in range(15):
        b.box((0.0, -2.22, 0.75 + float(rung) * 0.60), (0.64, 0.05, 0.05), COL_STEEL_LIGHT)
    return b.build_object(mat)


def _build_town_entrance_arch(mat: bpy.types.Material) -> bpy.types.Object:
    """9.8m wide town gate spanning the main street, clear opening 5.2m high."""
    b = MeshBuilder("TownEntranceArch")
    for sx in (-4.0, 4.0):
        b.box((sx, 0.0, -0.05), (1.15, 1.15, 1.00), COL_CONCRETE_DARK)
        b.box((sx, 0.0, 0.55), (0.95, 0.95, 0.22), COL_CONCRETE)
        b.box((sx, 0.0, 2.66), (0.70, 0.78, 4.10), COL_ADOBE)
        b.box((sx, 0.0, 0.92), (0.82, 0.90, 0.55), COL_ADOBE_RED)
        b.box((sx, 0.0, 4.88), (1.02, 1.06, 0.30), COL_CONCRETE_LIGHT)
        b.box((sx, 0.0, 5.14), (0.42, 0.46, 0.24), COL_PSS_AMBER)

    b.box((0.0, 0.0, 5.78), (9.70, 0.92, 0.92), COL_PSS_BLUE)
    b.box((0.0, 0.0, 5.25), (9.70, 0.96, 0.14), COL_STEEL_DARK)
    b.box((0.0, 0.0, 6.30), (10.10, 1.10, 0.20), COL_RUST_ROOF)
    b.box((0.0, -0.08, 6.42), (10.16, 1.16, 0.10), COL_RUST_DARK)
    b.box((0.0, -0.49, 5.80), (8.80, 0.08, 0.64), COL_CARD_CREAM)
    b.box((0.0, -0.53, 6.04), (8.20, 0.05, 0.10), COL_PSS_AMBER)
    for i in range(5):
        bx = -3.16 + float(i) * 1.58
        col = COL_PSS_AMBER if i % 2 == 0 else COL_CARD_CREAM
        b.box((bx, -0.54, 5.68), (0.92, 0.05, 0.30), col)
    for lx in (-3.3, 3.3):
        b.box((lx, -0.28, 5.20), (0.34, 0.34, 0.16), COL_WINDOW_WARM)
    return b.build_object(mat)


def _build_npc_base(
    name: str,
    shirt: tuple[float, float, float],
    pants: tuple[float, float, float],
    skin: tuple[float, float, float],
    hair: tuple[float, float, float],
    accent: tuple[float, float, float],
) -> MeshBuilder:
    """Builds a faceted low-poly townsperson body facing -Y (Godot +Z)."""
    b = MeshBuilder(name)
    for sx in (-0.13, 0.13):
        b.box((sx, 0.0, 0.08), (0.20, 0.32, 0.16), COL_STEEL_DARK)
        b.box((sx, 0.0, 0.48), (0.18, 0.22, 0.76), pants)
    b.box((0.0, 0.0, 0.88), (0.46, 0.27, 0.26), pants)
    b.tapered_box((0.0, 0.0, 1.25), (0.44, 0.25), (0.52, 0.28), 0.62, shirt)
    b.box((0.0, 0.0, 0.98), (0.47, 0.29, 0.08), COL_STEEL_DARK)
    b.box((0.0, -0.15, 0.98), (0.10, 0.04, 0.09), accent)
    for sx in (-0.32, 0.32):
        b.box((sx, 0.0, 1.27), (0.15, 0.18, 0.56), shirt, rot_deg=(0.0, 8.0 if sx > 0.0 else -8.0, 0.0))
        b.box((sx * 1.10, 0.0, 0.93), (0.13, 0.15, 0.18), skin)
    b.cyl((0.0, 0.0, 1.57), 0.08, 0.08, 0.12, 8, skin)
    b.box((0.0, -0.01, 1.74), (0.26, 0.25, 0.28), skin)
    b.box((0.0, 0.06, 1.86), (0.28, 0.20, 0.12), hair)
    b.box((0.0, 0.11, 1.74), (0.28, 0.08, 0.22), hair)
    b.box((0.0, -0.14, 1.70), (0.06, 0.06, 0.07), skin)
    for sx in (-0.065, 0.065):
        b.box((sx, -0.135, 1.79), (0.04, 0.03, 0.04), COL_STEEL_DARK)
    return b


def _build_town_earl(mat: bpy.types.Material) -> bpy.types.Object:
    """Earl: stocky garage mechanic in denim overalls, gray beard and a PSS cap."""
    b = _build_npc_base("TownEarl", COL_EARL_SHIRT, COL_EARL_DENIM, COL_SKIN_TAN, COL_HAIR_GRAY, COL_PSS_AMBER)
    b.box((0.0, -0.145, 1.27), (0.32, 0.04, 0.38), COL_EARL_DENIM)
    for sx in (-0.16, 0.16):
        b.box((sx, -0.145, 1.48), (0.07, 0.04, 0.22), COL_EARL_DENIM)
        b.box((sx, 0.145, 1.48), (0.07, 0.04, 0.22), COL_EARL_DENIM)
    b.box((0.0, -0.15, 1.68), (0.23, 0.07, 0.13), COL_HAIR_GRAY)
    b.box((0.0, -0.16, 1.74), (0.16, 0.05, 0.05), COL_HAIR_GRAY)
    b.box((0.0, 0.0, 1.92), (0.31, 0.28, 0.12), COL_PSS_BLUE)
    b.box((0.0, -0.18, 1.88), (0.27, 0.15, 0.04), COL_PSS_BLUE)
    b.box((0.0, -0.16, 1.92), (0.10, 0.04, 0.07), COL_PSS_AMBER)
    b.box((0.26, -0.02, 1.04), (0.12, 0.12, 0.16), COL_WOOD)
    b.box((0.30, -0.04, 0.94), (0.04, 0.04, 0.22), COL_STEEL_LIGHT)
    return b.build_object(mat)


def _build_town_rhonda(mat: bpy.types.Material) -> bpy.types.Object:
    """Rhonda: PSS dispatcher with navy jacket, headset, amber trim and clipboard."""
    b = _build_npc_base("TownRhonda", COL_RHONDA_JACKET, COL_RHONDA_PANTS, COL_SKIN_LIGHT, COL_HAIR_DARK, COL_PSS_AMBER)
    b.box((0.0, -0.15, 1.34), (0.46, 0.04, 0.09), COL_PSS_AMBER)
    b.box((0.0, -0.15, 1.10), (0.16, 0.04, 0.10), COL_PSS_CYAN)
    for sx in (-0.27, 0.27):
        b.box((sx, -0.02, 1.47), (0.15, 0.20, 0.10), COL_PSS_AMBER)
    b.box((0.0, 0.10, 1.82), (0.22, 0.16, 0.18), COL_HAIR_DARK)
    b.box((0.0, 0.19, 1.76), (0.13, 0.08, 0.13), COL_HAIR_DARK)
    b.box((0.0, 0.0, 1.90), (0.32, 0.28, 0.035), COL_STEEL_DARK)
    for sx in (-0.155, 0.155):
        b.box((sx, 0.0, 1.78), (0.05, 0.14, 0.16), COL_STEEL_DARK)
    b.box((0.155, -0.09, 1.74), (0.035, 0.14, 0.035), COL_STEEL_DARK)
    b.box((0.11, -0.15, 1.69), (0.06, 0.05, 0.05), COL_STEEL_MID)
    b.box((0.34, -0.16, 1.14), (0.05, 0.28, 0.36), COL_CARD_CREAM, rot_deg=(0.0, 8.0, 0.0))
    b.box((0.36, -0.18, 1.24), (0.04, 0.24, 0.06), COL_PSS_BLUE, rot_deg=(0.0, 8.0, 0.0))
    return b.build_object(mat)


def _build_town_villager_a(mat: bpy.types.Material) -> bpy.types.Object:
    """Townsperson A: wide-brim straw hat, red shirt and work trousers."""
    b = _build_npc_base("TownVillagerA", COL_VILLAGER_RED, COL_RUST_DARK, COL_SKIN_TAN, COL_HAIR_DARK, COL_CARD_CREAM)
    b.box((0.0, -0.15, 1.34), (0.44, 0.04, 0.30), COL_VILLAGER_CREAM)
    b.box((0.0, 0.0, 1.91), (0.30, 0.26, 0.05), COL_HAT_STRAW)
    b.box((0.0, 0.0, 1.97), (0.42, 0.40, 0.04), COL_HAT_STRAW)
    b.cyl((0.0, 0.0, 2.03), 0.17, 0.14, 0.14, 12, COL_HAT_STRAW)
    b.box((0.0, 0.0, 1.98), (0.31, 0.27, 0.035), COL_RUST_DARK)
    b.box((-0.30, 0.05, 1.12), (0.10, 0.24, 0.28), COL_WOOD)
    return b.build_object(mat)


def _build_town_villager_b(mat: bpy.types.Material) -> bpy.types.Object:
    """Townsperson B: green work apron, cream shirt and sun cap."""
    b = _build_npc_base("TownVillagerB", COL_VILLAGER_CREAM, COL_CONCRETE_DARK, COL_SKIN_LIGHT, COL_HAIR_DARK, COL_APRON_GREEN)
    b.box((0.0, -0.15, 1.14), (0.40, 0.04, 0.62), COL_APRON_GREEN)
    b.box((0.0, -0.16, 1.32), (0.20, 0.03, 0.12), COL_APRON_GREEN)
    b.box((0.0, -0.17, 1.12), (0.18, 0.03, 0.10), COL_CARD_CREAM)
    b.box((0.0, 0.0, 1.91), (0.31, 0.28, 0.11), COL_APRON_GREEN)
    b.box((0.0, -0.17, 1.88), (0.26, 0.14, 0.04), COL_APRON_GREEN)
    b.box((0.32, 0.0, 0.95), (0.16, 0.22, 0.26), COL_STEEL_MID)
    b.cyl((0.32, 0.0, 1.09), 0.09, 0.09, 0.04, 8, COL_PSS_CYAN)
    return b.build_object(mat)


def _build_town_bench(mat: bpy.types.Material) -> bpy.types.Object:
    """1.8m wooden slat bench with steel frame, seat front facing -Y."""
    b = MeshBuilder("TownBench")
    for sy in (-0.16, 0.0, 0.16):
        b.box((0.0, sy, 0.46), (1.72, 0.14, 0.06), COL_WOOD)
    for bz in (0.72, 0.90):
        b.box((0.0, 0.28, bz), (1.72, 0.06, 0.13), COL_WOOD, rot_deg=(-10.0, 0.0, 0.0))
    for sx in (-0.74, 0.74):
        b.box((sx, 0.06, 0.23), (0.08, 0.56, 0.08), COL_STEEL_DARK)
        b.box((sx, -0.18, 0.21), (0.08, 0.08, 0.42), COL_STEEL_DARK)
        b.box((sx, 0.24, 0.64), (0.08, 0.08, 0.74), COL_STEEL_DARK, rot_deg=(-10.0, 0.0, 0.0))
        b.box((sx, 0.0, 0.68), (0.07, 0.50, 0.06), COL_STEEL_DARK)
        b.box((sx, -0.20, 0.40), (0.10, 0.10, 0.08), COL_CONCRETE_DARK)
    return b.build_object(mat)


def _build_town_bin(mat: bpy.types.Material) -> bpy.types.Object:
    """Cylindrical street trash bin with PSS blue rim and amber band."""
    b = MeshBuilder("TownBin")
    b.cyl((0.0, 0.0, 0.08), 0.32, 0.32, 0.10, 12, COL_CONCRETE_DARK)
    b.cyl((0.0, 0.0, 0.46), 0.29, 0.31, 0.72, 12, COL_STEEL_MID)
    b.cyl((0.0, 0.0, 0.64), 0.315, 0.315, 0.06, 12, COL_PSS_AMBER)
    b.cyl((0.0, 0.0, 0.85), 0.33, 0.31, 0.08, 12, COL_PSS_BLUE)
    b.cyl((0.0, 0.0, 0.91), 0.25, 0.20, 0.06, 12, COL_STEEL_DARK)
    b.box((0.0, -0.30, 0.47), (0.20, 0.04, 0.14), COL_CARD_CREAM)
    for sx in (-0.31, 0.31):
        b.box((sx, 0.0, 0.72), (0.05, 0.12, 0.10), COL_STEEL_DARK)
    return b.build_object(mat)


def _build_town_crate(mat: bpy.types.Material) -> bpy.types.Object:
    """0.72m wooden supply crate with dark frame and PSS stencil."""
    b = MeshBuilder("TownCrate")
    b.box((0.0, 0.0, 0.36), (0.72, 0.72, 0.72), COL_WOOD)
    for sx in (-0.32, 0.32):
        for sy in (-0.32, 0.32):
            b.box((sx, sy, 0.36), (0.09, 0.09, 0.74), COL_RUST_DARK)
    for sz in (0.05, 0.67):
        b.box((0.0, -0.33, sz), (0.70, 0.05, 0.08), COL_RUST_DARK)
        b.box((0.0, 0.33, sz), (0.70, 0.05, 0.08), COL_RUST_DARK)
    b.box((0.0, -0.365, 0.36), (0.56, 0.025, 0.10), COL_RUST_DARK)
    b.box((0.0, -0.385, 0.45), (0.18, 0.02, 0.16), COL_PSS_AMBER)
    b.box((-0.20, -0.365, 0.36), (0.05, 0.025, 0.56), COL_STEEL_DARK)
    b.box((0.20, -0.365, 0.36), (0.05, 0.025, 0.56), COL_STEEL_DARK)
    return b.build_object(mat)


def _build_town_barrel(mat: bpy.types.Material) -> bpy.types.Object:
    """Steel oil barrel with dark hoops and PSS amber band."""
    b = MeshBuilder("TownBarrel")
    b.cyl((0.0, 0.0, 0.45), 0.29, 0.29, 0.86, 12, COL_BLUE_TANK)
    for bz in (0.16, 0.74):
        b.cyl((0.0, 0.0, bz), 0.305, 0.305, 0.055, 12, COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 0.50), 0.30, 0.30, 0.065, 12, COL_PSS_AMBER)
    b.cyl((0.0, 0.0, 0.90), 0.26, 0.24, 0.06, 12, COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 0.94), 0.08, 0.08, 0.04, 8, COL_STEEL_LIGHT)
    return b.build_object(mat)


def _build_town_bollard(mat: bpy.types.Material) -> bpy.types.Object:
    """Short reflective parking bollard."""
    b = MeshBuilder("TownBollard")
    b.box((0.0, 0.0, 0.07), (0.28, 0.28, 0.14), COL_CONCRETE_DARK)
    b.cyl((0.0, 0.0, 0.49), 0.085, 0.075, 0.76, 10, COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 0.73), 0.095, 0.092, 0.12, 10, COL_PSS_AMBER)
    b.cyl((0.0, 0.0, 0.89), 0.11, 0.07, 0.06, 10, COL_STEEL_MID)
    return b.build_object(mat)


def _build_town_picket_fence(mat: bpy.types.Material) -> bpy.types.Object:
    """3.6m whitewashed picket fence segment with posts and two rails."""
    b = MeshBuilder("TownPicketFence")
    for px in (-1.7, 0.0, 1.7):
        b.box((px, 0.0, 0.50), (0.11, 0.11, 1.0), COL_WOOD)
        b.box((px, 0.0, 1.03), (0.15, 0.15, 0.06), COL_RUST_DARK)
    for rz in (0.34, 0.68):
        b.box((0.0, 0.0, rz), (3.45, 0.07, 0.08), COL_FENCE_ALT)
    for i in range(12):
        px = -1.65 + float(i) * 0.30
        col = COL_FENCE_CREAM if i % 2 == 0 else COL_FENCE_ALT
        b.box((px, 0.0, 0.47), (0.13, 0.045, 0.74), col)
        b.tapered_box((px, 0.0, 0.88), (0.13, 0.045), (0.01, 0.01), 0.08, col)
    return b.build_object(mat)


def _build_town_flag_line(mat: bpy.types.Material) -> bpy.types.Object:
    """5.2m alley clothes/flag line with wooden poles, bunting and two hanging cloths."""
    b = MeshBuilder("TownFlagLine")
    for sx in (-2.6, 2.6):
        b.box((sx, 0.0, 0.08), (0.34, 0.34, 0.16), COL_CONCRETE_DARK)
        b.cyl((sx, 0.0, 1.66), 0.075, 0.055, 3.16, 8, COL_WOOD)
        b.cyl((sx, 0.0, 3.28), 0.10, 0.06, 0.08, 8, COL_STEEL_DARK)
    b.strut((-2.6, 0.0, 3.20), (2.6, 0.0, 3.20), 0.025, COL_STEEL_DARK, 6)
    flag_cols = (COL_PSS_AMBER, COL_PSS_BLUE, COL_CARD_CREAM, COL_RED_PAINT)
    for i in range(9):
        fx = -2.0 + float(i) * 0.50
        col = flag_cols[i % len(flag_cols)]
        b.tapered_box((fx, 0.0, 3.03), (0.26, 0.03), (0.02, 0.03), 0.28, col)
    b.box((-1.10, 0.0, 2.82), (0.56, 0.035, 0.70), COL_CARD_CREAM, rot_deg=(0.0, 4.0, 0.0))
    b.box((-1.10, -0.03, 2.96), (0.08, 0.05, 0.08), COL_WOOD)
    b.box((0.78, 0.0, 2.84), (0.50, 0.035, 0.66), COL_PLASTER_BLUE, rot_deg=(0.0, -5.0, 0.0))
    b.box((0.78, -0.03, 2.97), (0.08, 0.05, 0.08), COL_WOOD)
    return b.build_object(mat)


def _build_town_notice_board(mat: bpy.types.Material) -> bpy.types.Object:
    """Covered 1.4m town notice board with pinned paper notices, facing -Y."""
    b = MeshBuilder("TownNoticeBoard")
    for px in (-0.58, 0.58):
        b.box((px, 0.0, 0.92), (0.09, 0.09, 1.84), COL_WOOD)
    b.box((0.0, 0.0, 1.55), (1.42, 0.10, 0.88), COL_RUST_DARK)
    b.box((0.0, -0.065, 1.55), (1.22, 0.04, 0.70), COL_CARD_CREAM)
    b.box((0.0, -0.07, 1.86), (1.18, 0.035, 0.10), COL_PSS_BLUE)
    b.box((0.0, -0.03, 2.04), (1.62, 0.36, 0.08), COL_RUST_ROOF, rot_deg=(8.0, 0.0, 0.0))
    notes = [
        (-0.38, 1.68, 0.28, 0.24, COL_PSS_AMBER),
        (-0.04, 1.63, 0.34, 0.32, COL_CARD_CREAM),
        (0.34, 1.66, 0.26, 0.22, COL_PSS_CYAN),
        (-0.34, 1.35, 0.30, 0.20, COL_CARD_CREAM),
        (0.14, 1.34, 0.44, 0.18, COL_PSS_AMBER),
    ]
    for nx, nz, nw, nh, col in notes:
        b.box((nx, -0.09, nz), (nw, 0.025, nh), col)
        b.box((nx, -0.105, nz + 0.02), (nw * 0.55, 0.015, 0.035), COL_STEEL_DARK)
    return b.build_object(mat)


def _build_town_aframe_sign(mat: bpy.types.Material) -> bpy.types.Object:
    """A-frame sidewalk chalkboard sign for the town shop."""
    b = MeshBuilder("TownAFrameSign")
    b.box((0.0, -0.11, 0.50), (0.64, 0.055, 0.92), COL_WOOD, rot_deg=(-12.0, 0.0, 0.0))
    b.box((0.0, 0.11, 0.50), (0.64, 0.055, 0.92), COL_WOOD, rot_deg=(12.0, 0.0, 0.0))
    b.box((0.0, 0.0, 0.97), (0.70, 0.12, 0.07), COL_STEEL_DARK)
    b.box((0.0, -0.145, 0.55), (0.50, 0.03, 0.64), COL_GLASS_DARK, rot_deg=(-12.0, 0.0, 0.0))
    for i, (w, col) in enumerate(((0.34, COL_PSS_AMBER), (0.26, COL_CARD_CREAM), (0.38, COL_PSS_CYAN), (0.22, COL_CARD_CREAM))):
        b.box((0.0, -0.175, 0.78 - float(i) * 0.14), (w, 0.02, 0.055), col, rot_deg=(-12.0, 0.0, 0.0))
    return b.build_object(mat)


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = _ensure_landmark_material()

    builders = [
        _build_town_house_a,
        _build_town_house_b,
        _build_town_house_c,
        _build_town_shop,
        _build_town_office_a,
        _build_town_office_b,
        _build_town_street_lamp,
        _build_town_water_tower,
        _build_town_entrance_arch,
        _build_town_earl,
        _build_town_rhonda,
        _build_town_villager_a,
        _build_town_villager_b,
        _build_town_bench,
        _build_town_bin,
        _build_town_crate,
        _build_town_barrel,
        _build_town_bollard,
        _build_town_picket_fence,
        _build_town_flag_line,
        _build_town_notice_board,
        _build_town_aframe_sign,
    ]
    for fn in builders:
        obj = fn(mat)
        print(f"Built {obj.name}: verts={len(obj.data.vertices)} polys={len(obj.data.polygons)}")

    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )
    print(f"Exported town assets to {OUT_GLB}")


if __name__ == "__main__":
    main()
