#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 1 (#32) PSS & Garage 3D assets.

Updates:
- assets/models/lore_props.glb: upgrades PssGarage (Earl's Garage) and adds PssHq (PSS HQ),
  preserving GeoTecProbe and PssRoadSign untouched.
- assets/models/mission_landmarks.glb: upgrades StationBunker, StationDishTower, and adds
  StationAirlockDoor (blast door + external comms terminal), preserving M1/M2 props untouched.

Usage:
    blender -b --factory-startup --python tools/build_pss_assets.py
"""

from __future__ import annotations

import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent
LORE_GLB = ROOT / "assets" / "models" / "lore_props.glb"
LANDMARKS_GLB = ROOT / "assets" / "models" / "mission_landmarks.glb"


# Shared sRGB desert-industrial PSS palette matching DesertTrack _vcol_mat & Chaborz style.
COL_CONCRETE_DARK = (0.28, 0.27, 0.25)
COL_CONCRETE = (0.44, 0.42, 0.39)
COL_CONCRETE_LIGHT = (0.60, 0.56, 0.50)
COL_SAND_WALL = (0.68, 0.58, 0.44)
COL_SAND_WALL_ALT = (0.62, 0.52, 0.39)
COL_STEEL_DARK = (0.14, 0.16, 0.19)
COL_STEEL_MID = (0.24, 0.26, 0.30)
COL_STEEL_LIGHT = (0.38, 0.40, 0.44)
COL_RUST_ROOF = (0.50, 0.30, 0.19)
COL_RUST_DARK = (0.37, 0.22, 0.14)
COL_PSS_AMBER = (0.94, 0.68, 0.16)
COL_PSS_BLUE = (0.16, 0.34, 0.54)
COL_PSS_CYAN = (0.24, 0.74, 0.88)
COL_WINDOW_WARM = (0.92, 0.72, 0.34)
COL_WINDOW_COOL = (0.22, 0.48, 0.62)
COL_WOOD = (0.44, 0.30, 0.18)
COL_RED_PAINT = (0.72, 0.21, 0.14)
COL_BLUE_TANK = (0.18, 0.38, 0.64)
COL_TIRE = (0.10, 0.10, 0.11)
COL_DISH_WHITE = (0.82, 0.80, 0.75)
COL_CARD_GREEN = (0.28, 0.74, 0.42)
COL_CARD_CREAM = (0.86, 0.82, 0.70)


class MeshBuilder:
    """Builds faceted vertex-colored bmesh solids cleanly in Blender Z-up space."""

    def __init__(self, name: str) -> None:
        self.name = name
        self.bm = bmesh.new()
        self.cidx_layer = self.bm.faces.layers.int.new("cidx")
        self._palette: list[tuple[float, float, float]] = [COL_CONCRETE]
        self._palette_map: dict[tuple[float, float, float], int] = {COL_CONCRETE: 0}

    def _color_idx(self, color: tuple[float, float, float]) -> int:
        idx = self._palette_map.get(color)
        if idx is None:
            idx = len(self._palette)
            self._palette.append(color)
            self._palette_map[color] = idx
        return idx

    def _tag_face(self, face: bmesh.types.BMFace, color: tuple[float, float, float]) -> None:
        face[self.cidx_layer] = self._color_idx(color)

    def _xform_mat(
        self,
        center: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> Matrix:
        euler = Euler(
            (math.radians(rot_deg[0]), math.radians(rot_deg[1]), math.radians(rot_deg[2])),
            "XYZ",
        )
        return Matrix.Translation(Vector(center)) @ euler.to_matrix().to_4x4()

    def _tag_new_faces(
        self,
        geom: list,
        color: tuple[float, float, float],
    ) -> None:
        cidx = self._color_idx(color)
        verts = {g for g in geom if isinstance(g, bmesh.types.BMVert)}
        for f in self.bm.faces:
            if all(v in verts for v in f.verts):
                f[self.cidx_layer] = cidx

    def box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        mat = self._xform_mat(center, rot_deg) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag_new_faces(res["verts"], color)

    def tapered_box(
        self,
        center: tuple[float, float, float],
        bot_size: tuple[float, float],
        top_size: tuple[float, float],
        height: float,
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        bx, by = bot_size[0] * 0.5, bot_size[1] * 0.5
        tx, ty = top_size[0] * 0.5, top_size[1] * 0.5
        hz = height * 0.5
        mat = self._xform_mat(center, rot_deg)
        pts = [
            (-bx, -by, -hz), (bx, -by, -hz), (bx, by, -hz), (-bx, by, -hz),
            (-tx, -ty, hz), (tx, -ty, hz), (tx, ty, hz), (-tx, ty, hz),
        ]
        verts = [self.bm.verts.new(mat @ Vector(p)) for p in pts]
        quads = [
            (0, 3, 2, 1),
            (4, 5, 6, 7),
            (0, 1, 5, 4),
            (1, 2, 6, 5),
            (2, 3, 7, 6),
            (3, 0, 4, 7),
        ]
        for q in quads:
            f = self.bm.faces.new([verts[idx] for idx in q])
            self._tag_face(f, color)

    def cyl(
        self,
        center: tuple[float, float, float],
        r_bot: float,
        r_top: float,
        depth: float,
        segments: int,
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        mat = self._xform_mat(center, rot_deg)
        res = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=r_bot,
            radius2=r_top,
            depth=depth,
            matrix=mat,
        )
        self._tag_new_faces(res["verts"], color)

    def parabolic_dish(
        self,
        center: tuple[float, float, float],
        radius: float,
        depth: float,
        segments: int,
        rings: int,
        back_col: tuple[float, float, float],
        face_col: tuple[float, float, float],
        rim_col: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        """Creates a solid shell parabolic dish facing +Z in local coords before rot_deg."""
        mat = self._xform_mat(center, rot_deg)
        ring_front: list[list[bmesh.types.BMVert]] = []
        ring_back: list[list[bmesh.types.BMVert]] = []
        thickness = max(0.06, radius * 0.055)

        center_f = self.bm.verts.new(mat @ Vector((0.0, 0.0, 0.0)))
        center_b = self.bm.verts.new(mat @ Vector((0.0, 0.0, -thickness)))
        for r_i in range(1, rings + 1):
            frac = r_i / rings
            rad = radius * frac
            z_off = depth * (frac * frac)
            rf: list[bmesh.types.BMVert] = []
            rb: list[bmesh.types.BMVert] = []
            for s_i in range(segments):
                ang = (s_i / segments) * math.tau
                cx, cy = math.cos(ang) * rad, math.sin(ang) * rad
                rf.append(self.bm.verts.new(mat @ Vector((cx, cy, z_off))))
                rb.append(self.bm.verts.new(mat @ Vector((cx, cy, z_off - thickness))))
            ring_front.append(rf)
            ring_back.append(rb)

        for s_i in range(segments):
            nxt = (s_i + 1) % segments
            ff = self.bm.faces.new([center_f, ring_front[0][s_i], ring_front[0][nxt]])
            fb = self.bm.faces.new([center_b, ring_back[0][nxt], ring_back[0][s_i]])
            self._tag_face(ff, face_col)
            self._tag_face(fb, back_col)

        for r_i in range(rings - 1):
            is_outer = r_i == rings - 2
            fcol = rim_col if is_outer else face_col
            for s_i in range(segments):
                nxt = (s_i + 1) % segments
                ff = self.bm.faces.new([
                    ring_front[r_i][s_i],
                    ring_front[r_i + 1][s_i],
                    ring_front[r_i + 1][nxt],
                    ring_front[r_i][nxt],
                ])
                fb = self.bm.faces.new([
                    ring_back[r_i][nxt],
                    ring_back[r_i + 1][nxt],
                    ring_back[r_i + 1][s_i],
                    ring_back[r_i][s_i],
                ])
                self._tag_face(ff, fcol)
                self._tag_face(fb, back_col)

        outer_f = ring_front[-1]
        outer_b = ring_back[-1]
        for s_i in range(segments):
            nxt = (s_i + 1) % segments
            fr = self.bm.faces.new([outer_b[s_i], outer_b[nxt], outer_f[nxt], outer_f[s_i]])
            self._tag_face(fr, rim_col)

    def strut(
        self,
        a: tuple[float, float, float],
        b: tuple[float, float, float],
        radius: float,
        color: tuple[float, float, float],
        segments: int = 6,
    ) -> None:
        va = Vector(a)
        vb = Vector(b)
        delta = vb - va
        length = delta.length
        if length < 1e-4:
            return
        mid = (va + vb) * 0.5
        quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
        mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=radius,
            radius2=radius,
            depth=length,
            matrix=mat,
        )
        self._tag_new_faces(res["verts"], color)

    def hazard_stripes(
        self,
        center: tuple[float, float, float],
        axis: str,
        span: float,
        width: float,
        thickness: float,
        count: int,
    ) -> None:
        step = span / count
        for i in range(count):
            offset = -span * 0.5 + (i + 0.5) * step
            col = COL_PSS_AMBER if i % 2 == 0 else COL_STEEL_DARK
            if axis == "x":
                pos = (center[0] + offset, center[1], center[2])
                sz = (step * 0.98, width, thickness)
            else:
                pos = (center[0], center[1] + offset, center[2])
                sz = (width, step * 0.98, thickness)
            self.box(pos, sz, col)

    def corrugated_wall(
        self,
        center: tuple[float, float, float],
        length: float,
        thickness: float,
        height: float,
        along_x: bool,
        base_col: tuple[float, float, float],
        alt_col: tuple[float, float, float],
        rib_count: int = 8,
    ) -> None:
        if along_x:
            self.box(center, (length, thickness, height), base_col)
            step = length / rib_count
            for i in range(rib_count):
                x = center[0] - length * 0.5 + (i + 0.5) * step
                self.box((x, center[1], center[2]), (step * 0.34, thickness + 0.06, height * 0.96), alt_col)
        else:
            self.box(center, (thickness, length, height), base_col)
            step = length / rib_count
            for i in range(rib_count):
                y = center[1] - length * 0.5 + (i + 0.5) * step
                self.box((center[0], y, center[2]), (thickness + 0.06, step * 0.34, height * 0.96), alt_col)

    def pss_glyphs(
        self,
        center_x: float,
        face_y: float,
        center_z: float,
        scale: float,
        color: tuple[float, float, float],
    ) -> None:
        """Builds crisp geometric P-S-S block emblem facing -Y."""
        t = 0.07 * scale
        d = 0.045 * scale
        # Letter P on left
        px = center_x - 0.62 * scale
        self.box((px - 0.14 * scale, face_y, center_z), (t, d, 0.44 * scale), color)
        self.box((px + 0.02 * scale, face_y, center_z + 0.18 * scale), (0.30 * scale, d, t), color)
        self.box((px + 0.02 * scale, face_y, center_z + 0.02 * scale), (0.30 * scale, d, t), color)
        self.box((px + 0.14 * scale, face_y, center_z + 0.10 * scale), (t, d, 0.20 * scale), color)
        # Twin S glyphs centered & right
        for sx in (center_x, center_x + 0.62 * scale):
            self.box((sx, face_y, center_z + 0.18 * scale), (0.32 * scale, d, t), color)
            self.box((sx, face_y, center_z), (0.32 * scale, d, t), color)
            self.box((sx, face_y, center_z - 0.18 * scale), (0.32 * scale, d, t), color)
            self.box((sx - 0.12 * scale, face_y, center_z + 0.09 * scale), (t, d, 0.20 * scale), color)
            self.box((sx + 0.12 * scale, face_y, center_z - 0.09 * scale), (t, d, 0.20 * scale), color)

    def build_object(self, mat: bpy.types.Material) -> bpy.types.Object:
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        self.bm.faces.ensure_lookup_table()
        face_cidx = [int(f[self.cidx_layer]) for f in self.bm.faces]
        self.bm.faces.layers.int.remove(self.cidx_layer)

        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()

        attr = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
        mesh.color_attributes.active_color = attr
        mesh.color_attributes.render_color_index = 0
        for poly_idx, poly in enumerate(mesh.polygons):
            cidx = face_cidx[poly_idx] if poly_idx < len(face_cidx) else 0
            col = self._palette[cidx]
            rgba = (col[0], col[1], col[2], 1.0)
            for loop_idx in poly.loop_indices:
                attr.data[loop_idx].color_srgb = rgba

        mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def _ensure_landmark_material() -> bpy.types.Material:
    mat = bpy.data.materials.get("LandmarkMat")
    if mat is None:
        mat = bpy.data.materials.new(name="LandmarkMat")
    if not mat.use_nodes:
        mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    attr = next((n for n in nt.nodes if n.type == "ATTRIBUTE"), None)
    if attr is None:
        attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Color"
    nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.88
    return mat


def _build_pss_garage(mat: bpy.types.Material) -> bpy.types.Object:
    """Builds detailed Earl's Garage (PssGarage) with elevated concrete pad above sand."""
    b = MeshBuilder("PssGarage")
    fl = 0.34  # floor top height cleanly proud of desert sand drift

    # Concrete plinth, service apron & sloped drive-in ramp facing repair pad (-Y)
    b.box((0.0, -0.2, -0.40), (10.1, 7.8, 1.48), COL_CONCRETE_DARK)
    b.box((0.0, -0.2, fl - 0.05), (9.9, 7.6, 0.12), COL_CONCRETE)
    b.box((0.0, -4.35, 0.14), (7.8, 1.05, 0.28), COL_CONCRETE_LIGHT, rot_deg=(15.0, 0.0, 0.0))
    # Service inspection pit grating inside bay
    b.box((0.0, -0.35, fl + 0.015), (2.4, 3.8, 0.03), COL_STEEL_DARK)
    for g_i in range(-4, 5):
        b.box((0.0, -0.35 + g_i * 0.40, fl + 0.03), (2.2, 0.07, 0.025), COL_STEEL_MID)
    # Hazard guide stripes flanking open bay
    b.hazard_stripes((-3.35, -2.75, fl + 0.02), "y", 2.2, 0.34, 0.04, 6)
    b.hazard_stripes((3.35, -2.75, fl + 0.02), "y", 2.2, 0.34, 0.04, 6)

    # Lower concrete stem walls & corrugated side/back walls
    b.box((0.0, 3.35, fl + 0.50), (9.4, 0.42, 1.05), COL_CONCRETE)
    b.corrugated_wall((0.0, 3.35, fl + 2.58), 9.2, 0.26, 3.15, True, COL_SAND_WALL, COL_SAND_WALL_ALT, 12)
    for sx in (-4.6, 4.6):
        b.box((sx, 0.85, fl + 0.50), (0.40, 5.2, 1.05), COL_CONCRETE)
        b.corrugated_wall((sx, 0.85, fl + 2.58), 5.0, 0.24, 3.15, False, COL_SAND_WALL, COL_SAND_WALL_ALT, 8)
    for fx in (-3.95, 3.95):
        b.box((fx, -1.70, fl + 0.50), (1.45, 0.36, 1.05), COL_CONCRETE)
        b.box((fx, -1.70, fl + 2.52), (1.40, 0.26, 3.10), COL_SAND_WALL_ALT)
    b.box((0.0, -1.70, fl + 3.84), (9.4, 0.30, 0.68), COL_SAND_WALL)

    for cx, cy in [(-4.62, 3.38), (4.62, 3.38), (-4.62, -1.72), (4.62, -1.72), (-3.22, -1.72), (3.22, -1.72)]:
        b.box((cx, cy, fl + 2.10), (0.30, 0.32, 4.25), COL_STEEL_DARK)

    # Raised roll-up shutter stack at bay lintel + PSS amber header
    b.box((0.0, -1.68, fl + 3.28), (6.2, 0.42, 0.56), COL_STEEL_MID)
    for slat_z in (3.06, 3.20, 3.34, 3.48):
        b.box((0.0, -1.89, fl + slat_z), (6.15, 0.06, 0.07), COL_STEEL_LIGHT)
    b.box((0.0, -1.90, fl + 3.58), (6.45, 0.16, 0.18), COL_PSS_AMBER)

    # Pitched roof + wide cantilevered canopy on safety-booted I-pillars
    b.box((0.0, 0.85, fl + 4.30), (10.1, 5.8, 0.24), COL_RUST_ROOF, rot_deg=(4.5, 0.0, 0.0))
    b.box((0.0, 3.62, fl + 4.54), (10.15, 0.28, 0.16), COL_RUST_DARK)
    b.box((0.0, -2.88, fl + 3.74), (9.6, 2.75, 0.18), COL_RUST_ROOF, rot_deg=(7.5, 0.0, 0.0))
    for px in (-4.15, 4.15):
        b.box((px, -3.72, fl + 0.38), (0.44, 0.44, 0.78), COL_PSS_AMBER)
        b.box((px, -3.72, fl + 2.18), (0.24, 0.24, 2.95), COL_STEEL_DARK)

    # Front Fascia PSS Garage Signboard with geometric PSS emblem & twin floodlights
    b.box((0.0, -4.22, fl + 3.78), (6.4, 0.22, 0.72), COL_STEEL_DARK)
    b.box((0.0, -4.31, fl + 3.78), (6.1, 0.08, 0.54), COL_PSS_BLUE)
    b.box((0.0, -4.34, fl + 3.98), (5.9, 0.06, 0.10), COL_PSS_AMBER)
    b.pss_glyphs(-1.55, -4.36, fl + 3.72, 0.82, COL_PSS_AMBER)
    b.box((1.35, -4.35, fl + 3.74), (2.7, 0.06, 0.18), COL_CARD_CREAM)
    for lx in (-2.4, 2.4):
        b.box((lx, -4.15, fl + 3.38), (0.52, 0.26, 0.18), COL_STEEL_MID, rot_deg=(28.0, 0.0, 0.0))
        b.box((lx, -4.18, fl + 3.32), (0.42, 0.18, 0.08), COL_WINDOW_WARM, rot_deg=(28.0, 0.0, 0.0))

    # Rooftop vents & antenna
    b.cyl((-2.2, 1.1, fl + 4.74), 0.46, 0.36, 0.62, 10, COL_STEEL_LIGHT)
    b.cyl((2.8, 2.2, fl + 4.92), 0.14, 0.14, 1.35, 8, COL_STEEL_DARK)
    b.cyl((-3.9, 2.7, fl + 5.18), 0.04, 0.02, 2.1, 6, COL_STEEL_LIGHT)

    # Contract Board Kiosk attached on front-right pier
    b.box((4.42, -3.05, fl + 0.80), (0.18, 0.18, 1.65), COL_STEEL_DARK)
    b.box((4.42, -2.25, fl + 0.80), (0.18, 0.18, 1.65), COL_STEEL_DARK)
    b.box((4.46, -2.65, fl + 1.35), (0.16, 1.45, 1.02), COL_STEEL_MID)
    b.box((4.54, -2.65, fl + 1.35), (0.06, 1.28, 0.84), COL_CARD_CREAM)
    b.box((4.55, -2.65, fl + 1.71), (0.08, 1.30, 0.14), COL_PSS_AMBER)
    b.box((4.48, -2.65, fl + 1.93), (0.42, 1.55, 0.12), COL_RUST_ROOF, rot_deg=(0.0, -14.0, 0.0))
    for cy, ccol in [(-3.0, COL_CARD_GREEN), (-2.65, COL_PSS_AMBER), (-2.3, COL_RED_PAINT)]:
        b.box((4.58, cy, fl + 1.29), (0.03, 0.24, 0.34), ccol)

    # Workshop Interior (workbench, tool chest, gantry hoist, welding tanks, spare tires, oil drums)
    b.box((-0.6, 2.68, fl + 0.46), (3.8, 0.88, 0.72), COL_STEEL_DARK)
    b.box((-0.6, 2.68, fl + 0.86), (3.95, 0.96, 0.12), COL_WOOD)
    b.box((-1.8, 2.68, fl + 1.10), (0.95, 0.48, 0.36), COL_RED_PAINT)
    b.box((0.5, 2.55, fl + 1.02), (0.34, 0.30, 0.24), COL_PSS_BLUE)
    b.box((-3.35, 2.68, fl + 0.96), (1.05, 0.68, 1.82), COL_RED_PAINT)
    b.cyl((2.1, 2.65, fl + 0.76), 0.19, 0.19, 1.42, 10, COL_BLUE_TANK)
    b.cyl((2.58, 2.65, fl + 0.70), 0.19, 0.19, 1.30, 10, COL_RUST_ROOF)
    b.box((0.0, 0.55, fl + 3.44), (6.1, 0.32, 0.28), COL_PSS_AMBER)
    b.box((0.35, 0.55, fl + 3.18), (0.54, 0.44, 0.32), COL_STEEL_DARK)
    b.cyl((0.35, 0.55, fl + 2.72), 0.05, 0.05, 0.68, 6, COL_STEEL_LIGHT)
    for tz in (0.22, 0.56, 0.90):
        b.cyl((-3.75, 0.35, fl + tz), 0.48, 0.48, 0.32, 12, COL_TIRE)
        b.cyl((-3.75, 0.35, fl + tz + 0.02), 0.22, 0.22, 0.30, 10, COL_STEEL_LIGHT)
    b.cyl((3.55, 0.95, fl + 0.49), 0.34, 0.34, 0.94, 10, COL_RED_PAINT)
    b.cyl((3.65, 0.10, fl + 0.49), 0.34, 0.34, 0.94, 10, COL_PSS_AMBER)
    b.box((3.55, 1.95, fl + 0.40), (0.95, 0.90, 0.72), COL_WOOD)

    return b.build_object(mat)


def _build_pss_hq(mat: bpy.types.Material) -> bpy.types.Object:
    """Builds distinct Perfection PSS Headquarters / Dispatch Watchtower (PssHq) facing -Y."""
    b = MeshBuilder("PssHq")

    # Stepped concrete plaza & front entry steps
    b.box((0.0, 0.0, -0.35), (12.2, 8.6, 1.40), COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.34), (11.8, 8.2, 0.24), COL_CONCRETE)
    b.box((0.0, -4.45, 0.20), (4.6, 1.2, 0.32), COL_CONCRETE_LIGHT)
    b.box((0.0, -4.82, 0.06), (4.8, 0.65, 0.22), COL_CONCRETE)
    for bx in (-4.8, -3.1, 3.1, 4.8):
        b.cyl((bx, -3.92, 0.80), 0.14, 0.14, 0.78, 8, COL_PSS_AMBER)
        b.cyl((bx, -3.92, 1.06), 0.145, 0.145, 0.14, 8, COL_STEEL_DARK)

    # Ground floor Dispatch & Ops Block
    b.box((0.0, 0.25, 0.78), (10.8, 6.8, 0.78), COL_CONCRETE_DARK)
    b.box((0.0, 0.25, 2.32), (10.5, 6.5, 2.38), COL_SAND_WALL)
    for cx in (-5.2, 5.2):
        for cy in (-2.95, 3.45):
            b.box((cx, cy, 1.96), (0.54, 0.54, 3.12), COL_CONCRETE)
    b.box((0.0, 0.20, 3.60), (11.1, 7.1, 0.28), COL_STEEL_DARK)
    b.box((0.0, 3.58, 3.98), (10.6, 0.16, 0.48), COL_STEEL_MID)
    for rx in (-5.2, 5.2):
        b.box((rx, 0.45, 3.98), (0.16, 6.4, 0.48), COL_STEEL_MID)

    # Entrance airlock doors + protective awning + PSS HQ Signboard with PSS glyphs
    b.box((0.0, -3.02, 1.68), (2.75, 0.24, 2.45), COL_STEEL_DARK)
    b.box((-0.64, -3.08, 1.68), (1.16, 0.14, 2.25), COL_STEEL_MID)
    b.box((0.64, -3.08, 1.68), (1.16, 0.14, 2.25), COL_STEEL_MID)
    b.box((-0.64, -3.14, 1.94), (0.48, 0.06, 0.72), COL_WINDOW_COOL)
    b.box((0.64, -3.14, 1.94), (0.48, 0.06, 0.72), COL_WINDOW_COOL)
    b.box((0.0, -3.72, 3.04), (3.8, 1.55, 0.16), COL_RUST_ROOF, rot_deg=(8.0, 0.0, 0.0))
    b.box((0.0, -3.62, 3.60), (5.2, 0.24, 0.86), COL_STEEL_DARK)
    b.box((0.0, -3.72, 3.60), (4.9, 0.08, 0.68), COL_PSS_BLUE)
    b.pss_glyphs(-1.15, -3.78, 3.62, 0.92, COL_PSS_AMBER)
    b.box((1.10, -3.76, 3.60), (2.05, 0.06, 0.20), COL_PSS_CYAN)

    for wx in (-3.3, 3.3):
        b.box((wx, -3.04, 2.08), (2.05, 0.20, 1.10), COL_STEEL_DARK)
        b.box((wx, -3.09, 2.08), (1.82, 0.12, 0.88), COL_WINDOW_WARM)
        b.box((wx, -3.13, 2.08), (0.10, 0.08, 0.88), COL_STEEL_DARK)
    for wy in (-0.8, 1.5):
        b.box((-5.28, wy, 2.10), (0.20, 1.55, 0.95), COL_STEEL_DARK)
        b.box((-5.32, wy, 2.10), (0.12, 1.35, 0.75), COL_WINDOW_WARM)

    b.box((-5.75, 1.1, 1.08), (0.95, 1.95, 1.25), COL_PSS_AMBER)
    b.box((-6.20, 1.1, 1.08), (0.12, 1.45, 0.78), COL_STEEL_DARK)
    b.cyl((-5.75, 1.75, 2.01), 0.08, 0.08, 0.68, 8, COL_STEEL_MID)
    b.box((5.65, -0.4, 1.31), (0.85, 1.85, 1.75), COL_STEEL_MID)
    b.box((5.72, 1.8, 2.01), (0.65, 1.15, 0.95), COL_CONCRETE_LIGHT)

    # Second Floor — Elevated Dispatch Watchtower (protruding panoramic cyan glass inside dark frame)
    b.box((0.0, -0.95, 4.98), (6.9, 5.2, 2.48), COL_SAND_WALL_ALT)
    b.tapered_box((0.0, -1.05, 5.10), (6.5, 4.95), (7.15, 5.45), 1.38, COL_STEEL_DARK)
    b.tapered_box((0.0, -1.08, 5.10), (6.62, 5.06), (7.22, 5.54), 1.02, COL_WINDOW_COOL)
    for mx in (-2.05, 0.0, 2.05):
        b.box((mx, -3.72, 5.10), (0.18, 0.36, 1.38), COL_STEEL_DARK, rot_deg=(-12.0, 0.0, 0.0))
    for my in (-2.2, -0.2):
        b.box((-3.52, my, 5.10), (0.36, 0.18, 1.38), COL_STEEL_DARK, rot_deg=(0.0, 12.0, 0.0))
        b.box((3.52, my, 5.10), (0.36, 0.18, 1.38), COL_STEEL_DARK, rot_deg=(0.0, -12.0, 0.0))
    b.box((0.0, -1.05, 6.32), (7.95, 6.25, 0.28), COL_RUST_ROOF)
    b.box((0.0, -1.05, 6.50), (7.55, 5.85, 0.14), COL_STEEL_DARK)

    # Rooftop Satellite Dish + Lattice Radio Mast
    b.cyl((-1.9, -0.8, 6.95), 0.36, 0.26, 0.85, 8, COL_STEEL_MID)
    b.parabolic_dish(
        (-1.9, -0.8, 7.80), 1.45, 0.44, 12, 4,
        COL_STEEL_MID, COL_DISH_WHITE, COL_PSS_BLUE, rot_deg=(52.0, 0.0, 32.0),
    )
    b.strut((-1.9, -0.8, 7.80), (-2.42, -1.55, 8.40), 0.04, COL_STEEL_DARK)
    b.cyl((-2.42, -1.55, 8.40), 0.10, 0.08, 0.22, 8, COL_PSS_AMBER, rot_deg=(52.0, 0.0, 32.0))

    b.box((2.1, -0.4, 6.68), (1.35, 1.35, 0.32), COL_CONCRETE)
    tiers = [(6.84, 0.56), (8.25, 0.44), (9.85, 0.30), (11.4, 0.16)]
    for i in range(len(tiers) - 1):
        z0, w0 = tiers[i]
        z1, w1 = tiers[i + 1]
        col = COL_PSS_AMBER if i == 1 else COL_STEEL_MID
        corners0 = [(2.1 + sx * w0, -0.4 + sy * w0, z0) for sx, sy in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
        corners1 = [(2.1 + sx * w1, -0.4 + sy * w1, z1) for sx, sy in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
        for c_idx in range(4):
            nxt = (c_idx + 1) % 4
            b.strut(corners0[c_idx], corners1[c_idx], 0.05, col)
            b.strut(corners1[c_idx], corners1[nxt], 0.038, col)
            b.strut(corners0[c_idx], corners1[nxt], 0.032, COL_STEEL_DARK)
    b.cyl((2.1, -0.4, 11.78), 0.05, 0.03, 0.78, 8, COL_STEEL_LIGHT)
    b.cyl((2.1, -0.4, 12.20), 0.12, 0.10, 0.18, 8, COL_RED_PAINT)
    b.box((-2.8, 2.3, 4.08), (1.75, 1.25, 0.75), COL_STEEL_LIGHT)

    return b.build_object(mat)


def _build_station_bunker(mat: bpy.types.Material) -> bpy.types.Object:
    """Upgrades Mission 3 StationBunker with OPEN recessed doorway vestibule for StationAirlockDoor."""
    b = MeshBuilder("StationBunker")

    # Grounded concrete apron & battered armor blast skirt
    b.tapered_box((0.0, 0.0, -0.45), (12.8, 9.6), (12.3, 9.2), 2.30, COL_CONCRETE_DARK)
    b.tapered_box((0.0, 0.0, 1.35), (12.3, 9.2), (11.7, 8.7), 1.45, COL_CONCRETE)

    # Upper concrete superstructure (Z: 2.05 .. 4.95), keeping DishPedestal roof clean
    b.box((0.0, 0.0, 3.50), (11.6, 8.55, 2.90), COL_CONCRETE_LIGHT)
    for cx in (-5.65, 5.65):
        for cy in (-4.1, 4.1):
            b.tapered_box((cx, cy, 2.45), (1.15, 1.15), (0.72, 0.72), 4.6, COL_CONCRETE_DARK)

    # Open recessed front entrance vestibule around BL X=-1.35..+1.35 (leaving door clear at BL Y=-4.43)
    b.box((0.0, -4.85, 0.22), (4.6, 1.35, 0.44), COL_CONCRETE_DARK)
    for jx in (-1.78, 1.78):
        b.box((jx, -4.65, 2.05), (0.64, 1.15, 3.80), COL_CONCRETE)
        b.box((jx * 0.94, -5.24, 3.05), (0.24, 0.14, 0.34), COL_WINDOW_WARM)
    b.box((0.0, -4.72, 3.84), (4.25, 1.38, 0.64), COL_STEEL_DARK)
    b.hazard_stripes((0.0, -5.42, 3.84), "x", 3.9, 0.20, 0.30, 10)

    # Recessed front armored slit windows (warm lit glass visible in embrasure)
    for wx in (-4.05, 4.05):
        b.box((wx, -4.28, 2.85), (2.15, 0.34, 0.85), COL_STEEL_DARK)
        b.box((wx, -4.40, 2.85), (1.78, 0.16, 0.44), COL_WINDOW_WARM)
        b.box((wx, -4.44, 3.22), (2.25, 0.48, 0.18), COL_CONCRETE)

    # Side walls: armor cable conduits, breaker box, exhaust grilles
    for sx in (-5.85, 5.85):
        b.box((sx, 0.0, 2.65), (0.26, 5.8, 0.34), COL_STEEL_DARK)
        b.box((sx, 1.6, 1.65), (0.32, 0.95, 1.25), COL_STEEL_MID)
        for vy in (-1.8, -0.4):
            b.box((sx, vy, 3.25), (0.22, 1.05, 0.72), COL_STEEL_DARK)
    b.box((-5.96, 1.6, 1.75), (0.14, 0.45, 0.25), COL_RED_PAINT)
    b.box((0.0, 4.32, 3.05), (5.4, 0.24, 0.75), COL_STEEL_DARK)

    # Roof parapet rim + left utility deck + PSS front accent
    b.box((0.0, -4.22, 5.18), (11.9, 0.32, 0.56), COL_CONCRETE)
    b.box((0.0, 4.22, 5.18), (11.9, 0.32, 0.56), COL_CONCRETE)
    b.box((-5.78, 0.0, 5.18), (0.32, 8.75, 0.56), COL_CONCRETE)
    b.box((5.78, 0.0, 5.18), (0.32, 8.75, 0.56), COL_CONCRETE)
    b.box((-3.2, -1.0, 5.38), (2.35, 1.85, 0.85), COL_STEEL_MID)
    b.cyl((-3.5, 1.8, 5.35), 0.52, 0.46, 0.72, 10, COL_PSS_BLUE)
    b.cyl((-1.2, 2.2, 5.42), 0.16, 0.16, 0.92, 8, COL_STEEL_LIGHT)
    b.box((0.0, -4.40, 5.18), (4.4, 0.10, 0.22), COL_PSS_AMBER)

    return b.build_object(mat)


def _build_station_airlock_door(mat: bpy.types.Material) -> bpy.types.Object:
    """Builds StationAirlockDoor standing cleanly on apron threshold + visible comms terminal."""
    b = MeshBuilder("StationAirlockDoor")

    # Door is placed at Y=1.82 in Mission, so Z=-1.58 sits at bunker apron Y=0.24
    b.box((0.0, -0.04, -1.48), (2.90, 0.46, 0.18), COL_STEEL_DARK)
    b.box((-1.32, -0.04, 0.02), (0.26, 0.42, 3.12), COL_STEEL_DARK)
    b.box((1.32, -0.04, 0.02), (0.26, 0.42, 3.12), COL_STEEL_DARK)
    b.box((0.0, -0.04, 1.48), (2.90, 0.42, 0.24), COL_STEEL_DARK)

    # Double ribbed blast door leaves
    for lx in (-0.59, 0.59):
        b.box((lx, 0.0, 0.0), (1.14, 0.24, 2.86), COL_STEEL_MID)
        for rz in (-0.95, -0.25, 0.45, 1.08):
            b.box((lx, -0.14, rz), (0.98, 0.08, 0.14), COL_STEEL_LIGHT)
        b.box((lx, -0.13, 0.78), (0.56, 0.08, 0.24), COL_WINDOW_COOL)
    b.box((0.0, -0.15, 0.0), (0.14, 0.10, 2.84), COL_STEEL_DARK)
    b.cyl((-0.34, -0.24, -0.10), 0.25, 0.25, 0.10, 10, COL_PSS_AMBER, rot_deg=(90.0, 0.0, 0.0))
    b.cyl((-0.34, -0.27, -0.10), 0.10, 0.10, 0.12, 8, COL_STEEL_DARK, rot_deg=(90.0, 0.0, 0.0))

    # Right-side External Field Comms Console Pedestal standing clearly on concrete apron
    b.box((2.48, -0.62, -1.56), (0.82, 0.72, 0.34), COL_CONCRETE_DARK)
    b.box((2.48, -0.62, -0.92), (0.36, 0.32, 1.08), COL_STEEL_DARK)
    b.box((2.48, -0.68, -0.26), (0.74, 0.54, 0.50), COL_STEEL_MID, rot_deg=(28.0, 0.0, 0.0))
    b.box((2.48, -0.86, -0.18), (0.58, 0.18, 0.34), COL_PSS_CYAN, rot_deg=(28.0, 0.0, 0.0))
    b.box((2.28, -0.95, -0.34), (0.12, 0.10, 0.08), COL_CARD_GREEN, rot_deg=(28.0, 0.0, 0.0))
    b.strut((2.28, -0.52, -0.55), (1.38, -0.05, -0.85), 0.05, COL_STEEL_DARK)

    return b.build_object(mat)


def _build_station_dish_tower(mat: bpy.types.Material) -> bpy.types.Object:
    """Upgrades StationDishTower at (3.2, 5.15, -1.4) keeping beacon tip height ~8.65m."""
    b = MeshBuilder("StationDishTower")

    b.box((0.0, 0.0, 0.12), (1.78, 1.78, 0.24), COL_STEEL_DARK)
    tiers = [(0.15, 0.72), (1.9, 0.58), (3.7, 0.46), (5.45, 0.34)]
    for i in range(len(tiers) - 1):
        z0, w0 = tiers[i]
        z1, w1 = tiers[i + 1]
        c0 = [(sx * w0, sy * w0, z0) for sx, sy in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
        c1 = [(sx * w1, sy * w1, z1) for sx, sy in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
        col = COL_PSS_AMBER if i == 2 else COL_STEEL_MID
        for k in range(4):
            nk = (k + 1) % 4
            b.strut(c0[k], c1[k], 0.06, col)
            b.strut(c1[k], c1[nk], 0.045, col)
            b.strut(c0[k], c1[nk], 0.036, COL_STEEL_DARK)

    b.box((0.0, 0.0, 5.50), (1.55, 1.55, 0.18), COL_STEEL_LIGHT)
    b.box((0.0, 0.45, 6.02), (0.65, 1.15, 0.68), COL_STEEL_DARK)
    b.cyl((0.0, 0.95, 6.02), 0.36, 0.36, 0.52, 10, COL_STEEL_MID, rot_deg=(90.0, 0.0, 0.0))

    b.parabolic_dish(
        (0.0, -0.35, 6.35), 2.35, 0.72, 16, 5,
        COL_STEEL_MID, COL_DISH_WHITE, COL_PSS_BLUE, rot_deg=(68.0, 0.0, 0.0),
    )
    for fx, fz in [(-1.3, 6.55), (1.3, 6.55), (0.0, 7.65)]:
        b.strut((fx, -0.45, fz), (0.0, -2.05, 6.95), 0.045, COL_STEEL_LIGHT)
    b.cyl((0.0, -2.05, 6.95), 0.16, 0.12, 0.34, 10, COL_PSS_AMBER, rot_deg=(68.0, 0.0, 0.0))

    b.cyl((0.0, 0.0, 7.12), 0.10, 0.05, 3.05, 8, COL_STEEL_LIGHT)
    b.box((0.0, 0.0, 8.20), (0.95, 0.10, 0.10), COL_PSS_AMBER)

    return b.build_object(mat)


def _rebuild_pack(
    src_path: Path,
    replacements: dict[str, callable],
) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    mat = _ensure_landmark_material()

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
    _rebuild_pack(
        LORE_GLB,
        {
            "PssGarage": _build_pss_garage,
            "PssHq": _build_pss_hq,
        },
    )
    _rebuild_pack(
        LANDMARKS_GLB,
        {
            "StationBunker": _build_station_bunker,
            "StationAirlockDoor": _build_station_airlock_door,
            "StationDishTower": _build_station_dish_tower,
        },
    )
    print("Built Phase 1 (#32) PSS & Garage assets cleanly.")


if __name__ == "__main__":
    main()
