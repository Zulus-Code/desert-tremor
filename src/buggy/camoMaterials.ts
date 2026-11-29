import * as THREE from 'three';

export type SceneTheme = 'desert' | 'forest';

export interface CamoUniforms {
  uNoise3D: { value: THREE.Data3DTexture };
  uColorA: { value: THREE.Color };
  uColorB: { value: THREE.Color };
  uColorC: { value: THREE.Color };
  uColorD: { value: THREE.Color };
  uDustColor: { value: THREE.Color };
  uScale: { value: number };
  uCamoStrength: { value: number };
  uDustStrength: { value: number };
  uDustHeight: { value: number };
  uSharpness: { value: number };
  uSeedOffset: { value: number };
}

interface ManagedMaterial {
  material: THREE.MeshStandardMaterial;
  role: string;
  uniforms?: CamoUniforms;
}

function hash3Int(x: number, y: number, z: number, seed: number): number {
  let h = (x * 374761393 + y * 668265263 + z * 2147483647 + seed * 1597334677) | 0;
  h = (h ^ (h >>> 13)) * 1274126177;
  h = h ^ (h >>> 16);
  return (h >>> 0) / 4294967296;
}

function periodicNoise3(u: number, v: number, w: number, period: number, seed: number): number {
  const x = ((u % 1) + 1) % 1 * period;
  const y = ((v % 1) + 1) % 1 * period;
  const z = ((w % 1) + 1) % 1 * period;

  const ix0 = Math.floor(x);
  const iy0 = Math.floor(y);
  const iz0 = Math.floor(z);
  const ix1 = (ix0 + 1) % period;
  const iy1 = (iy0 + 1) % period;
  const iz1 = (iz0 + 1) % period;

  const fx = x - ix0;
  const fy = y - iy0;
  const fz = z - iz0;
  const sx = fx * fx * (3 - 2 * fx);
  const sy = fy * fy * (3 - 2 * fy);
  const sz = fz * fz * (3 - 2 * fz);

  const n000 = hash3Int(ix0, iy0, iz0, seed);
  const n100 = hash3Int(ix1, iy0, iz0, seed);
  const n010 = hash3Int(ix0, iy1, iz0, seed);
  const n110 = hash3Int(ix1, iy1, iz0, seed);
  const n001 = hash3Int(ix0, iy0, iz1, seed);
  const n101 = hash3Int(ix1, iy0, iz1, seed);
  const n011 = hash3Int(ix0, iy1, iz1, seed);
  const n111 = hash3Int(ix1, iy1, iz1, seed);

  const nx00 = n000 + (n100 - n000) * sx;
  const nx10 = n010 + (n110 - n010) * sx;
  const nx01 = n001 + (n101 - n001) * sx;
  const nx11 = n011 + (n111 - n011) * sx;

  const nxy0 = nx00 + (nx10 - nx00) * sy;
  const nxy1 = nx01 + (nx11 - nx01) * sy;

  return nxy0 + (nxy1 - nxy0) * sz;
}

function fbmPeriodic(
  u: number,
  v: number,
  w: number,
  basePeriod: number,
  octaves: number,
  seed: number
): number {
  let sum = 0;
  let amp = 0.55;
  let norm = 0;
  let period = basePeriod;
  for (let i = 0; i < octaves; i++) {
    sum += amp * periodicNoise3(u, v, w, period, seed + i * 31);
    norm += amp;
    amp *= 0.5;
    period *= 2;
  }
  const raw = sum / norm;
  // Stretch contrast so camo thresholds [0.35..0.65] span natural blotches
  return Math.min(1, Math.max(0, (raw - 0.25) / 0.5));
}

let cachedNoise3D: THREE.Data3DTexture | null = null;

function getSharedNoise3DTexture(): THREE.Data3DTexture {
  if (cachedNoise3D) return cachedNoise3D;

  const size = 64;
  const data = new Uint8Array(size * size * size * 4);
  let ptr = 0;

  for (let z = 0; z < size; z++) {
    const w = z / size;
    for (let y = 0; y < size; y++) {
      const v = y / size;
      for (let x = 0; x < size; x++) {
        const u = x / size;
        const r = fbmPeriodic(u, v, w, 4, 3, 17);
        const g = fbmPeriodic(u + 0.31, v + 0.67, w + 0.13, 6, 3, 53);
        const b = fbmPeriodic(u + 0.73, v + 0.19, w + 0.47, 8, 3, 97);
        const a = fbmPeriodic(u + 0.17, v + 0.41, w + 0.83, 12, 2, 131);

        data[ptr++] = Math.round(r * 255);
        data[ptr++] = Math.round(g * 255);
        data[ptr++] = Math.round(b * 255);
        data[ptr++] = Math.round(a * 255);
      }
    }
  }

  const tex = new THREE.Data3DTexture(data, size, size, size);
  tex.format = THREE.RGBAFormat;
  tex.type = THREE.UnsignedByteType;
  tex.wrapR = THREE.RepeatWrapping;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.minFilter = THREE.LinearFilter;
  tex.magFilter = THREE.LinearFilter;
  tex.generateMipmaps = false;
  tex.needsUpdate = true;

  cachedNoise3D = tex;
  return tex;
}

