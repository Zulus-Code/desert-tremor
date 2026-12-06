#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 2 (#38) living Ranch & pasture flora assets.

Updates:
- assets/models/source/ranch_life.blend: clean Blender source workbench with all 9 assets.
- assets/models/mission_landmarks.glb: adds HayShed, HayBale, WaterTank, WaterTrough,
  FeedTrough, CorralFence, CorralFenceBroken; preserves all existing story & mission meshes.
- assets/models/desert_props.glb: adds PastureTuft, SageBrush; preserves existing props.

Usage:
    blender -b --factory-startup --python tools/build_ranch_assets.py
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

DESERT_PROPS_GLB = ROOT / "assets" / "models" / "desert_props.glb"
RANCH_SOURCE_BLEND = ROOT / "assets" / "models" / "source" / "ranch_life.blend"

# Natural weathered ranch, dry golden hay, water, and desert steppe palette (sRGB).
COL_HAY_GOLD = (0.84, 0.68, 0.28)
COL_HAY_LIGHT = (0.92, 0.79, 0.40)
COL_HAY_SHADE = (0.64, 0.49, 0.19)
COL_TWINE = (0.32, 0.21, 0.12)
COL_WOOD_AGED = (0.50, 0.37, 0.24)
COL_WOOD_BARK = (0.33, 0.22, 0.13)
COL_GALV_STEEL = (0.64, 0.67, 0.69)
COL_GALV_DARK = (0.45, 0.48, 0.51)
COL_WATER_SURFACE = (0.20, 0.56, 0.68)
COL_WATER_RIM = (0.14, 0.42, 0.54)
COL_SOIL_DAMP = (0.28, 0.21, 0.14)
COL_GRASS_BASE = (0.36, 0.43, 0.19)
COL_GRASS_MID = (0.56, 0.58, 0.26)
COL_GRASS_TIP = (0.82, 0.74, 0.44)
COL_SAGE_BARK = (0.34, 0.26, 0.20)
COL_SAGE_LEAF = (0.44, 0.53, 0.40)
COL_SAGE_LIGHT = (0.57, 0.64, 0.52)


