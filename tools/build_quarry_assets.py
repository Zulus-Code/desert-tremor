#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 5 (#38) Western Quarry & Matriarch Nest assets.

Updates:
- assets/models/source/quarry_nest.blend: clean Blender workbench with all Phase 5 quarry models.
- assets/models/quarry_nest.glb: upgrades MatriarchNest, MatriarchNestCollapsed, NestCocoon,
  QuarryRockWall, and adds QuarryCoverSlab.
- assets/models/mission_landmarks.glb: adds QuarryExcavator, QuarryConveyorTrestle, QuarryFloodlight;
  preserves GeoTecMobileLab, QuarryRubble, and all earlier story/campaign landmarks.

Usage:
    blender -b --factory-startup --python tools/build_quarry_assets.py
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_canyon_assets as canyon  # noqa: E402
import build_pss_assets as pss  # noqa: E402
import build_story_assets as story  # noqa: E402

QUARRY_GLB = ROOT / "assets" / "models" / "quarry_nest.glb"
LANDMARKS_GLB = ROOT / "assets" / "models" / "mission_landmarks.glb"
QUARRY_SOURCE_BLEND = ROOT / "assets" / "models" / "source" / "quarry_nest.blend"

# Western open-pit quarry & Matriarch nest palette (sRGB, matched to M6 slate terrain).
COL_SLATE_DARK = (0.19, 0.19, 0.21)
COL_SLATE_MID = (0.29, 0.28, 0.29)
COL_SLATE_LIGHT = (0.40, 0.39, 0.38)
COL_OVERBURDEN_TAN = (0.49, 0.37, 0.26)
COL_CONCRETE_PAD = (0.42, 0.42, 0.41)
COL_CONCRETE_RAMP = (0.34, 0.33, 0.33)
COL_CHITIN_DARK = (0.22, 0.12, 0.11)
COL_CHITIN_VEIN = (0.38, 0.18, 0.13)
COL_CAVE_VOID = (0.08, 0.06, 0.07)
COL_BIO_GLOW = (1.0, 0.42, 0.14)
COL_RUST_HEAVY = (0.48, 0.23, 0.13)
COL_RUST_DARK = (0.32, 0.17, 0.11)
COL_EXCAVATOR_YELLOW = (0.78, 0.56, 0.16)
COL_HAZARD_AMBER = (0.94, 0.68, 0.16)
COL_LAMP_HALOGEN = (1.0, 0.90, 0.62)


class QuarryMeshBuilder(canyon.CanyonMeshBuilder):
    """Stratified slate quarry benches, chitinous nest vault, cover pad, and heavy industrial props."""

    def bench_ledge(
        self,
        center: tuple[float, float, float],
        bot_xy: tuple[float, float],
        top_xy: tuple[float, float],
        height: float,
        color: tuple[float, float, float],
        warp_seed: int = 0,
    ) -> None:
        """Cut quarry rock bench face with crisp excavation strata and light natural fracture."""
        self.rock_slab(
            center,
            bot_xy,
            top_xy,
            height,
            color,
            rot_deg=(0.0, 0.0, 0.0),
            warp_seed=warp_seed,
            warp_amp=min(bot_xy[0], bot_xy[1]) * 0.032,
        )


def _ensure_nest_glow_material() -> bpy.types.Material:
    mat = bpy.data.materials.get("NestBioGlow")
    if mat is None:
        mat = bpy.data.materials.new(name="NestBioGlow")
    if not mat.use_nodes:
        mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    if "Base Color" in bsdf.inputs:
        bsdf.inputs["Base Color"].default_value = (1.0, 0.42, 0.14, 1.0)
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.36, 0.10, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 3.0
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.30
    return mat


