#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for desert billboards and zonal decor assets.

Builds faceted vertex-colored roadside billboards and desert landmarks into:
- assets/models/desert_decor.glb

Meshes (billboard front faces -Y in Blender, i.e. +Z in Godot):
- BillboardPssSafety: PSS seismic alert billboard with wave emblem & top lamp hood
- BillboardEarlsShop: Earl's Garage & tuning billboard with wheel emblem
- BillboardGeoTecOld: Weathered GeoTec industrial notice board with slight lean
- DesertSkullBones: Bleached horned skull, ribs, and spine bones
- DesertDryWash: Low-profile cracked dry riverbed stone & gravel patch
- DesertAbandonedWreck: Sand-buried rusted frame & cab shell
- DesertBrokenPole: Snapped power pole base with fallen crossarm and wire stub
- DesertRoadMarker: Low wooden/amber PSS roadside trail post

Usage:
    blender -b --factory-startup --python tools/build_desert_decor_assets.py
"""

from __future__ import annotations

import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from build_pss_assets import (  # noqa: E402
    COL_CARD_CREAM,
    COL_CONCRETE,
    COL_CONCRETE_DARK,
    COL_PSS_AMBER,
    COL_PSS_BLUE,
    COL_PSS_CYAN,
    COL_RED_PAINT,
    COL_RUST_DARK,
    COL_RUST_ROOF,
    COL_SAND_WALL,
    COL_STEEL_DARK,
    COL_STEEL_MID,
    COL_WOOD,
    MeshBuilder,
    _ensure_landmark_material,
)

OUT_GLB = ROOT / "assets" / "models" / "desert_decor.glb"

COL_BONE_LIGHT = (0.86, 0.82, 0.72)
COL_BONE_MID = (0.74, 0.69, 0.58)
COL_WASH_SAND = (0.60, 0.51, 0.37)
COL_WASH_STONE = (0.48, 0.42, 0.33)
COL_WASH_CRACK = (0.32, 0.27, 0.21)
COL_SIGN_DARK = (0.14, 0.17, 0.21)
COL_EARL_BG = (0.28, 0.20, 0.15)
COL_GEOTEC_ORANGE = (0.84, 0.44, 0.14)
COL_GEOTEC_BG = (0.22, 0.24, 0.26)
COL_CERAMIC_CYAN = (0.44, 0.72, 0.76)

FONT_3X5: dict[str, tuple[str, ...]] = {
    "A": ("010", "101", "111", "101", "101"),
    "C": ("111", "100", "100", "100", "111"),
    "E": ("111", "100", "110", "100", "111"),
    "G": ("111", "100", "101", "101", "111"),
    "L": ("100", "100", "100", "100", "111"),
    "O": ("111", "101", "101", "101", "111"),
    "P": ("111", "101", "111", "100", "100"),
    "R": ("110", "101", "110", "101", "101"),
    "S": ("111", "100", "111", "001", "111"),
    "T": ("111", "010", "010", "010", "010"),
}


def _pixel_word(
    b: MeshBuilder,
    word: str,
    center: tuple[float, float, float],
    pixel_size: float,
    depth: float,
    col: tuple[float, float, float],
    rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    cols = len(word) * 4 - 1
    total_w = cols * pixel_size
    total_h = 5 * pixel_size
    mat_root = b._xform_mat(center, rot_deg)
    for idx, ch in enumerate(word):
        glyph = FONT_3X5.get(ch)
        if glyph is None:
            continue
        gx_off = idx * 4 * pixel_size - total_w * 0.5
        for ry, row in enumerate(glyph):
            gz = total_h * 0.5 - (ry + 0.5) * pixel_size
            for rx, bit in enumerate(row):
                if bit != "1":
                    continue
                gx = gx_off + (rx + 0.5) * pixel_size
                local_v = mat_root @ Vector((gx, 0.0, gz))
                b.box(
                    (local_v.x, local_v.y, local_v.z),
                    (pixel_size * 0.96, depth, pixel_size * 0.96),
                    col,
                    rot_deg=rot_deg,
                )


def _billboard_frame(
    b: MeshBuilder,
    width: float,
    height: float,
    board_z: float,
    lean_deg: float,
    post_col: tuple[float, float, float],
    board_col: tuple[float, float, float],
    trim_col: tuple[float, float, float],
) -> None:
    px = width * 0.34
    base_top = board_z - height * 0.30
    for sx in (-px, px):
        b.box((sx, 0.0, -0.25), (0.34, 0.34, 0.52), COL_CONCRETE_DARK)
        b.box((sx, 0.0, (board_z + height * 0.42) * 0.5 - 0.05), (0.16, 0.16, board_z + height * 0.42), post_col, rot_deg=(0.0, lean_deg, 0.0))
        b.strut((sx, 0.95, 0.0), (sx, 0.08, base_top), 0.065, post_col, segments=6)
    b.box((0.0, 0.08, board_z - height * 0.34), (width * 0.82, 0.12, 0.12), post_col, rot_deg=(0.0, lean_deg, 0.0))
    b.box((0.0, -0.02, board_z), (width, 0.16, height), COL_STEEL_DARK, rot_deg=(0.0, lean_deg, 0.0))
    b.box((0.0, -0.07, board_z), (width - 0.18, 0.08, height - 0.18), board_col, rot_deg=(0.0, lean_deg, 0.0))
    b.box((0.0, -0.10, board_z + height * 0.40), (width - 0.18, 0.06, height * 0.12), trim_col, rot_deg=(0.0, lean_deg, 0.0))
    b.box((0.0, -0.10, board_z - height * 0.40), (width - 0.18, 0.06, height * 0.08), trim_col, rot_deg=(0.0, lean_deg, 0.0))
    for lx in (-width * 0.28, width * 0.28):
        b.strut((lx, -0.05, board_z + height * 0.50), (lx, -0.58, board_z + height * 0.56), 0.035, COL_STEEL_MID, segments=5)
        b.box((lx, -0.60, board_z + height * 0.54), (0.30, 0.18, 0.09), COL_STEEL_DARK)
        b.box((lx, -0.60, board_z + height * 0.49), (0.24, 0.12, 0.04), COL_CARD_CREAM)


def _build_billboard_pss_safety(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("BillboardPssSafety")
    bz = 2.65
    _billboard_frame(b, 3.85, 2.05, bz, 0.0, COL_WOOD, COL_PSS_BLUE, COL_PSS_AMBER)
    # Seismic zig-zag trace across the lower field
    trace_pts = [
        (-1.45, -0.12, bz - 0.28),
        (-0.85, -0.12, bz - 0.28),
        (-0.60, -0.12, bz + 0.12),
        (-0.35, -0.12, bz - 0.54),
        (-0.10, -0.12, bz + 0.22),
        (0.15, -0.12, bz - 0.40),
        (0.42, -0.12, bz - 0.28),
        (1.45, -0.12, bz - 0.28),
    ]
    for i in range(len(trace_pts) - 1):
        b.strut(trace_pts[i], trace_pts[i + 1], 0.042, COL_PSS_CYAN, segments=4)
    _pixel_word(b, "PSS", (-0.65, -0.13, bz + 0.36), 0.11, 0.05, COL_CARD_CREAM)
    b.box((0.88, -0.12, bz + 0.34), (0.95, 0.05, 0.42), COL_PSS_AMBER)
    b.box((0.88, -0.14, bz + 0.34), (0.76, 0.04, 0.24), COL_RED_PAINT)
    return b.build_object(mat)


def _build_billboard_earls_shop(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("BillboardEarlsShop")
    bz = 2.55
    _billboard_frame(b, 3.65, 1.95, bz, 0.0, COL_WOOD, COL_EARL_BG, COL_RUST_ROOF)
    b.box((0.0, -0.11, bz - 0.05), (3.18, 0.04, 1.25), COL_SAND_WALL)
    _pixel_word(b, "EARL", (-0.36, -0.14, bz + 0.24), 0.105, 0.05, COL_RUST_DARK)
    # Minimal tire/wrench emblem on the right side
    b.cyl((1.10, -0.14, bz - 0.06), 0.34, 0.34, 0.08, 12, COL_STEEL_DARK, rot_deg=(90.0, 0.0, 0.0))
    b.cyl((1.10, -0.15, bz - 0.06), 0.19, 0.19, 0.09, 10, COL_PSS_AMBER, rot_deg=(90.0, 0.0, 0.0))
    b.box((-0.45, -0.14, bz - 0.36), (1.75, 0.04, 0.14), COL_RED_PAINT)
    return b.build_object(mat)


def _build_billboard_geotec_old(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("BillboardGeoTecOld")
    bz = 2.50
    _billboard_frame(b, 3.80, 1.95, bz, 3.8, COL_RUST_DARK, COL_GEOTEC_BG, COL_GEOTEC_ORANGE)
    _pixel_word(b, "GEOTEC", (0.0, -0.14, bz + 0.16), 0.088, 0.05, COL_CARD_CREAM, rot_deg=(0.0, 3.8, 0.0))
    b.hazard_stripes((0.0, -0.13, bz - 0.44), "x", 3.1, 0.26, 0.04, 7)
    return b.build_object(mat)


def _build_desert_skull_bones(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("DesertSkullBones")
    # Sloped gravel/sand anchor mound extending downward so outer edges never float on dunes
    b.cyl((0.0, 0.0, -0.05), 1.35, 1.05, 0.20, 8, COL_WASH_SAND)
    b.box((0.0, 0.12, 0.24), (0.44, 0.62, 0.30), COL_BONE_LIGHT, rot_deg=(10.0, -6.0, 18.0))
    b.box((0.04, -0.26, 0.17), (0.26, 0.34, 0.20), COL_BONE_MID, rot_deg=(6.0, -6.0, 18.0))
    # Dark eye sockets so the bleached skull reads clearly even on pale alkali salt flats
    for side in (-1.0, 1.0):
        b.box((0.18 * side, 0.02, 0.25), (0.12, 0.16, 0.14), COL_WASH_CRACK, rot_deg=(10.0, -6.0, 18.0))
        b.strut((0.15 * side, 0.26, 0.32), (0.58 * side, 0.46, 0.50), 0.072, COL_BONE_LIGHT, segments=6)
        b.strut((0.58 * side, 0.46, 0.50), (0.76 * side, 0.18, 0.72), 0.042, COL_BONE_MID, segments=5)
    for idx, off in enumerate((-0.56, -0.28, 0.34, 0.62)):
        b.strut((off, -0.46 + idx * 0.15, 0.08), (off + 0.32, -0.06 + idx * 0.14, 0.22), 0.052, COL_BONE_LIGHT, segments=5)
    b.strut((-0.72, 0.42, 0.10), (0.24, 0.68, 0.13), 0.065, COL_BONE_MID, segments=6)
    return b.build_object(mat)


def _build_desert_dry_wash(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("DesertDryWash")
    # Tapered oval gravel/silt wash lenses whose thick skirt embeds cleanly into rolling dunes
    for ox, oy, r_bot, r_top, ang in [
        (-1.75, -0.22, 1.55, 1.15, 14.0),
        (0.05, 0.08, 1.85, 1.38, -8.0),
        (1.80, -0.10, 1.50, 1.10, 20.0),
    ]:
        b.cyl((ox, oy, -0.07), r_bot, r_top, 0.22, 7, COL_WASH_SAND, rot_deg=(0.0, 0.0, ang))
    for cx, cy, r_bot, r_top, ang in [
        (-1.45, -0.16, 1.05, 0.88, 16.0),
        (0.15, 0.12, 1.25, 1.04, -10.0),
        (1.62, -0.08, 1.00, 0.84, 24.0),
    ]:
        b.cyl((cx, cy, 0.04), r_bot, r_top, 0.05, 7, COL_WASH_CRACK, rot_deg=(0.0, 0.0, ang))
    for rx, ry, rr in [
        (-2.45, 0.85, 0.28),
        (-1.25, -0.96, 0.26),
        (0.55, 0.96, 0.30),
        (2.30, -0.84, 0.28),
        (-0.25, 0.80, 0.22),
        (1.60, 0.95, 0.24),
        (-0.75, 0.08, 0.18),
        (0.95, -0.22, 0.20),
    ]:
        b.cyl((rx, ry, rr * 0.42), rr, rr * 0.70, rr * 0.90, 6, COL_WASH_STONE)
    return b.build_object(mat)


def _build_desert_abandoned_wreck(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("DesertAbandonedWreck")
    # Tilted rusted truck chassis, cab shell, sunken axle, sand drift
    rot = (4.0, -7.0, 12.0)
    b.cyl((-0.1, 0.0, 0.06), 1.85, 1.35, 0.14, 8, COL_WASH_SAND)
    b.box((0.0, 0.0, 0.42), (1.68, 3.35, 0.46), COL_RUST_DARK, rot_deg=rot)
    b.box((0.0, -0.15, 0.92), (1.52, 1.35, 0.68), COL_RUST_ROOF, rot_deg=rot)
    b.box((0.0, -0.84, 0.92), (1.28, 0.10, 0.44), COL_SIGN_DARK, rot_deg=rot)
    b.box((0.0, 1.05, 0.70), (1.54, 1.25, 0.34), COL_STEEL_MID, rot_deg=rot)
    b.box((0.0, -1.25, 0.56), (1.42, 0.92, 0.08), COL_RUST_ROOF, rot_deg=(24.0, -7.0, 12.0))
    for wx in (-0.82, 0.82):
        b.cyl((wx, 1.05, 0.26), 0.34, 0.34, 0.24, 8, COL_CONCRETE_DARK, rot_deg=(0.0, 90.0, 12.0))
    return b.build_object(mat)


def _build_desert_broken_pole(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("DesertBrokenPole")
    # Snapped wooden power pole stump + fallen upper half & crossarm + insulators
    b.cyl((0.0, 0.0, 0.03), 0.75, 0.52, 0.08, 7, COL_WASH_SAND)
    b.cyl((0.0, 0.0, 1.15), 0.17, 0.14, 2.35, 7, COL_WOOD, rot_deg=(4.0, -5.0, 0.0))
    b.box((0.0, 0.0, 2.28), (0.28, 0.22, 0.18), COL_BONE_MID, rot_deg=(12.0, 18.0, 0.0))
    b.strut((-0.10, 0.08, 2.15), (-0.18, 2.35, 0.22), 0.125, COL_WOOD, segments=7)
    b.box((-0.18, 2.05, 0.32), (1.75, 0.12, 0.12), COL_WOOD, rot_deg=(8.0, 16.0, -14.0))
    for ix in (-0.75, 0.0, 0.75):
        b.cyl((-0.18 + ix * 0.94, 2.05 - ix * 0.22, 0.44), 0.06, 0.04, 0.16, 6, COL_CERAMIC_CYAN)
    b.strut((-0.12, 0.10, 2.20), (0.65, 1.65, 0.06), 0.022, COL_STEEL_DARK, segments=4)
    return b.build_object(mat)


def _build_desert_road_marker(mat: bpy.types.Material) -> bpy.types.Object:
    b = MeshBuilder("DesertRoadMarker")
    # Compact weathered trail marker post with angled directional plate & amber reflector
    b.cyl((0.0, 0.0, 0.05), 0.32, 0.24, 0.10, 7, COL_CONCRETE)
    b.box((0.0, 0.0, 0.78), (0.14, 0.14, 1.56), COL_WOOD)
    b.box((0.08, -0.02, 1.30), (0.78, 0.06, 0.26), COL_PSS_BLUE, rot_deg=(0.0, 0.0, 6.0))
    b.box((0.18, -0.06, 1.30), (0.48, 0.04, 0.12), COL_PSS_AMBER, rot_deg=(0.0, 0.0, 6.0))
    b.box((0.0, -0.09, 0.88), (0.14, 0.03, 0.20), COL_GEOTEC_ORANGE)
    return b.build_object(mat)


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = _ensure_landmark_material()
    for builder in (
        _build_billboard_pss_safety,
        _build_billboard_earls_shop,
        _build_billboard_geotec_old,
        _build_desert_skull_bones,
        _build_desert_dry_wash,
        _build_desert_abandoned_wreck,
        _build_desert_broken_pole,
        _build_desert_road_marker,
    ):
        builder(mat)

    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )
    print(f"Exported desert decor assets -> {OUT_GLB}")


if __name__ == "__main__":
    main()