class RanchMeshBuilder(story.StoryMeshBuilder):
    """Low-poly faceted builder helpers tailored for timber, hay bales, water gear, and steppe flora."""

    def rect_hay_bale(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float] = (0.95, 0.52, 0.42),
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        sx, sy, sz = size
        self.tapered_box(
            center,
            (sx, sy),
            (sx * 0.94, sy * 0.92),
            sz,
            COL_HAY_GOLD,
            rot_deg=rot_deg,
        )
        # Upper sun-bleached crown layer + twine straps
        xform = self._xform_mat(center, rot_deg)
        top_loc = xform @ Vector((0.0, 0.0, sz * 0.34))
        self.box(
            (top_loc.x, top_loc.y, top_loc.z),
            (sx * 0.92, sy * 0.90, sz * 0.28),
            COL_HAY_LIGHT,
            rot_deg=rot_deg,
        )
        for tx in (-sx * 0.26, sx * 0.26):
            band_loc = xform @ Vector((tx, 0.0, 0.0))
            self.box(
                (band_loc.x, band_loc.y, band_loc.z),
                (0.032, sy * 0.99, sz * 1.01),
                COL_TWINE,
                rot_deg=rot_deg,
            )

    def round_hay_bale(
        self,
        center: tuple[float, float, float],
        radius: float = 0.64,
        width: float = 1.05,
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        xform = self._xform_mat(center, rot_deg)
        # Main cylinder lying along local Y
        base_rot = (Euler((math.radians(90.0), 0.0, 0.0))).to_matrix().to_4x4()
        mat = xform @ base_rot
        res = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=12,
            radius1=radius,
            radius2=radius * 0.97,
            depth=width,
            matrix=mat,
        )
        verts = {g for g in res["verts"] if isinstance(g, bmesh.types.BMVert)}
        for f in self.bm.faces:
            if all(v in verts for v in f.verts):
                normal_local = xform.to_3x3().inverted() @ f.normal
                col = COL_HAY_SHADE if abs(normal_local.y) > 0.65 else (COL_HAY_LIGHT if f.normal.z > 0.35 else COL_HAY_GOLD)
                self._tag_face(f, col, 0)
        # Inner end spiral discs & twine bands
        for end_y in (-width * 0.505, width * 0.505):
            e_mat = xform @ Matrix.Translation((0.0, end_y, 0.0)) @ base_rot
            disc = bmesh.ops.create_cone(
                self.bm,
                cap_ends=True,
                cap_tris=False,
                segments=10,
                radius1=radius * 0.56,
                radius2=radius * 0.56,
                depth=0.03,
                matrix=e_mat,
            )
            self._tag_new_faces(disc["verts"], COL_HAY_GOLD, 0)
        for ty in (-width * 0.28, width * 0.28):
            t_mat = xform @ Matrix.Translation((0.0, ty, 0.0)) @ base_rot
            ring = bmesh.ops.create_cone(
                self.bm,
                cap_ends=False,
                cap_tris=False,
                segments=12,
                radius1=radius * 1.015,
                radius2=radius * 1.015,
                depth=0.04,
                matrix=t_mat,
            )
            self._tag_new_faces(ring["verts"], COL_TWINE, 0)

    def timber_post(
        self,
        base_pos: tuple[float, float, float],
        height: float,
        radius: float = 0.11,
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
        col: tuple[float, float, float] = COL_WOOD_BARK,
    ) -> None:
        center = (base_pos[0], base_pos[1], base_pos[2] + height * 0.5)
        self.cyl(center, radius * 1.08, radius * 0.90, height, 6, col, rot_deg=rot_deg)

    def grass_blade(
        self,
        base: tuple[float, float, float],
        yaw_deg: float,
        lean_deg: float,
        height: float,
        width: float,
    ) -> None:
        # Three-sided folded blade prism so grass tufts remain visible from all 360 camera angles.
        rot = Matrix.Rotation(math.radians(yaw_deg), 4, "Z") @ Matrix.Rotation(math.radians(lean_deg), 4, "X")
        origin = Vector(base)
        p_mid = Vector((0.0, height * 0.24, height * 0.54))
        p_tip = Vector((0.0, height * 0.62, height))
        v_bl = self.bm.verts.new(origin + rot @ Vector((-width * 0.5, 0.0, -0.08)))
        v_br = self.bm.verts.new(origin + rot @ Vector((width * 0.5, 0.0, -0.08)))
        v_bk = self.bm.verts.new(origin + rot @ Vector((0.0, -width * 0.38, -0.08)))
        v_ml = self.bm.verts.new(origin + rot @ (p_mid + Vector((-width * 0.34, 0.0, 0.0))))
        v_mr = self.bm.verts.new(origin + rot @ (p_mid + Vector((width * 0.34, 0.0, 0.0))))
        v_mk = self.bm.verts.new(origin + rot @ (p_mid + Vector((0.0, -width * 0.26, 0.0))))
        v_tp = self.bm.verts.new(origin + rot @ p_tip)
        top_col = COL_GRASS_TIP if height > 0.56 else COL_GRASS_MID
        for tri_bot in [(v_bl, v_br, v_mr, v_ml), (v_br, v_bk, v_mk, v_mr), (v_bk, v_bl, v_ml, v_mk)]:
            self._tag_face(self.bm.faces.new(tri_bot), COL_GRASS_BASE, 0)
        for tri_top in [(v_ml, v_mr, v_tp), (v_mr, v_mk, v_tp), (v_mk, v_ml, v_tp)]:
            self._tag_face(self.bm.faces.new(tri_top), top_col, 0)