function injectCamoShader(
  material: THREE.MeshStandardMaterial,
  uniforms: CamoUniforms
): void {
  material.customProgramCacheKey = () => 'chaborz-camo-3dtex-v2';
  material.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, uniforms);

    shader.vertexShader = shader.vertexShader
      .replace(
        '#include <common>',
        `#include <common>
        attribute vec3 aCamoPos;
        varying vec3 vCamoPos;`
      )
      .replace(
        '#include <begin_vertex>',
        `#include <begin_vertex>
        vCamoPos = aCamoPos;`
      );

    shader.fragmentShader = shader.fragmentShader
      .replace(
        '#include <common>',
        `#include <common>
        varying vec3 vCamoPos;
        uniform sampler3D uNoise3D;
        uniform vec3 uColorA;
        uniform vec3 uColorB;
        uniform vec3 uColorC;
        uniform vec3 uColorD;
        uniform vec3 uDustColor;
        uniform float uScale;
        uniform float uCamoStrength;
        uniform float uDustStrength;
        uniform float uDustHeight;
        uniform float uSharpness;
        uniform float uSeedOffset;`
      )
      .replace(
        '#include <color_fragment>',
        `#include <color_fragment>
        vec3 p = vCamoPos * (uScale * 0.21) + vec3(uSeedOffset * 0.13, uSeedOffset * 0.07, -uSeedOffset * 0.11);

        // Hardware-interpolated 3D lookup replacing per-pixel 3D FBM octaves
        vec4 warpSample = texture(uNoise3D, p * 0.8 + vec3(0.17, 0.43, 0.29));
        vec3 q = p + (warpSample.agb - 0.5) * 0.34;
        vec4 n = texture(uNoise3D, q);

        float edgeLo = 0.5 - uSharpness;
        float edgeHi = 0.5 + uSharpness;

        vec3 camoCol = uColorA;
        camoCol = mix(camoCol, uColorB, smoothstep(edgeLo + 0.02, edgeHi + 0.02, n.r));
        camoCol = mix(camoCol, uColorC, smoothstep(edgeLo + 0.14, edgeHi + 0.14, n.g));
        camoCol = mix(camoCol, uColorD, smoothstep(edgeLo + 0.19, edgeHi + 0.19, n.b));

        float grain = (warpSample.a - 0.5) * 0.055;
        camoCol = clamp(camoCol + grain, 0.0, 1.0);

        vec3 basePainted = mix(uColorA + grain * 0.5, camoCol, uCamoStrength);

        // Ground dust / mud splash on lower vehicle surfaces
        float heightFactor = 1.0 - smoothstep(0.15, uDustHeight, vCamoPos.y);
        float dustPatch = smoothstep(0.32, 0.78, warpSample.r);
        float dustMask = clamp(heightFactor * dustPatch * uDustStrength, 0.0, 0.75);

        diffuseColor.rgb = mix(basePainted, uDustColor, dustMask);`
      );
  };
  material.needsUpdate = true;
}

export class BuggyMaterialManager {
  private managed: ManagedMaterial[] = [];
  private lampMaterials: THREE.MeshStandardMaterial[] = [];
  private glassMaterials: THREE.MeshStandardMaterial[] = [];
  private currentTheme: SceneTheme = 'desert';
  private headlightsOn = true;