def _build_quarry_rock_wall(mat: bpy.types.Material) -> bpy.types.Object:
    """3-tier stepped open-pit quarry wall bench (~17.6m wide x 9.6m deep x 11.4m tall). Base minz=-2.4."""
    b = QuarryMeshBuilder("QuarryRockWall")

    # Lower blasted quarry face with slight vertical blast-hole ribs (-Y faces pit floor)
    b.bench_ledge((0.0, 0.6, -0.35), (17.8, 8.8), (16.4, 7.2), 4.1, COL_SLATE_DARK, warp_seed=11)
    for rx in (-6.0, -2.1, 2.2, 5.9):
        b.rock_slab((rx, -3.2, 0.25), (2.4, 1.8), (1.7, 1.1), 3.6, COL_SLATE_MID, rot_deg=(-8.0, 0.0, rx * 1.4), warp_seed=30 + int(rx * 3), warp_amp=0.14)

    # Mid flat haulage / drill bench recessed back +1.5m into slope + rusted iron safety rail stakes
    b.bench_ledge((0.0, 1.8, 2.9), (16.0, 6.6), (14.4, 5.2), 3.6, COL_SLATE_MID, warp_seed=22)
    b.box((0.0, -0.75, 4.72), (12.8, 0.16, 0.10), COL_RUST_HEAVY)
    for px in (-6.0, -3.0, 0.0, 3.0, 6.0):
        b.cyl((px, -0.75, 4.45), 0.07, 0.06, 0.85, 6, COL_RUST_DARK)
    b.cyl((-6.0, -0.75, 4.92), 0.09, 0.07, 0.22, 6, COL_HAZARD_AMBER)
    b.cyl((6.0, -0.75, 4.92), 0.09, 0.07, 0.22, 6, COL_HAZARD_AMBER)

    # Upper quarry cut wall & weathered sandy overburden caprock
    b.bench_ledge((-0.6, 2.9, 5.9), (13.6, 4.8), (11.2, 3.8), 3.4, COL_SLATE_LIGHT, warp_seed=33)
    b.rock_slab((0.5, 3.2, 8.0), (11.0, 3.8), (8.6, 2.9), 1.8, COL_OVERBURDEN_TAN, warp_seed=44, warp_amp=0.16)

    # Toe scree rubble along the pit wall foot
    for sx, sy, bw, bh, rz in [(-5.4, -3.9, 2.3, 1.2, 18.0), (-0.8, -4.1, 2.8, 1.35, -14.0), (4.7, -3.7, 2.4, 1.15, 29.0)]:
        b.rock_slab((sx, sy, -0.45 + bh * 0.4), (bw, bw * 0.72), (bw * 0.56, bw * 0.44), bh, COL_SLATE_MID, rot_deg=(6.0, 0.0, rz), warp_seed=70 + int(abs(sx) * 7), warp_amp=0.12)

    return b.build_dual_object(mat)