def _build_hay_shed(mat: bpy.types.Material) -> bpy.types.Object:
    """Open timber hay shelter with corrugated tin roof & stacked dry golden hay bales. Origin floor Z=0."""
    b = RanchMeshBuilder("HayShed")

    # 4 corner timber posts embedded deep (-0.38m) under sloped roof frame
    corners = [(-2.35, -1.45, 2.55), (2.35, -1.45, 2.55), (-2.35, 1.45, 3.15), (2.35, 1.45, 3.15)]
    for cx, cy, h in corners:
        b.timber_post((cx, cy, -0.38), h + 0.38, radius=0.125, col=COL_WOOD_BARK)
        b.cyl((cx, cy, 0.02), 0.22, 0.19, 0.14, 6, pss.COL_CONCRETE_DARK)

    # Low cribboarding on back & left/right ends to keep hay stack tidy
    b.box((0.0, 1.45, 0.38), (4.80, 0.11, 0.72), pss.COL_WOOD)
    b.box((0.0, 1.45, 0.88), (4.80, 0.10, 0.24), COL_WOOD_AGED)
    for sx in (-2.35, 2.35):
        b.box((sx, 0.0, 0.38), (0.11, 2.95, 0.72), pss.COL_WOOD)

    # Rafters, purlins & diagonal knee braces (slope down toward front -Y)
    for bx in (-2.35, 0.0, 2.35):
        b.box((bx, 0.0, 2.68), (0.14, 3.55, 0.16), COL_WOOD_BARK, rot_deg=(11.5, 0.0, 0.0))
    for rx in (-2.35, 2.35):
        b.strut((rx, -1.45, 2.02), (rx, -0.85, 2.56), 0.065, pss.COL_WOOD)
        b.strut((rx, 1.45, 2.45), (rx, 0.85, 2.92), 0.065, pss.COL_WOOD)
    b.box((0.0, -1.35, 2.48), (5.05, 0.14, 0.16), COL_WOOD_AGED)
    b.box((0.0, 1.35, 3.04), (5.05, 0.14, 0.16), COL_WOOD_AGED)

    # Sloped corrugated weathered tin roof panels (front -Y edge at ~2.55, back +Y at ~3.18)
    for i in range(13):
        px = -2.52 + float(i) * 0.42
        roof_col = pss.COL_RUST_ROOF if i % 3 != 1 else pss.COL_RUST_DARK
        z_lift = 0.04 if i % 2 == 0 else 0.0
        b.box((px, 0.0, 2.86 + z_lift), (0.41, 3.68, 0.055), roof_col, rot_deg=(11.5, 0.0, 0.0))

    # Ground timber pallet + stacked round bales & rectangular golden hay bales inside
    b.box((-0.65, 0.10, 0.06), (3.45, 2.35, 0.10), COL_WOOD_BARK)
    b.round_hay_bale((-1.55, 0.35, 0.74), radius=0.63, width=1.06, rot_deg=(0.0, 0.0, 8.0))
    b.round_hay_bale((-0.42, 0.45, 0.74), radius=0.61, width=1.02, rot_deg=(0.0, 0.0, -5.0))
    b.round_hay_bale((-1.00, 0.38, 1.80), radius=0.58, width=1.00, rot_deg=(0.0, 0.0, 3.0))

    # Stacked rectangular bales on right half + loose bales spilling out front
    for row_z, cols_x in [(0.32, (0.75, 1.65)), (0.74, (0.80, 1.68)), (1.15, (1.18,))]:
        for idx, bx in enumerate(cols_x):
            b.rect_hay_bale((bx, 0.25 - idx * 0.05, row_z), (0.86, 0.56, 0.40), rot_deg=(0.0, 0.0, 5.0 * (idx - 0.5)))
            b.rect_hay_bale((bx - 0.04, -0.38, row_z), (0.84, 0.54, 0.40), rot_deg=(0.0, 0.0, -4.0))
    b.rect_hay_bale((1.55, -1.25, 0.21), (0.88, 0.52, 0.40), rot_deg=(0.0, 0.0, 34.0))
    # Scattered golden straw tufts around base
    for sx, sy, rz in [(-1.85, -0.95, 18.0), (0.35, -1.15, -42.0), (1.10, -1.55, 65.0)]:
        b.box((sx, sy, 0.03), (0.58, 0.26, 0.06), COL_HAY_LIGHT, rot_deg=(0.0, 0.0, rz))

    return b.build_object(mat)


def _build_hay_bale(mat: bpy.types.Material) -> bpy.types.Object:
    """Compact ranch hay cluster: one large round bale + two rectangular bales on dry straw. Origin Z=0."""
    b = RanchMeshBuilder("HayBale")
    b.round_hay_bale((-0.38, 0.12, 0.62), radius=0.62, width=1.04, rot_deg=(0.0, 0.0, 14.0))
    b.rect_hay_bale((0.66, -0.18, 0.21), (0.90, 0.54, 0.42), rot_deg=(0.0, 0.0, -28.0))
    b.rect_hay_bale((0.52, 0.46, 0.22), (0.86, 0.52, 0.40), rot_deg=(0.0, 0.0, 74.0))
    b.box((0.10, -0.58, 0.025), (0.95, 0.48, 0.05), COL_HAY_LIGHT, rot_deg=(0.0, 0.0, 12.0))
    return b.build_object(mat)


