#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 3 (#38) Canyon Gorge (M4) & Mesa Cave (M2) assets.

Updates:
- assets/models/source/canyon_mesa.blend: clean Blender workbench with all Phase 3 rock/arch/cave models.
- assets/models/canyon_props.glb: adds CanyonWallRidge, CanyonWallLedge, CanyonNaturalArch;
  preserves BuggyArmorPlates, CanyonRockBarricade, RockShelfPlate, CanyonWallPillar.
- assets/models/mission_landmarks.glb: upgrades CaveCliffArch and adds MesaCliffWing, CanyonScreeBed;
  preserves all other mission & story assets.

Usage:
    blender -b --factory-startup --python tools/build_canyon_assets.py
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_pss_assets as pss  # noqa: E402
import build_story_assets as story  # noqa: E402

CANYON_GLB = ROOT / "assets" / "models" / "canyon_props.glb"
CANYON_SOURCE_BLEND = ROOT / "assets" / "models" / "source" / "canyon_mesa.blend"

# Layered desert sandstone / red mesa / canyon slate palette (sRGB, matched to DesertTrack terrain).
COL_MESA_CAP = (0.78, 0.48, 0.28)
COL_MESA_RED = (0.64, 0.32, 0.18)
COL_MESA_RUST = (0.52, 0.25, 0.15)
COL_MESA_DARK = (0.37, 0.19, 0.12)
COL_CAVE_INNER = (0.14, 0.09, 0.08)
COL_SCREE_TAN = (0.72, 0.50, 0.31)
COL_SCREE_OCHRE = (0.59, 0.38, 0.23)
COL_SAND_BED = (0.68, 0.47, 0.28)


class CanyonMeshBuilder(story.StoryMeshBuilder):
    """Stratified canyon wall, sculpted sandstone arch, and scree debris builders."""

    def rock_slab(
        self,
        center: tuple[float, float, float],
        bot_xy: tuple[float, float],
        top_xy: tuple[float, float],
        height: float,
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
        warp_seed: int = 0,
        warp_amp: float = 0.22,
    ) -> None:
        """Stratified faceted sandstone block with subtle organic vertex perturbation."""
        sx_b, sy_b = bot_xy
        sx_t, sy_t = top_xy
        hw_b, hd_b = sx_b * 0.5, sy_b * 0.5
        hw_t, hd_t = sx_t * 0.5, sy_t * 0.5
        hh = height * 0.5
        rng = random.Random(warp_seed + 901)
        xform = self._xform_mat(center, rot_deg)
        raw_pts = [
            (-hw_b, -hd_b, -hh),
            (hw_b, -hd_b, -hh),
            (hw_b, hd_b, -hh),
            (-hw_b, hd_b, -hh),
            (-hw_t, -hd_t, hh),
            (hw_t, -hd_t, hh),
            (hw_t, hd_t, hh),
            (-hw_t, hd_t, hh),
        ]
        verts = []
        for idx, (vx, vy, vz) in enumerate(raw_pts):
            if warp_amp > 0.0:
                vx += rng.uniform(-warp_amp, warp_amp) * (1.0 if idx < 4 else 0.75)
                vy += rng.uniform(-warp_amp, warp_amp) * (1.0 if idx < 4 else 0.75)
                vz += rng.uniform(-warp_amp * 0.35, warp_amp * 0.35)
            verts.append(self.bm.verts.new(xform @ Vector((vx, vy, vz))))
        faces = [
            (0, 1, 2, 3),
            (4, 7, 6, 5),
            (0, 4, 5, 1),
            (1, 5, 6, 2),
            (2, 6, 7, 3),
            (3, 7, 4, 0),
        ]
        for fverts in faces:
            self._tag_face(self.bm.faces.new([verts[i] for i in fverts]), color, 0)

    def strata_stack(
        self,
        base_center_xy: tuple[float, float],
        base_z: float,
        layers: list[tuple[tuple[float, float], tuple[float, float], float, tuple[float, float, float], tuple[float, float], tuple[float, float, float]]],
        seed_base: int = 100,
    ) -> None:
        """Stacks recessed sandstone strata layers seamlessly into terrain."""
        z_cur = base_z
        for idx, (bot_xy, top_xy, h, col, off_xy, rot_deg) in enumerate(layers):
            cx = base_center_xy[0] + off_xy[0]
            cy = base_center_xy[1] + off_xy[1]
            self.rock_slab(
                (cx, cy, z_cur + h * 0.5),
                bot_xy,
                top_xy,
                h,
                col,
                rot_deg=rot_deg,
                warp_seed=seed_base + idx * 17,
                warp_amp=min(bot_xy[0], bot_xy[1]) * 0.055,
            )
            z_cur += h * 0.88


