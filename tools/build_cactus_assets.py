#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for low-poly desert cacti.

Builds faceted vertex-colored cacti into:
- assets/models/desert_cactus.glb

Meshes:
- CactusSaguaroTall: 4.6 m ribbed saguaro with two raised arms and pale crown flowers
- CactusSaguaroArm: 3.2 m ribbed saguaro with one arm and a weathered base
- CactusBarrel: 0.9 m ribbed barrel cactus with spines and a pink flower crown

Usage:
    blender -b --factory-startup --python tools/build_cactus_assets.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from build_pss_assets import MeshBuilder, _ensure_landmark_material  # noqa: E402

OUT_GLB = ROOT / "assets" / "models" / "desert_cactus.glb"

# Sonoran desert cactus palette (sRGB, matches the shared vertex-color desert look).
COL_CACTUS_DARK = (0.20, 0.34, 0.19)
COL_CACTUS_MID = (0.28, 0.45, 0.24)
COL_CACTUS_BODY = (0.33, 0.50, 0.27)
COL_CACTUS_LIGHT = (0.44, 0.58, 0.32)
COL_CACTUS_RIB = (0.50, 0.63, 0.38)
COL_CACTUS_SPINE = (0.88, 0.82, 0.64)
COL_CACTUS_FLOWER = (0.90, 0.90, 0.74)
COL_CACTUS_FLOWER_CORE = (0.96, 0.78, 0.32)
COL_BARREL_FLOWER = (0.86, 0.34, 0.40)
COL_BARREL_FLOWER_LIGHT = (0.96, 0.52, 0.56)


def _blob(
    b: MeshBuilder,
    center: tuple[float, float, float],
    radius: float,
    color: tuple[float, float, float],
    scale: tuple[float, float, float] = (1.0, 1.0, 1.0),
    subdivisions: int = 1,
) -> None:
    mat = Matrix.Translation(Vector(center)) @ Matrix.Diagonal(
        (radius * scale[0], radius * scale[1], radius * scale[2], 1.0)
    )
    res = bmesh.ops.create_icosphere(b.bm, subdivisions=subdivisions, radius=1.0, matrix=mat)
    b._tag_new_faces(res["verts"], color)


def _ribbed_column(
    b: MeshBuilder,
    cx: float,
    cy: float,
    base_z: float,
    height: float,
    r_bot: float,
    r_top: float,
    ribs: int,
    col: tuple[float, float, float],
    rib_col: tuple[float, float, float],
    cap_col: tuple[float, float, float],
) -> None:
    """Faceted tapered cactus trunk with raised vertical ribs and a soft top cap."""
    b.cyl((cx, cy, base_z + height * 0.5), r_bot, r_top, height, 10, col)
    for i in range(ribs):
        ang = math.tau * (float(i) + 0.5) / float(ribs)
        prev: tuple[float, float, float] | None = None
        for step in (0.03, 0.36, 0.70, 0.97):
            radius = r_bot + (r_top - r_bot) * step + 0.012
            point = (
                cx + math.cos(ang) * radius,
                cy + math.sin(ang) * radius,
                base_z + height * step,
            )
            if prev is not None:
                b.strut(prev, point, 0.052, rib_col, segments=4)
            prev = point
    b.cyl(
        (cx, cy, base_z + height - 0.02),
        r_top * 1.04,
        r_top * 0.66,
        0.16,
        10,
        cap_col,
    )


def _spine_clusters(
    b: MeshBuilder,
    cx: float,
    cy: float,
    base_z: float,
    height: float,
    r_bot: float,
    r_top: float,
    rows: int,
    per_row: int,
    col: tuple[float, float, float],
) -> None:
    for row in range(rows):
        t = (float(row) + 0.5) / float(rows)
        radius = r_bot + (r_top - r_bot) * t
        z = base_z + height * t
        phase = 0.5 if row % 2 == 0 else 0.0
        for i in range(per_row):
            ang = math.tau * (float(i) + phase) / float(per_row)
            root = (
                cx + math.cos(ang) * (radius - 0.02),
                cy + math.sin(ang) * (radius - 0.02),
                z,
            )
            tip = (
                cx + math.cos(ang) * (radius + 0.11),
                cy + math.sin(ang) * (radius + 0.11),
                z + 0.035,
            )
            b.strut(root, tip, 0.014, col, segments=4)