def _build_water_tank(mat: bpy.types.Material) -> bpy.types.Object:
    """Elevated galvanized farm water tank on timber trestle with ladder & outlet valve. Origin Z=0."""
    b = RanchMeshBuilder("WaterTank")

    # Timber & steel trestle stand (4 angled legs buried to Z=-0.35)
    leg_pts = [(-0.78, -0.78), (0.78, -0.78), (0.78, 0.78), (-0.78, 0.78)]
    for lx, ly in leg_pts:
        b.strut((lx * 1.12, ly * 1.12, -0.35), (lx * 0.88, ly * 0.88, 1.38), 0.08, COL_WOOD_BARK)
        b.box((lx * 1.09, ly * 1.09, 0.0), (0.34, 0.34, 0.24), pss.COL_CONCRETE_DARK)
    # Cross braces & deck platform at Z=1.38..1.48
    for i in range(4):
        p0 = leg_pts[i]
        p1 = leg_pts[(i + 1) % 4]
        b.strut((p0[0] * 1.04, p0[1] * 1.04, 0.42), (p1[0] * 0.94, p1[1] * 0.94, 1.24), 0.045, pss.COL_WOOD)
    b.box((0.0, 0.0, 1.42), (2.25, 2.25, 0.14), COL_WOOD_AGED)

    # Riveted cylindrical galvanized steel tank body (Z=1.48..3.45)
    b.cyl((0.0, 0.0, 2.46), 1.02, 1.00, 1.98, 14, COL_GALV_STEEL)
    for ring_z in (1.62, 2.18, 2.74, 3.32):
        b.cyl((0.0, 0.0, ring_z), 1.055, 1.055, 0.075, 14, pss.COL_STEEL_DARK)
    # Conical weather cap + top access hatch + vent pipe
    b.cyl((0.0, 0.0, 3.66), 1.12, 0.16, 0.44, 14, COL_GALV_DARK)
    b.box((0.46, 0.22, 3.62), (0.44, 0.44, 0.14), pss.COL_RUST_ROOF, rot_deg=(0.0, -14.0, 22.0))
    b.cyl((0.0, 0.0, 3.98), 0.06, 0.05, 0.32, 8, pss.COL_STEEL_MID)

    # Access ladder on -X flank
    for ly in (-0.24, 0.24):
        b.strut((-1.08, ly, 0.05), (-1.08, ly, 3.45), 0.032, pss.COL_STEEL_DARK)
    for rz in range(7):
        b.box((-1.08, 0.0, 0.38 + rz * 0.46), (0.04, 0.50, 0.04), pss.COL_STEEL_LIGHT)

    # Steel water outlet pipe dropping down +Y/+X side with red shutoff handwheel
    b.cyl((0.72, 0.0, 1.44), 0.065, 0.065, 0.42, 8, pss.COL_STEEL_MID)
    b.strut((0.72, 0.0, 1.24), (1.18, 0.0, 1.24), 0.055, pss.COL_STEEL_MID)
    b.cyl((1.18, 0.0, 0.62), 0.055, 0.055, 1.32, 8, pss.COL_STEEL_MID)
    b.cyl((1.18, 0.0, 0.92), 0.12, 0.12, 0.05, 10, pss.COL_RED_PAINT, rot_deg=(0.0, 90.0, 0.0))

    return b.build_object(mat)