def _build_canyon_wall_ridge(mat: bpy.types.Material) -> bpy.types.Object:
    """22m stratified sandstone canyon wall & scree base (replaces isolated cylinders). Base minz=-2.2."""
    b = CanyonMeshBuilder("CanyonWallRidge")

    # Left buttress massif
    b.strata_stack(
        (-5.8, 0.2),
        -2.2,
        [
            ((11.5, 9.6), (10.2, 8.5), 4.6, COL_MESA_RUST, (0.0, 0.0), (0.0, 0.0, 6.0)),
            ((9.6, 7.8), (8.4, 6.8), 4.2, COL_MESA_RED, (0.2, 0.5), (0.0, 2.0, -4.0)),
            ((7.8, 6.2), (6.5, 5.1), 4.0, COL_MESA_DARK, (0.3, 0.9), (0.0, -2.0, 8.0)),
            ((6.1, 4.7), (4.6, 3.6), 3.4, COL_MESA_CAP, (-0.1, 1.1), (0.0, 0.0, 3.0)),
        ],
        seed_base=11,
    )
    # Center-right taller crag shelf slightly recessed to create an organic canyon wall pocket
    b.strata_stack(
        (4.6, 0.8),
        -2.2,
        [
            ((13.0, 9.8), (11.4, 8.6), 4.9, COL_MESA_DARK, (0.0, 0.0), (0.0, 0.0, -7.0)),
            ((10.8, 8.0), (9.5, 7.0), 4.6, COL_MESA_RED, (-0.2, 0.4), (0.0, -2.5, 5.0)),
            ((8.8, 6.4), (7.4, 5.4), 4.4, COL_MESA_RUST, (0.1, 0.8), (0.0, 1.5, -5.0)),
            ((6.9, 4.9), (5.0, 3.8), 3.9, COL_MESA_CAP, (-0.2, 1.0), (0.0, 0.0, 9.0)),
        ],
        seed_base=57,
    )
    # Bridging center strata & stepped scree talus apron along canyon-facing edge (-Y)
    b.rock_slab((-0.6, 1.0, 2.2), (10.5, 7.8), (8.6, 6.4), 9.2, COL_MESA_RED, rot_deg=(0.0, 1.5, 2.0), warp_seed=91, warp_amp=0.35)
    for sx, sy, w, d, h, col, rz in [
        (-8.2, -3.5, 5.4, 3.4, 2.4, COL_SCREE_TAN, 14.0),
        (-2.5, -3.2, 6.0, 3.8, 2.9, COL_SCREE_OCHRE, -10.0),
        (3.8, -3.4, 5.8, 3.5, 2.6, COL_SCREE_TAN, 21.0),
        (9.0, -3.0, 4.6, 3.0, 2.2, COL_MESA_RUST, -18.0),
    ]:
        b.rock_slab((sx, sy, -0.7 + h * 0.35), (w, d), (w * 0.62, d * 0.58), h, col, rot_deg=(4.0, 0.0, rz), warp_seed=int(abs(sx) * 7), warp_amp=0.18)

    return b.build_dual_object(mat)


def _build_canyon_wall_ledge(mat: bpy.types.Material) -> bpy.types.Object:
    """Stepped sandstone wall shelf/pocket & talus boulders along gorge sides. Base minz=-1.8."""
    b = CanyonMeshBuilder("CanyonWallLedge")

    b.strata_stack(
        (0.0, 0.2),
        -1.8,
        [
            ((11.6, 7.4), (10.2, 6.4), 3.0, COL_MESA_RUST, (0.0, 0.0), (0.0, 0.0, 5.0)),
            ((9.4, 5.6), (8.0, 4.8), 2.2, COL_MESA_RED, (-0.2, 0.4), (0.0, -1.5, -4.0)),
            ((6.8, 4.1), (5.6, 3.4), 1.6, COL_MESA_CAP, (-0.3, 0.6), (0.0, 0.0, 3.0)),
        ],
        seed_base=143,
    )
    # Flanking low scree rocks at front & side toe
    for bx, by, bw, bd, bh, col, rz in [
        (-4.8, -2.5, 3.6, 2.8, 1.7, COL_SCREE_OCHRE, 24.0),
        (4.5, -2.3, 3.9, 2.9, 1.9, COL_SCREE_TAN, -16.0),
        (0.2, -3.2, 4.4, 2.4, 1.2, COL_SCREE_TAN, 8.0),
    ]:
        b.rock_slab((bx, by, -0.4 + bh * 0.35), (bw, bd), (bw * 0.58, bd * 0.56), bh, col, rot_deg=(6.0, 0.0, rz), warp_seed=int(abs(bx) * 13 + 7), warp_amp=0.14)

    return b.build_dual_object(mat)