def _crown_flowers(
    b: MeshBuilder,
    cx: float,
    cy: float,
    z: float,
    ring_r: float,
    petals: int,
    petal_col: tuple[float, float, float],
    core_col: tuple[float, float, float],
) -> None:
    for i in range(petals):
        ang = math.tau * float(i) / float(petals)
        _blob(
            b,
            (cx + math.cos(ang) * ring_r, cy + math.sin(ang) * ring_r, z),
            0.075,
            petal_col,
            scale=(1.25, 1.25, 0.55),
        )
    _blob(b, (cx, cy, z + 0.03), 0.06, core_col, scale=(1.0, 1.0, 0.8))


def _build_cactus_saguaro_tall() -> bpy.types.Object:
    b = MeshBuilder("CactusSaguaroTall")
    # Root flare and main ribbed trunk.
    b.cyl((0.0, 0.0, 0.04), 0.52, 0.40, 0.30, 10, COL_CACTUS_DARK)
    _ribbed_column(b, 0.0, 0.0, 0.16, 4.40, 0.40, 0.30, 8, COL_CACTUS_BODY, COL_CACTUS_RIB, COL_CACTUS_LIGHT)
    _spine_clusters(b, 0.0, 0.0, 0.30, 3.95, 0.39, 0.31, 5, 8, COL_CACTUS_SPINE)
    _crown_flowers(b, 0.0, 0.0, 4.58, 0.09, 5, COL_CACTUS_FLOWER, COL_CACTUS_FLOWER_CORE)

    # Right arm: horizontal elbow then a tall ribbed column.
    b.cyl((0.56, 0.0, 2.62), 0.19, 0.19, 0.76, 8, COL_CACTUS_BODY, rot_deg=(0.0, 90.0, 0.0))
    _blob(b, (0.94, 0.0, 2.62), 0.22, COL_CACTUS_BODY)
    _ribbed_column(b, 0.96, 0.0, 2.56, 1.58, 0.19, 0.16, 6, COL_CACTUS_BODY, COL_CACTUS_RIB, COL_CACTUS_LIGHT)
    _spine_clusters(b, 0.96, 0.0, 2.72, 1.24, 0.19, 0.17, 3, 6, COL_CACTUS_SPINE)
    _crown_flowers(b, 0.96, 0.0, 4.14, 0.06, 4, COL_CACTUS_FLOWER, COL_CACTUS_FLOWER_CORE)

    # Left arm: lower and slightly shorter.
    b.cyl((-0.54, 0.0, 1.98), 0.18, 0.18, 0.66, 8, COL_CACTUS_BODY, rot_deg=(0.0, 90.0, 0.0))
    _blob(b, (-0.87, 0.0, 1.98), 0.21, COL_CACTUS_BODY)
    _ribbed_column(b, -0.89, 0.0, 1.92, 1.10, 0.18, 0.15, 6, COL_CACTUS_BODY, COL_CACTUS_RIB, COL_CACTUS_LIGHT)
    _spine_clusters(b, -0.89, 0.0, 2.06, 0.84, 0.18, 0.16, 3, 6, COL_CACTUS_SPINE)
    _crown_flowers(b, -0.89, 0.0, 3.02, 0.05, 4, COL_CACTUS_FLOWER, COL_CACTUS_FLOWER_CORE)
    return b.build_object(_ensure_landmark_material())