def _build_water_trough(mat: bpy.types.Material) -> bpy.types.Object:
    """Ranch stock water trough filled with clear water + vertical inlet standpipe. Origin Z=0."""
    b = RanchMeshBuilder("WaterTrough")

    # Timber sleeper skids anchored down into soil (-0.22m so uneven ground never floats)
    for lx in (-1.28, 0.0, 1.28):
        b.box((lx, 0.0, 0.04), (0.20, 1.18, 0.52), COL_WOOD_BARK)

    # Outer timber & riveted steel tub walls (3.2m x 1.08m, height 0.68m)
    b.box((0.0, 0.0, 0.24), (3.18, 1.02, 0.10), COL_GALV_DARK)
    for wy in (-0.50, 0.50):
        b.box((0.0, wy, 0.48), (3.24, 0.09, 0.46), pss.COL_WOOD)
        b.box((0.0, wy * 1.06, 0.68), (3.30, 0.06, 0.09), pss.COL_STEEL_DARK)
    for wx in (-1.58, 1.58):
        b.box((wx, 0.0, 0.48), (0.09, 1.08, 0.46), pss.COL_WOOD)
        b.box((wx * 1.03, 0.0, 0.68), (0.06, 1.12, 0.09), pss.COL_STEEL_DARK)
    # Corner metal brackets
    for sx in (-1.62, 1.62):
        for sy in (-0.52, 0.52):
            b.box((sx, sy, 0.48), (0.12, 0.12, 0.48), pss.COL_STEEL_MID)

    # Water volume & lighter sunlit ripples inside the trough (Z=0.59)
    b.box((0.0, 0.0, 0.44), (3.02, 0.88, 0.30), COL_WATER_RIM)
    b.box((0.0, 0.0, 0.59), (2.98, 0.84, 0.04), COL_WATER_SURFACE)
    b.box((-0.65, 0.06, 0.612), (0.65, 0.18, 0.015), (0.42, 0.78, 0.86), rot_deg=(0.0, 0.0, 6.0))

    # Feed standpipe anchored into ground (-0.25m) & curved gooseneck spout on -X end
    b.cyl((-1.78, 0.0, 0.46), 0.06, 0.06, 1.58, 8, pss.COL_STEEL_MID)
    b.cyl((-1.78, 0.0, 0.02), 0.14, 0.12, 0.18, 8, pss.COL_CONCRETE_DARK)
    b.strut((-1.78, 0.0, 1.24), (-1.42, 0.0, 1.24), 0.048, pss.COL_STEEL_MID)
    b.cyl((-1.42, 0.0, 1.14), 0.045, 0.038, 0.22, 8, pss.COL_STEEL_LIGHT)
    b.cyl((-1.78, -0.11, 0.92), 0.10, 0.10, 0.04, 10, pss.COL_RED_PAINT, rot_deg=(90.0, 0.0, 0.0))

    return b.build_object(mat)


def _build_feed_trough(mat: bpy.types.Material) -> bpy.types.Object:
    """Slatted wooden cattle hay feeder filled with golden hay. Origin Z=0."""
    b = RanchMeshBuilder("FeedTrough")

    # 3 sets of X-frame trestle legs anchored into ground (Z=-0.12..0.88)
    for lx in (-1.32, 0.0, 1.32):
        b.strut((lx, -0.52, -0.10), (lx, 0.48, 0.88), 0.065, COL_WOOD_BARK)
        b.strut((lx, 0.52, -0.10), (lx, -0.48, 0.88), 0.065, COL_WOOD_BARK)
        b.box((lx, 0.0, 0.28), (0.09, 0.76, 0.08), pss.COL_WOOD)

    # Bottom wooden plank & angled hay crib slats
    b.box((0.0, 0.0, 0.36), (3.08, 0.58, 0.08), COL_WOOD_BARK)
    for sy in (-0.36, 0.36):
        tilt = 22.0 if sy > 0 else -22.0
        b.box((0.0, sy, 0.88), (3.12, 0.09, 0.11), COL_WOOD_AGED, rot_deg=(tilt, 0.0, 0.0))
        for i in range(9):
            px = -1.36 + float(i) * 0.34
            b.box((px, sy * 0.78, 0.62), (0.08, 0.06, 0.58), pss.COL_WOOD, rot_deg=(tilt, 0.0, 0.0))
    for ex in (-1.52, 1.52):
        b.box((ex, 0.0, 0.64), (0.09, 0.86, 0.58), COL_WOOD_BARK)

    # Generous golden hay mound packed inside the rack
    b.tapered_box((0.0, 0.0, 0.62), (2.75, 0.52), (2.92, 0.78), 0.44, COL_HAY_GOLD)
    for hx, rotz in [(-0.85, 14.0), (0.0, -8.0), (0.88, 19.0)]:
        b.box((hx, 0.0, 0.88), (0.86, 0.62, 0.24), COL_HAY_LIGHT, rot_deg=(0.0, 0.0, rotz))

    return b.build_object(mat)