def _build_canyon_natural_arch(mat: bpy.types.Material) -> bpy.types.Object:
    """Natural eroded sandstone arch spanning 14m clear drive width and ~8.8m height clearance. Base minz=-2.4."""
    b = CanyonMeshBuilder("CanyonNaturalArch")

    # Massive left (-X) and right (+X) sandstone abutment piers keeping X in [-7.2, +7.2] clear below Z=8.4m
    for side in (-1.0, 1.0):
        px = side * 10.2
        b.strata_stack(
            (px, 0.0),
            -3.4,
            [
                ((6.6, 7.4), (5.6, 6.2), 5.4, COL_MESA_DARK, (0.0, 0.0), (0.0, 0.0, side * 8.0)),
                ((5.5, 6.0), (5.0, 5.3), 4.2, COL_MESA_RED, (-side * 0.5, 0.1), (0.0, -side * 5.0, -side * 4.0)),
                ((5.2, 5.1), (4.6, 4.4), 3.4, COL_MESA_RUST, (-side * 1.1, -0.1), (0.0, -side * 10.0, side * 5.0)),
            ],
            seed_base=210 if side < 0 else 280,
        )
        # Inner toe scree shoulder outside +-7.4m driving lane
        b.rock_slab((side * 8.2, -1.8, 0.2), (3.6, 3.8), (2.4, 2.6), 2.8, COL_SCREE_OCHRE, rot_deg=(4.0, side * 8.0, side * 18.0), warp_seed=330 + int(side * 9), warp_amp=0.16)

    # Eroded sandstone bridge span arched over Z=8.8..12.8m
    span_segs = [
        ((-5.8, 0.0, 9.2), (5.6, 4.5), (5.2, 4.0), 2.8, COL_MESA_RED, (0.0, -14.0, 3.0)),
        ((-2.0, 0.1, 10.2), (5.2, 4.1), (4.8, 3.7), 2.6, COL_MESA_RUST, (0.0, -6.0, -2.0)),
        ((2.0, 0.0, 10.2), (5.2, 4.1), (4.8, 3.7), 2.6, COL_MESA_RED, (0.0, 6.0, 2.0)),
        ((5.8, -0.1, 9.2), (5.6, 4.5), (5.2, 4.0), 2.8, COL_MESA_DARK, (0.0, 14.0, -3.0)),
    ]
    for idx, (cen, bxy, txy, h, col, rot) in enumerate(span_segs):
        b.rock_slab(cen, bxy, txy, h, col, rot_deg=rot, warp_seed=410 + idx * 19, warp_amp=0.18)

    # Weather-carved capstones crowning the arch bridge
    b.rock_slab((-0.8, 0.0, 11.7), (10.8, 3.6), (8.6, 2.9), 1.9, COL_MESA_CAP, rot_deg=(0.0, 2.0, 1.5), warp_seed=490, warp_amp=0.15)
    b.rock_slab((4.2, -0.1, 11.2), (6.4, 3.4), (5.0, 2.7), 1.6, COL_MESA_RUST, rot_deg=(0.0, -4.0, -4.0), warp_seed=512, warp_amp=0.14)

    return b.build_dual_object(mat)