  registerMesh(mesh: THREE.Mesh): void {
    const mats = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
    const clonedMats: THREE.Material[] = [];

    for (const raw of mats) {
      if (!(raw instanceof THREE.MeshStandardMaterial)) {
        clonedMats.push(raw);
        continue;
      }

      const name = raw.name || '';
      const existing = this.managed.find(
        (m) =>
          m.material.userData.sourceName === name &&
          m.material.userData.meshOverride === this.getMeshOverrideKey(mesh.name, name)
      );
      if (existing) {
        clonedMats.push(existing.material);
        continue;
      }

      const mat = raw.clone();
      const overrideKey = this.getMeshOverrideKey(mesh.name, name);
      mat.userData.sourceName = name;
      mat.userData.meshOverride = overrideKey;

      if (overrideKey === 'MirrorGlass') {
        mat.color.setHex(0xcfd8e3);
        mat.metalness = 0.96;
        mat.roughness = 0.04;
        this.managed.push({ material: mat, role: 'MirrorGlass' });
      } else if (name === 'Glass') {
        mat.color.setHex(0xd8eef8);
        mat.metalness = 0.1;
        mat.roughness = 0.06;
        mat.transparent = true;
        mat.opacity = 0.36;
        mat.depthWrite = false;
        this.glassMaterials.push(mat);
        this.managed.push({ material: mat, role: 'Glass' });
      } else if (name === 'Lamp') {
        mat.color.setHex(0xfff5dc);
        mat.emissive.setHex(0xffe7b3);
        mat.emissiveIntensity = 3.2;
        mat.roughness = 0.15;
        this.lampMaterials.push(mat);
        this.managed.push({ material: mat, role: 'Lamp' });
      } else if (name === 'MarkerRed') {
        mat.color.setHex(0xff5a1f);
        mat.emissive.setHex(0xff3c00);
        mat.emissiveIntensity = 1.4;
        mat.roughness = 0.22;
        this.managed.push({ material: mat, role: 'MarkerRed' });
      } else if (name === 'TailRed') {
        mat.color.setHex(0xd91818);
        mat.emissive.setHex(0xc40808);
        mat.emissiveIntensity = 1.6;
        mat.roughness = 0.2;
        this.managed.push({ material: mat, role: 'TailRed' });
      } else if (
        name === 'Tan' ||
        name === 'Frame' ||
        name === 'Sand' ||
        name === 'CorduraKhaki' ||
        name === 'Rubber' ||
        name === 'Seat' ||
        name === 'AmmoGreen'
      ) {
        const uniforms = this.createUniformsForRole(name);
        injectCamoShader(mat, uniforms);

        if (name === 'Frame') {
          mat.metalness = 0.42;
          mat.roughness = 0.56;
        } else if (name === 'Tan') {
          mat.metalness = 0.08;
          mat.roughness = 0.68;
        } else if (name === 'CorduraKhaki' || name === 'Seat') {
          mat.metalness = 0.0;
          mat.roughness = 0.92;
        } else if (name === 'Sand') {
          mat.metalness = 0.05;
          mat.roughness = 0.78;
        } else if (name === 'Rubber') {
          mat.metalness = 0.02;
          mat.roughness = 0.88;
        } else if (name === 'AmmoGreen') {
          mat.metalness = 0.15;
          mat.roughness = 0.58;
        }

        this.managed.push({ material: mat, role: name, uniforms });
      } else if (name === 'DarkMetal') {
        mat.color.setHex(0x1f2321);
        mat.metalness = 0.65;
        mat.roughness = 0.42;
        this.managed.push({ material: mat, role: 'DarkMetal' });
      } else if (name === 'Steel') {
        mat.color.setHex(0xa8aeb6);
        mat.metalness = 0.88;
        mat.roughness = 0.28;
        this.managed.push({ material: mat, role: 'Steel' });
      } else {
        this.managed.push({ material: mat, role: name });
      }

      clonedMats.push(mat);
    }

    mesh.material = Array.isArray(mesh.material) ? clonedMats : clonedMats[0];
  }

  private getMeshOverrideKey(meshName: string, matName: string): string {
    if (meshName.startsWith('mirror_glass') && matName === 'Glass') {
      return 'MirrorGlass';
    }
    return matName;
  }

  private createUniformsForRole(role: string): CamoUniforms {
    const scaleMap: Record<string, number> = {
      Tan: 2.9,
      CorduraKhaki: 5.2,
      Sand: 3.6,
      Frame: 2.4,
      Rubber: 6.5,
      Seat: 4.5,
      AmmoGreen: 4.0,
    };

    const strengthMap: Record<string, number> = {
      Tan: 1.0,
      CorduraKhaki: 0.92,
      Sand: 0.72,
      Frame: 0.22,
      Rubber: 0.12,
      Seat: 0.28,
      AmmoGreen: 0.45,
    };

    return {
      uNoise3D: { value: getSharedNoise3DTexture() },
      uColorA: { value: new THREE.Color(0xc6ae82) },
      uColorB: { value: new THREE.Color(0xa68452) },
      uColorC: { value: new THREE.Color(0xdec99f) },
      uColorD: { value: new THREE.Color(0x6d5438) },
      uDustColor: { value: new THREE.Color(0xc9b186) },
      uScale: { value: scaleMap[role] ?? 3.0 },
      uCamoStrength: { value: strengthMap[role] ?? 0.5 },
      uDustStrength: { value: role === 'Rubber' ? 0.48 : 0.34 },
      uDustHeight: { value: role === 'Rubber' ? 0.55 : 0.78 },
      uSharpness: { value: role === 'Tan' || role === 'CorduraKhaki' ? 0.075 : 0.15 },
      uSeedOffset: { value: role === 'CorduraKhaki' ? 11.4 : role === 'Sand' ? 23.8 : 2.1 },
    };
  }