def _build_corral_fence(mat: bpy.types.Material, broken: bool = False) -> bpy.types.Object:
    """4.0m split-rail timber ranch fence section (healthy or worm-breached variant)."""
    name = "CorralFenceBroken" if broken else "CorralFence"
    b = RanchMeshBuilder(name)

    if not broken:
        # Three weathered timber posts along 4.0m span (-1.92, 0.0, +1.92)
        posts = [(-1.92, 1.48, 0.125, (1.5, -1.0, 12.0)), (0.0, 1.40, 0.115, (-2.0, 1.5, -24.0)), (1.92, 1.45, 0.120, (0.5, 1.8, 35.0))]
        for px, ph, rad, rot in posts:
            b.timber_post((px, 0.0, -0.38), ph + 0.38, radius=rad, rot_deg=rot, col=COL_WOOD_BARK)
        # Double rustic split rails with subtle organic tilt
        for rz, col, rot in [(0.52, pss.COL_WOOD, (0.0, -0.6, 0.0)), (1.06, COL_WOOD_AGED, (0.0, 0.8, 0.0))]:
            b.box((0.0, 0.04, rz), (4.06, 0.11, 0.12), col, rot_deg=rot)
        return b.build_object(mat)

    # Broken/breached fence: left post standing, center post knocked over, snapped rails in dirt
    b.timber_post((-1.92, 0.0, -0.38), 1.82, radius=0.125, rot_deg=(4.0, -6.0, 12.0), col=COL_WOOD_BARK)
    b.timber_post((0.18, 0.35, -0.20), 1.60, radius=0.115, rot_deg=(38.0, 16.0, -18.0), col=COL_WOOD_BARK)
    b.timber_post((1.92, -0.08, -0.38), 1.65, radius=0.120, rot_deg=(-8.0, 12.0, 28.0), col=COL_WOOD_BARK)

    # Snapped rails dangling from left and right posts + splintered beam lying on ground
    b.box((-1.05, 0.12, 0.72), (1.75, 0.11, 0.12), COL_WOOD_AGED, rot_deg=(8.0, -24.0, 6.0))
    b.box((-1.22, -0.05, 0.30), (1.42, 0.10, 0.11), pss.COL_WOOD, rot_deg=(-4.0, -14.0, -8.0))
    b.box((1.15, -0.14, 0.68), (1.62, 0.11, 0.12), COL_WOOD_AGED, rot_deg=(-12.0, 28.0, -9.0))
    b.box((0.28, 0.62, 0.08), (1.35, 0.11, 0.10), pss.COL_WOOD, rot_deg=(2.0, 4.0, 32.0))
    return b.build_object(mat)


def _build_pasture_tuft(mat: bpy.types.Material) -> bpy.types.Object:
    """Low-poly desert needlegrass / stipa tussock (3-sided blades visible from 360 deg)."""
    b = RanchMeshBuilder("PastureTuft")
    rng = random.Random(2026)

    for i in range(18):
        yaw = (float(i) / 18.0) * 360.0 + rng.uniform(-10.0, 10.0)
        rad = rng.uniform(0.05, 0.24)
        bx = math.cos(math.radians(yaw)) * rad
        by = math.sin(math.radians(yaw)) * rad
        lean = rng.uniform(22.0, 52.0)
        h = rng.uniform(0.48, 0.88)
        w = rng.uniform(0.08, 0.13)
        b.grass_blade((bx, by, 0.0), yaw, lean, h, w)
    return b.build_object(mat)