def _build_cave_cliff_arch(mat: bpy.types.Material) -> bpy.types.Object:
    """Organic red mesa cliff alcove & deep cleft for M2 EggClutch.
    Keeps inner pocket (X in [-6.4,+6.4], Y in [-2,+9], Z in [0..5.2]) clear for EggClutch & CaveCollapseRock.
    """
    b = CanyonMeshBuilder("CaveCliffArch")

    # Left (-X) and Right (+X) stepped red mesa cliff shoulders flaring naturally into hillside
    for side in (-1.0, 1.0):
        # Inner cave cheek walls framing the SLAB_REST_LOCAL opening (~13.5m clear width)
        b.strata_stack(
            (side * 10.2, 3.6),
            -2.4,
            [
                ((7.8, 12.6), (7.0, 11.4), 4.8, COL_MESA_DARK, (0.0, 0.0), (0.0, 0.0, side * 6.0)),
                ((7.4, 11.8), (6.6, 10.4), 4.6, COL_MESA_RED, (side * 0.4, 0.8), (0.0, -side * 3.0, -side * 4.0)),
                ((7.0, 10.8), (6.0, 9.2), 4.2, COL_MESA_RUST, (side * 0.7, 1.4), (0.0, side * 2.0, side * 3.0)),
                ((6.2, 9.2), (4.9, 7.6), 3.4, COL_MESA_CAP, (side * 1.0, 1.8), (0.0, 0.0, 0.0)),
            ],
            seed_base=610 if side < 0 else 660,
        )
        # Outer stepped wings blending cave out to +-20m into mesa flanks
        b.strata_stack(
            (side * 16.5, 7.2),
            -2.4,
            [
                ((9.2, 13.5), (8.2, 11.8), 4.6, COL_MESA_RUST, (0.0, 0.0), (0.0, 0.0, side * 14.0)),
                ((8.0, 11.4), (6.8, 9.6), 4.4, COL_MESA_RED, (-side * 0.4, 0.8), (0.0, -side * 4.0, side * 8.0)),
                ((6.4, 9.2), (5.0, 7.4), 3.6, COL_MESA_CAP, (-side * 0.8, 1.5), (0.0, 0.0, -side * 5.0)),
            ],
            seed_base=710 if side < 0 else 760,
        )

    # Dark inner cave chamber backwall (+Y = 9.5..15m, height capped under red roof) & stepped mesa spine
    b.rock_slab((0.0, 11.4, 3.6), (16.4, 5.8), (14.4, 5.0), 10.0, COL_CAVE_INNER, rot_deg=(4.0, 0.0, 0.0), warp_seed=810, warp_amp=0.22)
    b.strata_stack(
        (0.0, 17.0),
        -2.8,
        [
            ((28.0, 14.5), (25.5, 12.8), 6.0, COL_MESA_DARK, (0.0, 0.0), (0.0, 0.0, 2.0)),
            ((25.0, 12.8), (22.5, 11.0), 5.4, COL_MESA_RED, (0.0, 0.6), (0.0, 0.0, -2.0)),
            ((21.5, 10.8), (18.5, 8.8), 4.8, COL_MESA_RUST, (0.0, 1.2), (0.0, 0.0, 1.5)),
            ((17.0, 8.4), (13.6, 6.6), 3.8, COL_MESA_CAP, (0.0, 1.8), (0.0, 0.0, 0.0)),
        ],
        seed_base=840,
    )

    # Thick overhanging sandstone roof slabs overlapping cleanly back into mesa spine above Z=8.4m
    b.rock_slab((0.0, 6.6, 9.8), (18.2, 13.6), (16.0, 11.6), 3.4, COL_MESA_RED, rot_deg=(-4.0, 0.0, 0.0), warp_seed=880, warp_amp=0.25)
    b.rock_slab((-2.4, 7.6, 12.2), (15.6, 11.2), (12.4, 9.2), 3.2, COL_MESA_RUST, rot_deg=(0.0, 2.0, -4.0), warp_seed=895, warp_amp=0.24)
    b.rock_slab((2.8, 8.2, 13.6), (14.2, 10.2), (10.8, 8.0), 2.8, COL_MESA_CAP, rot_deg=(0.0, -3.0, 5.0), warp_seed=910, warp_amp=0.20)
    # Recessed lower brow rocks framing the cave mouth top corner shoulders
    for bx, rotz in [(-6.4, 16.0), (6.4, -16.0)]:
        b.rock_slab((bx, 0.8, 7.6), (4.8, 5.2), (3.8, 4.4), 2.8, COL_MESA_RUST, rot_deg=(-8.0, 0.0, rotz), warp_seed=930 + int(bx * 5), warp_amp=0.18)

    return b.build_dual_object(mat)


def _build_mesa_cliff_wing(mat: bpy.types.Material) -> bpy.types.Object:
    """Stepped red sandstone mesa spur flanking the cave entrance & mesa foot. Base minz=-2.2."""
    b = CanyonMeshBuilder("MesaCliffWing")

    b.strata_stack(
        (0.0, 0.0),
        -2.2,
        [
            ((18.0, 11.2), (16.0, 9.8), 4.6, COL_MESA_RUST, (0.0, 0.0), (0.0, 0.0, 4.0)),
            ((15.2, 9.4), (13.2, 8.0), 4.2, COL_MESA_RED, (-0.4, 0.6), (0.0, 2.5, -5.0)),
            ((12.4, 7.6), (10.2, 6.2), 3.8, COL_MESA_DARK, (0.5, 1.1), (0.0, -2.0, 6.0)),
            ((9.4, 5.8), (7.2, 4.5), 3.2, COL_MESA_CAP, (-0.2, 1.4), (0.0, 0.0, -2.0)),
        ],
        seed_base=960,
    )
    # Eroded red boulders spilling forward at toe of cliff wing
    for sx, sy, w, d, h, rz in [(-5.8, -4.6, 4.4, 3.0, 1.8, 22.0), (0.6, -4.8, 5.0, 3.2, 2.0, -14.0), (6.2, -4.2, 4.0, 2.8, 1.6, 31.0)]:
        b.rock_slab((sx, sy, -0.5 + h * 0.35), (w, d), (w * 0.56, d * 0.55), h, COL_SCREE_OCHRE, rot_deg=(5.0, 0.0, rz), warp_seed=990 + int(abs(sx) * 7), warp_amp=0.14)

    return b.build_dual_object(mat)