def _build_cactus_saguaro_arm() -> bpy.types.Object:
    b = MeshBuilder("CactusSaguaroArm")
    # Older saguaro with a wider, sun-bleached base and a single arm.
    b.cyl((0.0, 0.0, 0.05), 0.48, 0.37, 0.32, 9, COL_CACTUS_DARK)
    b.cyl((0.0, 0.0, 0.24), 0.37, 0.34, 0.24, 9, COL_CACTUS_MID)
    _ribbed_column(b, 0.0, 0.0, 0.26, 2.94, 0.34, 0.25, 7, COL_CACTUS_BODY, COL_CACTUS_RIB, COL_CACTUS_LIGHT)
    _spine_clusters(b, 0.0, 0.0, 0.40, 2.56, 0.33, 0.26, 4, 7, COL_CACTUS_SPINE)
    _crown_flowers(b, 0.0, 0.0, 3.18, 0.08, 4, COL_CACTUS_FLOWER, COL_CACTUS_FLOWER_CORE)

    b.cyl((-0.50, 0.0, 1.72), 0.17, 0.17, 0.64, 8, COL_CACTUS_BODY, rot_deg=(0.0, 90.0, 0.0))
    _blob(b, (-0.80, 0.0, 1.72), 0.20, COL_CACTUS_BODY)
    _ribbed_column(b, -0.82, 0.0, 1.66, 1.16, 0.17, 0.14, 5, COL_CACTUS_BODY, COL_CACTUS_RIB, COL_CACTUS_LIGHT)
    _spine_clusters(b, -0.82, 0.0, 1.80, 0.88, 0.17, 0.15, 3, 5, COL_CACTUS_SPINE)
    _crown_flowers(b, -0.82, 0.0, 2.82, 0.05, 4, COL_CACTUS_FLOWER, COL_CACTUS_FLOWER_CORE)
    return b.build_object(_ensure_landmark_material())


def _build_cactus_barrel() -> bpy.types.Object:
    b = MeshBuilder("CactusBarrel")
    # Three tapered ribbed bands make a squat barrel silhouette.
    b.cyl((0.0, 0.0, 0.14), 0.30, 0.38, 0.30, 12, COL_CACTUS_MID)
    b.cyl((0.0, 0.0, 0.44), 0.38, 0.36, 0.30, 12, COL_CACTUS_BODY)
    b.cyl((0.0, 0.0, 0.68), 0.36, 0.26, 0.22, 12, COL_CACTUS_LIGHT)

    profile = (
        (0.02, 0.30),
        (0.14, 0.38),
        (0.44, 0.38),
        (0.68, 0.34),
        (0.80, 0.26),
    )
    for i in range(12):
        ang = math.tau * (float(i) + 0.5) / 12.0
        prev: tuple[float, float, float] | None = None
        for z, radius in profile:
            point = (math.cos(ang) * (radius + 0.01), math.sin(ang) * (radius + 0.01), z)
            if prev is not None:
                b.strut(prev, point, 0.040, COL_CACTUS_RIB, segments=4)
            prev = point

    # Spine clusters and the bright flower crown.
    _spine_clusters(b, 0.0, 0.0, 0.10, 0.62, 0.37, 0.29, 3, 12, COL_CACTUS_SPINE)
    b.cyl((0.0, 0.0, 0.82), 0.24, 0.20, 0.10, 10, COL_CACTUS_LIGHT)
    _crown_flowers(b, 0.0, 0.0, 0.89, 0.11, 6, COL_BARREL_FLOWER, COL_CACTUS_FLOWER_CORE)
    _blob(b, (0.0, 0.0, 0.90), 0.07, COL_BARREL_FLOWER_LIGHT, scale=(1.0, 1.0, 0.6))
    return b.build_object(_ensure_landmark_material())


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = _ensure_landmark_material()

    builders = [
        _build_cactus_saguaro_tall,
        _build_cactus_saguaro_arm,
        _build_cactus_barrel,
    ]
    for fn in builders:
        obj = fn()
        print(f"Built {obj.name}: verts={len(obj.data.vertices)} polys={len(obj.data.polygons)}")

    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )
    print(f"Exported cactus assets to {OUT_GLB}")


if __name__ == "__main__":
    main()