def _build_sage_brush(mat: bpy.types.Material) -> bpy.types.Object:
    """Woody desert sagebrush shrub with forked dark branches & silvery-green foliage pads."""
    b = RanchMeshBuilder("SageBrush")
    rng = random.Random(4096)

    # Gnarled spreading woody stems anchored to -0.10m
    branches = [
        ((0.0, 0.0, -0.10), (-0.42, 0.26, 0.56), (0.36, COL_SAGE_LEAF)),
        ((0.0, 0.0, -0.10), (0.44, 0.18, 0.54), (0.34, COL_SAGE_LIGHT)),
        ((0.0, 0.0, -0.10), (0.10, -0.44, 0.50), (0.35, COL_SAGE_LEAF)),
        ((0.0, 0.0, -0.10), (-0.24, -0.34, 0.42), (0.28, COL_SAGE_LIGHT)),
        ((0.0, 0.0, -0.10), (0.04, 0.08, 0.68), (0.40, COL_SAGE_LIGHT)),
        ((0.0, 0.0, -0.10), (0.28, 0.42, 0.44), (0.29, COL_SAGE_LEAF)),
    ]
    for root_p, tip_p, (cr, col) in branches:
        b.strut(root_p, (tip_p[0] * 0.88, tip_p[1] * 0.88, tip_p[2] * 0.85), 0.046, COL_SAGE_BARK)
        mat_ico = Matrix.Translation(tip_p) @ Euler(
            (rng.uniform(0, 0.5), rng.uniform(0, 0.5), rng.uniform(0, 3.14))
        ).to_matrix().to_4x4() @ Matrix.Diagonal((cr * 1.18, cr * 1.02, cr * 0.58, 1.0))
        res = bmesh.ops.create_icosphere(b.bm, subdivisions=1, radius=1.0, matrix=mat_ico)
        b._tag_new_faces(res["verts"], col, 0)
        # Dry woody flowering stalks sticking slightly above foliage
        b.strut(tip_p, (tip_p[0] * 1.06, tip_p[1] * 1.06, tip_p[2] + 0.24), 0.018, COL_GRASS_TIP)
    return b.build_object(mat)


def _build_source_workbench() -> None:
    """Builds and saves clean Blender source file assets/models/source/ranch_life.blend."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = pss._ensure_landmark_material()

    builders = [
        ("HayShed", _build_hay_shed, Vector((-8.0, 0.0, 0.0))),
        ("HayBale", _build_hay_bale, Vector((-3.0, 0.0, 0.0))),
        ("WaterTank", _build_water_tank, Vector((0.8, 0.0, 0.0))),
        ("WaterTrough", _build_water_trough, Vector((5.0, 0.0, 0.0))),
        ("FeedTrough", _build_feed_trough, Vector((9.5, 0.0, 0.0))),
        ("CorralFence", lambda m: _build_corral_fence(m, False), Vector((-5.0, -5.0, 0.0))),
        ("CorralFenceBroken", lambda m: _build_corral_fence(m, True), Vector((0.5, -5.0, 0.0))),
        ("PastureTuft", _build_pasture_tuft, Vector((4.8, -5.0, 0.0))),
        ("SageBrush", _build_sage_brush, Vector((7.5, -5.0, 0.0))),
    ]
    for _name, fn, pos in builders:
        obj = fn(mat)
        obj.location = pos

    RANCH_SOURCE_BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(RANCH_SOURCE_BLEND))


def _rebuild_single_mat_pack(
    src_path: Path,
    mat_name: str,
    replacements: dict[str, callable],
) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    mat = bpy.data.materials.get(mat_name)
    if mat is None:
        mat = pss._ensure_landmark_material()
        mat.name = mat_name

    for obj in list(bpy.data.objects):
        if obj.name in replacements and obj.type == "MESH":
            old_mesh = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if old_mesh.users == 0:
                bpy.data.meshes.remove(old_mesh)
        elif obj.type == "MESH" and obj.data.color_attributes:
            obj.data.color_attributes.active_color = obj.data.color_attributes[0]

    for builder_fn in replacements.values():
        builder_fn(mat)

    bpy.ops.export_scene.gltf(
        filepath=str(src_path),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )


def main() -> None:
    _build_source_workbench()
    story._rebuild_dual_pack(
        pss.LANDMARKS_GLB,
        {
            "HayShed": _build_hay_shed,
            "HayBale": _build_hay_bale,
            "WaterTank": _build_water_tank,
            "WaterTrough": _build_water_trough,
            "FeedTrough": _build_feed_trough,
            "CorralFence": lambda m: _build_corral_fence(m, False),
            "CorralFenceBroken": lambda m: _build_corral_fence(m, True),
        },
    )
    _rebuild_single_mat_pack(
        DESERT_PROPS_GLB,
        "DesertPropMat",
        {
            "PastureTuft": _build_pasture_tuft,
            "SageBrush": _build_sage_brush,
        },
    )
    print("Built Phase 2 (#38) Ranch assets cleanly (ranch_life.blend + mission_landmarks.glb + desert_props.glb).")


if __name__ == "__main__":
    main()