def _build_canyon_scree_bed(mat: bpy.types.Material) -> bpy.types.Object:
    """Dry rocky canyon wash / scree cobbles: natural angular bank talus and flat pebbles on terrain. Origin Z=0."""
    b = CanyonMeshBuilder("CanyonScreeBed")
    rng = random.Random(3030)

    # Angular bank talus stones lining both wash rims (|X| in [2.1..4.1], seated deep to Z=-0.25m)
    for i in range(24):
        side = -1.0 if i % 2 == 0 else 1.0
        sy = -5.6 + (float(i) / 23.0) * 11.2 + rng.uniform(-0.30, 0.30)
        sx = side * rng.uniform(2.05, 4.05)
        bw = rng.uniform(0.75, 1.95)
        bd = rng.uniform(0.70, 1.65)
        bh = rng.uniform(0.36, 0.78)
        col = COL_SCREE_TAN if i % 3 == 0 else (COL_SCREE_OCHRE if i % 3 == 1 else COL_MESA_RUST)
        b.rock_slab(
            (sx, sy, -0.22 + bh * 0.42),
            (bw, bd),
            (bw * 0.56, bd * 0.54),
            bh,
            col,
            rot_deg=(rng.uniform(-8, 8), rng.uniform(-8, 8), rng.uniform(0, 180)),
            warp_seed=1100 + i,
            warp_amp=0.10,
        )

    # Sparse low flat stream-bed cobbles tucked smoothly into sand (top Z <= 0.04m for smooth driving)
    for j in range(14):
        px = rng.uniform(-1.75, 1.75)
        py = rng.uniform(-5.4, 5.4)
        pw = rng.uniform(0.35, 0.75)
        pd = rng.uniform(0.32, 0.68)
        col = COL_SCREE_OCHRE if j % 2 == 0 else COL_SCREE_TAN
        b.rock_slab((px, py, -0.05), (pw, pd), (pw * 0.68, pd * 0.66), 0.16, col, rot_deg=(0.0, 0.0, rng.uniform(0, 180)), warp_seed=1200 + j, warp_amp=0.04)

    return b.build_dual_object(mat)


def _build_source_workbench() -> None:
    """Saves organized Phase 3 assets to assets/models/source/canyon_mesa.blend."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = pss._ensure_landmark_material()

    builders = [
        ("CanyonWallRidge", _build_canyon_wall_ridge, Vector((-26.0, 0.0, 0.0))),
        ("CanyonWallLedge", _build_canyon_wall_ledge, Vector((0.0, 0.0, 0.0))),
        ("CanyonNaturalArch", _build_canyon_natural_arch, Vector((26.0, 0.0, 0.0))),
        ("CaveCliffArch", _build_cave_cliff_arch, Vector((-18.0, 28.0, 0.0))),
        ("MesaCliffWing", _build_mesa_cliff_wing, Vector((18.0, 28.0, 0.0))),
        ("CanyonScreeBed", _build_canyon_scree_bed, Vector((0.0, 15.0, 0.0))),
    ]
    for _name, fn, pos in builders:
        obj = fn(mat)
        obj.location = pos

    CANYON_SOURCE_BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(CANYON_SOURCE_BLEND))


def main() -> None:
    _build_source_workbench()
    story._rebuild_dual_pack(
        CANYON_GLB,
        {
            "CanyonWallRidge": _build_canyon_wall_ridge,
            "CanyonWallLedge": _build_canyon_wall_ledge,
            "CanyonNaturalArch": _build_canyon_natural_arch,
        },
    )
    story._rebuild_dual_pack(
        pss.LANDMARKS_GLB,
        {
            "CaveCliffArch": _build_cave_cliff_arch,
            "MesaCliffWing": _build_mesa_cliff_wing,
            "CanyonScreeBed": _build_canyon_scree_bed,
        },
    )
    print("Built Phase 3 (#38) Canyon Gorge & Mesa Cave assets cleanly (canyon_mesa.blend + canyon_props.glb + mission_landmarks.glb).")


if __name__ == "__main__":
    main()