  applyTheme(theme: SceneTheme): void {
    this.currentTheme = theme;
    const isDesert = theme === 'desert';

    for (const item of this.managed) {
      const u = item.uniforms;
      if (!u) continue;

      if (item.role === 'Tan') {
        if (isDesert) {
          u.uColorA.value.setHex(0xc8ae80);
          u.uColorB.value.setHex(0xa3804e);
          u.uColorC.value.setHex(0xdfd0ae);
          u.uColorD.value.setHex(0x6c5338);
          u.uDustColor.value.setHex(0xd2b98a);
          u.uDustStrength.value = 0.36;
          u.uSharpness.value = 0.075;
        } else {
          u.uColorA.value.setHex(0x6b7c48);
          u.uColorB.value.setHex(0x42572f);
          u.uColorC.value.setHex(0x949160);
          u.uColorD.value.setHex(0x28301d);
          u.uDustColor.value.setHex(0x45402b);
          u.uDustStrength.value = 0.3;
          u.uSharpness.value = 0.08;
        }
      } else if (item.role === 'Frame') {
        if (isDesert) {
          u.uColorA.value.setHex(0x765e41);
          u.uColorB.value.setHex(0x8f7452);
          u.uColorC.value.setHex(0x634d35);
          u.uColorD.value.setHex(0x523f2b);
          u.uDustColor.value.setHex(0xcbb283);
          u.uDustStrength.value = 0.28;
        } else {
          u.uColorA.value.setHex(0x3e4a2f);
          u.uColorB.value.setHex(0x505e3c);
          u.uColorC.value.setHex(0x323b25);
          u.uColorD.value.setHex(0x252c1c);
          u.uDustColor.value.setHex(0x433d29);
          u.uDustStrength.value = 0.24;
        }
      } else if (item.role === 'Sand') {
        if (isDesert) {
          u.uColorA.value.setHex(0xc4ab7f);
          u.uColorB.value.setHex(0xb09366);
          u.uColorC.value.setHex(0xd8c39b);
          u.uColorD.value.setHex(0x8d704a);
          u.uDustColor.value.setHex(0xd2b98a);
        } else {
          u.uColorA.value.setHex(0x58663f);
          u.uColorB.value.setHex(0x42512e);
          u.uColorC.value.setHex(0x767d52);
          u.uColorD.value.setHex(0x2e3720);
          u.uDustColor.value.setHex(0x45402b);
        }
      } else if (item.role === 'CorduraKhaki') {
        if (isDesert) {
          u.uColorA.value.setHex(0x9a8058);
          u.uColorB.value.setHex(0x7b623f);
          u.uColorC.value.setHex(0xb89e72);
          u.uColorD.value.setHex(0x59452d);
          u.uDustColor.value.setHex(0xcbb283);
        } else {
          u.uColorA.value.setHex(0x55643c);
          u.uColorB.value.setHex(0x394827);
          u.uColorC.value.setHex(0x747b50);
          u.uColorD.value.setHex(0x252c1b);
          u.uDustColor.value.setHex(0x433d29);
        }
      } else if (item.role === 'Rubber') {
        u.uColorA.value.setHex(0x1d1f21);
        u.uColorB.value.setHex(0x26282a);
        u.uColorC.value.setHex(0x171819);
        u.uColorD.value.setHex(0x131415);
        u.uDustColor.value.setHex(isDesert ? 0xa89268 : 0x3b3626);
        u.uDustStrength.value = isDesert ? 0.45 : 0.4;
      } else if (item.role === 'Seat') {
        u.uColorA.value.setHex(isDesert ? 0x26211c : 0x1e221b);
        u.uColorB.value.setHex(isDesert ? 0x322b23 : 0x282d23);
        u.uColorC.value.setHex(isDesert ? 0x1d1915 : 0x171a14);
        u.uColorD.value.setHex(0x141414);
        u.uDustColor.value.setHex(isDesert ? 0x9b845e : 0x353123);
      } else if (item.role === 'AmmoGreen') {
        u.uColorA.value.setHex(0x2f3b20);
        u.uColorB.value.setHex(0x253018);
        u.uColorC.value.setHex(0x3c4a2a);
        u.uColorD.value.setHex(0x1d2414);
        u.uDustColor.value.setHex(isDesert ? 0xa38e67 : 0x353123);
      }
    }
  }

  setHeadlights(on: boolean): void {
    this.headlightsOn = on;
    for (const m of this.lampMaterials) {
      m.emissiveIntensity = on ? 3.4 : 0.15;
    }
    for (const g of this.glassMaterials) {
      g.opacity = on ? 0.34 : 0.52;
    }
  }

  getTheme(): SceneTheme {
    return this.currentTheme;
  }

  isHeadlightsOn(): boolean {
    return this.headlightsOn;
  }
}