def _build_matriarch_nest(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Organic Matriarch Nest cavern integrated seamlessly into the north stepped quarry cliff.

    Opens toward -Y (Godot +Z when yaw=0); back massif extends into +Y=3..13m to weld into
    north quarry rim terrain & flanking QuarryRockWall benches. Base sunk to Z=-2.4.
    """
    b = QuarryMeshBuilder("MatriarchNest")

    # Broad quarry cliff massif spine backing the nest into the northern pit wall (+Y)
    b.strata_stack(
        (0.0, 9.6),
        -2.4,
        [
            ((23.0, 12.6), (20.8, 10.8), 4.6, COL_SLATE_DARK, (0.0, 0.0), (0.0, 0.0, 2.0)),
            ((20.2, 10.6), (17.8, 8.8), 4.2, COL_SLATE_MID, (0.2, 0.9), (0.0, 0.0, -2.5)),
            ((17.0, 8.4), (14.2, 6.6), 3.6, COL_SLATE_LIGHT, (-0.3, 1.6), (0.0, 0.0, 1.5)),
            ((13.6, 6.2), (10.6, 4.8), 2.4, COL_OVERBURDEN_TAN, (0.0, 2.1), (0.0, 0.0, 0.0)),
        ],
        seed_base=110,
    )

    # Terraced quarry side flanks hugging the cavern arch (-/+X = 5.4..10.2m)
    for side in (-1.0, 1.0):
        b.strata_stack(
            (side * 7.8, 2.2),
            -2.4,
            [
                ((7.8, 9.8), (6.8, 8.4), 4.2, COL_SLATE_DARK, (0.0, 0.0), (0.0, side * 5.0, side * 9.0)),
                ((7.0, 8.6), (5.8, 7.0), 3.6, COL_SLATE_MID, (side * 0.4, 0.9), (0.0, -side * 4.0, -side * 6.0)),
                ((5.6, 6.8), (4.4, 5.2), 2.6, COL_SLATE_LIGHT, (side * 0.8, 1.5), (0.0, 0.0, side * 3.0)),
            ],
            seed_base=210 if side < 0 else 260,
        )
        # Organic chitinous arch ribs bursting through the rock cliff jambs
        for k, (dy, rz_in, s_col) in enumerate([(-2.2, 22.0, COL_CHITIN_DARK), (-0.4, 14.0, COL_CHITIN_VEIN), (1.3, 8.0, COL_CHITIN_DARK)]):
            b.rock_slab(
                (side * (4.15 + k * 0.22), dy, 2.45),
                (2.1, 1.75),
                (1.45, 1.35),
                4.9 - k * 0.3,
                s_col,
                rot_deg=(-10.0, -side * (16.0 - k * 3.0), side * rz_in),
                warp_seed=320 + k * 19 + (0 if side < 0 else 50),
                warp_amp=0.14,
            )

    # Overhanging vaulted quarry rock brow + chitinous crown spanning the maw
    b.rock_slab((0.0, 3.2, 6.4), (14.4, 9.2), (12.0, 7.4), 2.8, COL_SLATE_MID, rot_deg=(-5.0, 0.0, 0.0), warp_seed=410, warp_amp=0.18)
    b.rock_slab((-2.4, 2.4, 7.9), (10.2, 6.8), (8.0, 5.2), 2.4, COL_SLATE_LIGHT, rot_deg=(0.0, 3.0, -5.0), warp_seed=420, warp_amp=0.16)
    b.rock_slab((2.6, 2.8, 8.3), (9.6, 6.4), (7.4, 4.8), 2.2, COL_OVERBURDEN_TAN, rot_deg=(0.0, -4.0, 6.0), warp_seed=430, warp_amp=0.15)
    # Central chitin keystones at cavern arch lip
    for kx, kz, rdeg in [(-2.3, 4.95, 20.0), (0.0, 5.35, 0.0), (2.3, 4.95, -20.0)]:
        b.rock_slab((kx, -1.65, kz), (2.9, 3.2), (2.2, 2.4), 1.9, COL_CHITIN_VEIN, rot_deg=(-12.0, rdeg, 0.0), warp_seed=450 + int(kx * 7), warp_amp=0.12)

    # Dark deep maw throat backwall (+Y=5.2m) + floor chitin spill + torn quarry fence stubs
    b.rock_slab((0.0, 4.8, 2.3), (10.4, 3.4), (9.0, 2.8), 5.6, COL_CAVE_VOID, warp_seed=480, warp_amp=0.14)
    b.rock_slab((0.0, -1.4, -0.55), (9.8, 6.6), (8.4, 5.6), 1.1, COL_SLATE_DARK, warp_seed=490, warp_amp=0.08)
    for tx, ty, rot_z in [(-3.9, -3.5, 22.0), (3.7, -3.7, -18.0)]:
        b.box((tx, ty, 0.65), (0.12, 0.12, 1.55), COL_RUST_HEAVY, rot_deg=(-16.0, rot_z, 0.0))
        b.box((tx + (0.45 if tx < 0 else -0.45), ty - 0.12, 1.05), (1.05, 0.07, 0.08), COL_HAZARD_AMBER, rot_deg=(0.0, -14.0 if tx < 0 else 14.0, 0.0))

    # Glowing bioluminescent sacs/organs recessed inside maw throat (Surface 1 -> NestBioGlow)
    for gx, gy, gz, rad in [
        (-1.75, 2.6, 1.85, 0.62),
        (1.65, 2.7, 2.05, 0.58),
        (0.05, 3.1, 2.95, 0.72),
        (-0.85, 1.95, 0.92, 0.42),
        (1.15, 2.15, 0.86, 0.44),
    ]:
        b.sphere((gx, gy, gz), rad, COL_BIO_GLOW, scale=(1.15, 0.85, 1.35), subdivisions=2, emissive=True)
    # Bioluminescent fissure veins along throat mouth edges
    for vx, vy, vz, ry in [(-2.6, 0.9, 2.2, 18.0), (2.5, 1.1, 2.4, -22.0)]:
        b.box((vx, vy, vz), (0.16, 1.85, 0.24), COL_BIO_GLOW, rot_deg=(12.0, ry, 0.0), emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_matriarch_nest_collapsed(mat: bpy.types.Material) -> bpy.types.Object:
    """Thermobaric-collapsed Matriarch Nest caved into the north quarry cliff. Matches MatriarchNest footprint."""
    b = QuarryMeshBuilder("MatriarchNestCollapsed")
    rng = random.Random(715)

    # Surviving blown-out back quarry rim cliff & shattered side abutments
    b.strata_stack(
        (0.0, 9.8),
        -2.4,
        [
            ((22.4, 11.8), (19.6, 9.8), 4.2, COL_SLATE_DARK, (0.0, 0.0), (0.0, 0.0, -2.0)),
            ((19.0, 9.6), (15.8, 7.6), 3.6, COL_SLATE_MID, (-0.3, 0.8), (0.0, 0.0, 3.0)),
            ((14.4, 7.0), (11.2, 5.2), 2.1, COL_SLATE_LIGHT, (0.2, 1.4), (0.0, 0.0, -1.5)),
            ((11.6, 5.4), (8.6, 4.0), 1.4, COL_OVERBURDEN_TAN, (-0.2, 1.8), (0.0, 0.0, 2.0)),
        ],
        seed_base=510,
    )
    for side in (-1.0, 1.0):
        b.strata_stack(
            (side * 8.1, 2.4),
            -2.4,
            [
                ((7.4, 9.2), (6.2, 7.6), 3.4, COL_SLATE_DARK, (0.0, 0.0), (0.0, side * 4.0, side * 12.0)),
                ((6.2, 7.4), (4.8, 5.6), 2.4, COL_SLATE_MID, (side * 0.3, 0.8), (0.0, 0.0, -side * 8.0)),
            ],
            seed_base=560 if side < 0 else 590,
        )

    # Collapsed roof blockage sealing the cavern mouth completely in scorched rock & chitin shards
    b.rock_slab((0.0, 1.6, 0.65), (12.4, 8.8), (9.2, 6.2), 3.8, COL_CAVE_VOID, rot_deg=(5.0, -3.0, 4.0), warp_seed=610, warp_amp=0.28)
    for i in range(14):
        ang = rng.uniform(-1.35, 1.35)
        dist = rng.uniform(1.0, 5.6)
        bx = math.sin(ang) * dist * 1.45
        by = -0.2 + math.cos(ang) * dist * 0.65
        bw = rng.uniform(1.8, 3.6)
        bd = rng.uniform(1.4, 2.8)
        bh = rng.uniform(0.9, 2.1)
        col = COL_CAVE_VOID if i % 3 == 0 else (COL_SLATE_DARK if i % 2 == 0 else COL_CHITIN_DARK)
        b.rock_slab(
            (bx, by, 0.35 + bh * 0.32),
            (bw, bd),
            (bw * 0.58, bd * 0.56),
            bh,
            col,
            rot_deg=(rng.uniform(-22.0, 22.0), rng.uniform(-18.0, 18.0), rng.uniform(-40.0, 40.0)),
            warp_seed=640 + i * 13,
            warp_amp=0.14,
        )
    # Bent twisted steel beams jutting out of the caved-in heap
    b.box((-2.2, -2.4, 0.95), (3.4, 0.18, 0.20), COL_RUST_DARK, rot_deg=(14.0, 24.0, -18.0))
    b.box((2.4, -1.9, 1.15), (2.9, 0.18, 0.20), COL_RUST_HEAVY, rot_deg=(-12.0, -19.0, 26.0))

    return b.build_dual_object(mat)


def _build_nest_cocoon(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Bioluminescent chitinous Graboid cocoon sac on fractured quarry slate cradle. Base minz=-0.45."""
    b = QuarryMeshBuilder("NestCocoon")

    # Slate rock cradle + satellite pods
    b.rock_slab((0.0, 0.0, 0.05), (3.0, 2.8), (2.3, 2.1), 1.0, COL_SLATE_DARK, warp_seed=710, warp_amp=0.14)
    for sx, sy, sr in [(-0.85, -0.55, 0.38), (0.92, -0.42, 0.34), (-0.25, 0.95, 0.42)]:
        b.sphere((sx, sy, 0.62), sr, COL_CHITIN_VEIN, scale=(0.95, 0.95, 1.35), subdivisions=1)

    # Pulsing glowing egg sac (Surface 1) wrapped in 6 vertical armored chitin ribs (Surface 0)
    b.sphere((0.0, 0.0, 1.68), 0.88, COL_BIO_GLOW, scale=(0.96, 0.96, 1.38), subdivisions=2, emissive=True)
    for i in range(6):
        ang = i * (math.tau / 6.0) + 0.25
        rx = math.cos(ang) * 0.72
        ry = math.sin(ang) * 0.72
        b.rock_slab(
            (rx, ry, 1.55),
            (0.54, 0.36),
            (0.28, 0.20),
            2.25,
            COL_CHITIN_DARK if i % 2 == 0 else COL_CHITIN_VEIN,
            rot_deg=(0.0, 0.0, math.degrees(ang)),
            warp_seed=730 + i * 11,
            warp_amp=0.05,
        )

    return b.build_dual_object(mat, glow_mat)


def _build_quarry_cover_slab(mat: bpy.types.Material) -> bpy.types.Object:
    """Solid concrete/bedrock machinery cover pad (10.6x7.2m, deck Z=0.40m) for Blind Burrower cover. Base minz=-0.95."""
    b = QuarryMeshBuilder("QuarryCoverSlab")

    # Deep bedrock foundation shoulder + drive-on beveled apron (all-side 20 deg climb)
    b.rock_slab((0.0, 0.0, -0.35), (11.2, 7.8), (9.8, 6.4), 1.25, COL_SLATE_DARK, warp_seed=805, warp_amp=0.09)
    b.tapered_box((0.0, 0.0, 0.22), (10.6, 7.2), (8.9, 5.7), 0.42, COL_CONCRETE_RAMP)
    b.box((0.0, 0.0, 0.41), (8.6, 5.4, 0.08), COL_CONCRETE_PAD)

    # Amber/dark-steel hazard edge strips leaving drive lanes completely flush
    for sy in (-2.62, 2.62):
        b.box((0.0, sy, 0.42), (7.6, 0.18, 0.07), COL_HAZARD_AMBER)
        for dx in (-2.7, -0.9, 0.9, 2.7):
            b.box((dx, sy, 0.425), (0.65, 0.20, 0.08), COL_SLATE_DARK)
    # Recessed anchor plates + low corner steel tie-down cleats
    for cx in (-3.95, 3.95):
        for cy in (-2.35, 2.35):
            b.box((cx, cy, 0.46), (0.48, 0.42, 0.14), COL_RUST_DARK)
            b.cyl((cx, cy, 0.54), 0.10, 0.09, 0.14, 8, COL_RUST_HEAVY)

    return b.build_dual_object(mat)


def _build_quarry_excavator(mat: bpy.types.Material) -> bpy.types.Object:
    """Rusted abandoned tracked quarry power shovel / bucket excavator. Base minz=-0.25."""
    b = QuarryMeshBuilder("QuarryExcavator")

    # Heavy crawler track assemblies (Z = -0.22..0.88) & H-frame undercarriage
    for sx in (-1.65, 1.65):
        b.box((sx, 0.0, 0.34), (0.76, 4.55, 0.92), pss.COL_STEEL_DARK)
        b.cyl((sx, -2.25, 0.34), 0.46, 0.46, 0.78, 12, COL_RUST_DARK, rot_deg=(0.0, 90.0, 0.0))
        b.cyl((sx, 2.25, 0.34), 0.46, 0.46, 0.78, 12, COL_RUST_DARK, rot_deg=(0.0, 90.0, 0.0))
        for ry in (-1.45, -0.5, 0.5, 1.45):
            b.cyl((sx, ry, 0.08), 0.22, 0.22, 0.80, 8, COL_RUST_HEAVY, rot_deg=(0.0, 90.0, 0.0))
    b.box((0.0, 0.0, 0.48), (3.1, 2.2, 0.46), COL_RUST_DARK)
    b.cyl((0.0, 0.0, 0.92), 1.15, 1.15, 0.44, 16, pss.COL_STEEL_DARK)

    # Slew turret body, engine deck & operator cab facing -Y (front)
    b.box((0.0, 0.45, 1.72), (3.35, 3.85, 1.24), COL_EXCAVATOR_YELLOW)
    b.box((0.0, 1.45, 1.75), (3.42, 1.65, 1.28), COL_RUST_HEAVY)
    b.box((0.0, 2.32, 1.70), (3.15, 0.65, 1.05), COL_RUST_DARK)
    # Cab on left front (-X, -Y) with dark window & roof overhang
    b.box((-1.05, -0.78, 2.48), (1.18, 1.55, 1.42), COL_EXCAVATOR_YELLOW)
    b.box((-1.05, -1.56, 2.58), (0.94, 0.08, 0.86), pss.COL_STEEL_DARK)
    b.box((-1.05, -0.78, 3.22), (1.28, 1.68, 0.14), COL_RUST_HEAVY)
    # Exhaust stacks on rear engine cowl
    b.cyl((1.05, 1.75, 2.65), 0.11, 0.10, 0.95, 8, COL_RUST_DARK)

    # Articulated hydraulic boom, stick arm & toothed digging bucket reaching forward (-Y)
    b.strut((0.45, -0.75, 1.65), (0.45, -3.55, 4.65), 0.42, COL_EXCAVATOR_YELLOW)
    b.strut((0.45, -0.35, 1.95), (0.45, -2.35, 3.45), 0.16, pss.COL_STEEL_LIGHT)
    b.strut((0.45, -3.55, 4.65), (0.45, -5.05, 1.95), 0.34, COL_RUST_HEAVY)
    b.strut((0.45, -2.95, 4.85), (0.45, -4.45, 3.15), 0.13, COL_RUST_DARK)
    # Heavy bucket shell + steel teeth over crushed rubble
    b.tapered_box((0.45, -5.25, 1.15), (1.52, 1.25), (1.30, 0.95), 1.05, COL_RUST_DARK, rot_deg=(28.0, 0.0, 0.0))
    for tx in (-0.12, 0.24, 0.60, 0.96):
        b.box((tx, -5.65, 0.56), (0.14, 0.55, 0.14), pss.COL_STEEL_LIGHT, rot_deg=(12.0, 0.0, 0.0))
    b.rock_slab((0.45, -5.55, -0.05), (3.4, 2.4), (1.9, 1.4), 0.72, COL_SLATE_MID, warp_seed=860, warp_amp=0.14)

    return b.build_dual_object(mat)


def _build_quarry_conveyor_trestle(mat: bpy.types.Material) -> bpy.types.Object:
    """Inclined industrial rock conveyor gallery truss & concrete trestle piers. Base minz=-2.2."""
    b = QuarryMeshBuilder("QuarryConveyorTrestle")

    # 3 stepped trestle stations along +Y rising at ~15 deg slope out of the pit edge
    slope_tan = 0.27
    z_base = 1.65
    for y_st in (-5.5, 0.0, 5.5):
        deck_z = z_base + (y_st + 5.5) * slope_tan
        for sx in (-1.28, 1.28):
            # Deep concrete footing piers & braced structural steel A-frame columns
            b.tapered_box((sx * 1.15, y_st, -1.1), (1.05, 1.05), (0.78, 0.78), 2.4, COL_CONCRETE_PAD)
            b.strut((sx * 1.12, y_st, 0.05), (sx * 0.92, y_st, deck_z), 0.18, COL_RUST_DARK)
            dy_knee = 1.45 if y_st < 5.0 else -1.45
            z_knee = z_base + (y_st + dy_knee + 5.5) * slope_tan + 0.05
            b.strut((sx * 1.12, y_st, 0.05), (sx * 0.94, y_st + dy_knee, z_knee), 0.12, COL_RUST_HEAVY)
        # Cross ties
        b.strut((-0.96, y_st, deck_z * 0.48), (0.96, y_st, deck_z * 0.48), 0.11, COL_RUST_DARK)
        b.box((0.0, y_st, deck_z), (2.25, 0.36, 0.24), COL_RUST_HEAVY)

    # Inclined conveyor bridge deck, truss chords, belt bed, hood cover & spilled ore hopper
    mid_y = 0.0
    mid_z = z_base + 5.5 * slope_tan + 0.16
    tilt_deg = math.degrees(math.atan(slope_tan))  # +X rotation raises +Y end
    b.box((0.0, mid_y, mid_z), (2.05, 15.8, 0.22), COL_RUST_DARK, rot_deg=(tilt_deg, 0.0, 0.0))
    b.box((0.0, mid_y, mid_z + 0.16), (1.36, 15.6, 0.14), pss.COL_TIRE, rot_deg=(tilt_deg, 0.0, 0.0))
    for sx in (-0.98, 0.98):
        b.box((sx, mid_y, mid_z + 0.85), (0.14, 15.6, 0.14), COL_EXCAVATOR_YELLOW, rot_deg=(tilt_deg, 0.0, 0.0))
        for k in range(7):
            yp = -6.0 + k * 2.0
            zp = mid_z + yp * slope_tan
            b.box((sx, yp, zp + 0.42), (0.12, 0.12, 0.86), COL_RUST_HEAVY)
    # Corrugated weathered yellow hood over upper half + loading hopper at lower end (-Y=-6.4)
    hood_y = 2.6
    hood_z = mid_z + hood_y * slope_tan + 0.72
    b.tapered_box((0.0, hood_y, hood_z), (1.68, 7.6), (1.18, 7.4), 0.72, COL_EXCAVATOR_YELLOW, rot_deg=(tilt_deg, 0.0, 0.0))
    b.tapered_box((0.0, -6.4, 1.05), (1.45, 1.35), (2.65, 2.35), 1.35, COL_RUST_HEAVY)
    b.rock_slab((0.0, -6.4, 1.62), (2.0, 1.7), (1.3, 1.1), 0.68, COL_SLATE_MID, warp_seed=895, warp_amp=0.14)

    return b.build_dual_object(mat)


def _build_quarry_floodlight(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """GeoTec diesel generator skid with telescopic mast & warm floodlights (Surface 1). Base minz=-0.25."""
    b = QuarryMeshBuilder("QuarryFloodlight")

    # Heavy generator trailer skid + stabilizer outriggers
    b.box((0.0, 0.0, -0.02), (2.15, 1.55, 0.44), pss.COL_STEEL_DARK)
    b.box((0.0, 0.18, 0.56), (1.72, 1.15, 0.92), COL_HAZARD_AMBER)
    b.box((-0.45, -0.41, 0.58), (0.72, 0.08, 0.58), pss.COL_STEEL_MID)
    for ox in (-1.02, 1.02):
        for oy in (-0.72, 0.72):
            b.box((ox, oy, 0.06), (0.28, 0.24, 0.56), COL_RUST_DARK)

    # Telescopic mast + diagonal guy struts (to Z=5.8m)
    b.box((0.0, -0.35, 3.05), (0.28, 0.28, 4.95), pss.COL_STEEL_MID)
    b.box((0.0, -0.35, 5.25), (0.18, 0.18, 1.45), pss.COL_STEEL_LIGHT)
    for sx in (-0.65, 0.65):
        b.strut((sx, 0.35, 0.95), (sx * 0.2, -0.35, 2.85), 0.07, pss.COL_STEEL_DARK)

    # Angled floodlight crossbar & 4 halogen lamps aimed toward -Y (down into pit / road)
    b.box((0.0, -0.35, 5.92), (1.92, 0.18, 0.18), pss.COL_STEEL_DARK)
    for lx in (-0.72, -0.24, 0.24, 0.72):
        b.box((lx, -0.44, 5.92), (0.36, 0.24, 0.32), pss.COL_STEEL_DARK, rot_deg=(-22.0, 0.0, 0.0))
        b.box((lx, -0.55, 5.88), (0.30, 0.07, 0.25), COL_LAMP_HALOGEN, rot_deg=(-22.0, 0.0, 0.0), emissive=True)
    # Amber top beacon
    b.cyl((0.0, -0.35, 6.24), 0.11, 0.09, 0.20, 8, COL_BIO_GLOW, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _configure_pack_materials(pack_objects: list[bpy.types.Object]) -> None:
    for obj in pack_objects:
        if obj.type == "MESH" and obj.data.color_attributes:
            obj.data.color_attributes.active_color = obj.data.color_attributes[0]


def _build_source_workbench() -> None:
    """Saves organized Phase 5 quarry & nest workbench to assets/models/source/quarry_nest.blend."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = pss._ensure_landmark_material()
    mat.name = "QuarryMat"
    glow_mat = _ensure_nest_glow_material()

    builders = [
        (_build_matriarch_nest, (mat, glow_mat), Vector((0.0, 12.0, 0.0))),
        (_build_matriarch_nest_collapsed, (mat,), Vector((28.0, 12.0, 0.0))),
        (_build_quarry_rock_wall, (mat,), Vector((-26.0, 10.0, 0.0))),
        (_build_nest_cocoon, (mat, glow_mat), Vector((-16.0, -8.0, 0.0))),
        (_build_quarry_cover_slab, (mat,), Vector((0.0, -10.0, 0.0))),
        (_build_quarry_excavator, (mat,), Vector((16.0, -10.0, 0.0))),
        (_build_quarry_conveyor_trestle, (mat,), Vector((32.0, -10.0, 0.0))),
        (_build_quarry_floodlight, (mat, glow_mat), Vector((-28.0, -10.0, 0.0))),
    ]
    for fn, args, pos in builders:
        obj = fn(*args)
        obj.location = pos

    QUARRY_SOURCE_BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(QUARRY_SOURCE_BLEND))


def _update_quarry_pack() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = pss._ensure_landmark_material()
    mat.name = "QuarryMat"
    glow_mat = _ensure_nest_glow_material()

    _build_matriarch_nest(mat, glow_mat)
    _build_matriarch_nest_collapsed(mat)
    _build_nest_cocoon(mat, glow_mat)
    _build_quarry_rock_wall(mat)
    _build_quarry_cover_slab(mat)

    QUARRY_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(QUARRY_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )


def _update_landmarks_pack() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(LANDMARKS_GLB))
    mat = pss._ensure_landmark_material()
    glow_mat = story._ensure_glow_material()

    replacements = {"QuarryExcavator", "QuarryConveyorTrestle", "QuarryFloodlight"}
    for obj in list(bpy.data.objects):
        if obj.name in replacements and obj.type == "MESH":
            old_mesh = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if old_mesh.users == 0:
                bpy.data.meshes.remove(old_mesh)
    _configure_pack_materials(list(bpy.data.objects))

    _build_quarry_excavator(mat)
    _build_quarry_conveyor_trestle(mat)
    _build_quarry_floodlight(mat, glow_mat)

    bpy.ops.export_scene.gltf(
        filepath=str(LANDMARKS_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )


def main() -> None:
    _build_source_workbench()
    _update_quarry_pack()
    _update_landmarks_pack()
    print("Built Phase 5 (#38) Western Quarry & Matriarch Nest assets cleanly (quarry_nest.blend + quarry_nest.glb + mission_landmarks.glb).")


if __name__ == "__main__":
    main()
