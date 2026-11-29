import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { EnvironmentScene } from './desertScene';
import {
  createForestGroundTextures,
  createParticleTexture,
  createSkyDome,
} from './groundTextures';

function seededRand(seed: number): () => number {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function forestHeight(x: number, z: number): number {
  const r = Math.hypot(x, z);
  const padMask = THREE.MathUtils.smoothstep(r, 5.2, 15.0);
  const h1 = Math.sin(x * 0.09 + 0.5) * Math.cos(z * 0.08 - 0.3) * 1.15;
  const h2 = Math.sin(x * 0.04 - z * 0.05) * 1.35;
  return padMask * (h1 + h2 + 0.35);
}

function createGrassClusterGeometry(): THREE.BufferGeometry {
  const blades: THREE.BufferGeometry[] = [];
  const count = 7;
  for (let i = 0; i < count; i++) {
    const angle = (i / count) * Math.PI * 2 + (i % 2) * 0.25;
    const h = 0.32 + (i % 3) * 0.09;
    const blade = new THREE.ConeGeometry(0.042, h, 4);
    blade.translate(0, h * 0.5, 0);
    blade.rotateX(0.28 + (i % 2) * 0.16);
    blade.rotateY(angle);
    blade.translate(Math.cos(angle) * 0.09, 0, Math.sin(angle) * 0.09);
    blades.push(blade);
  }
  const merged = mergeGeometries(blades);
  for (const b of blades) b.dispose();
  return merged;
}

export function createForestScene(): EnvironmentScene {
  const group = new THREE.Group();
  group.name = 'ForestEnvironment';

  const sunDir = new THREE.Vector3(16, 20, -14).normalize();
  const skyDome = createSkyDome({
    topColor: 0x3b6778,
    midColor: 0x73978e,
    horizonColor: 0xaabaa3,
    groundColor: 0x2c3823,
    sunDir,
    sunColor: 0xfff0c2,
  });
  group.add(skyDome);

  const fog = new THREE.FogExp2(0x95a892, 0.0155);

  // Dappled woodland lighting illuminating hero 3/4 view clearly
  const hemi = new THREE.HemisphereLight(0xd2e7ef, 0x3b4d2b, 1.18);
  group.add(hemi);

  const sun = new THREE.DirectionalLight(0xfff4d6, 3.05);
  sun.position.copy(sunDir).multiplyScalar(34);
  sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024);
  sun.shadow.camera.near = 2;
  sun.shadow.camera.far = 65;
  sun.shadow.camera.left = -4.5;
  sun.shadow.camera.right = 4.5;
  sun.shadow.camera.top = 4.5;
  sun.shadow.camera.bottom = -4.5;
  sun.shadow.bias = -0.0004;
  group.add(sun);

  const coolFill = new THREE.DirectionalLight(0x9bc7b2, 0.85);
  coolFill.position.set(-15, 10, 14);
  group.add(coolFill);

  // Forest ground (80x80 smooth grid + MeshLambertMaterial to save iGPU fill-rate)
  const { map } = createForestGroundTextures();
  const terrainGeo = new THREE.PlaneGeometry(180, 180, 80, 80);
  terrainGeo.rotateX(-Math.PI / 2);
  const pos = terrainGeo.attributes.position;
  for (let i = 0; i < pos.count; i++) {
    const x = pos.getX(i);
    const z = pos.getZ(i);
    pos.setY(i, forestHeight(x, z));
  }
  terrainGeo.computeVertexNormals();

  const terrainMat = new THREE.MeshLambertMaterial({
    map,
    color: 0xa2b38a,
  });

  const terrain = new THREE.Mesh(terrainGeo, terrainMat);
  terrain.receiveShadow = true;
  terrain.name = 'ForestTerrain';
  group.add(terrain);

  const rand = seededRand(7723);
  const dummy = new THREE.Object3D();

  // Conifer / Pine Trees (Instanced trunks + 3 canopy tiers)
  const pineCount = 72;
  const trunkGeo = new THREE.CylinderGeometry(0.14, 0.25, 1, 7);
  trunkGeo.translate(0, 0.5, 0);
  const trunkMat = new THREE.MeshLambertMaterial({
    color: 0x453222,
    flatShading: true,
  });

  const cone1Geo = new THREE.ConeGeometry(1.5, 2.7, 9);
  cone1Geo.translate(0, 1.35, 0);
  const cone2Geo = new THREE.ConeGeometry(1.18, 2.4, 9);
  cone2Geo.translate(0, 1.2, 0);
  const cone3Geo = new THREE.ConeGeometry(0.8, 2.0, 9);
  cone3Geo.translate(0, 1.0, 0);

  const pineMat1 = new THREE.MeshLambertMaterial({ color: 0x264223, flatShading: true });
  const pineMat2 = new THREE.MeshLambertMaterial({ color: 0x2f5129, flatShading: true });
  const pineMat3 = new THREE.MeshLambertMaterial({ color: 0x3b6132, flatShading: true });

  const trunks = new THREE.InstancedMesh(trunkGeo, trunkMat, pineCount);
  const cones1 = new THREE.InstancedMesh(cone1Geo, pineMat1, pineCount);
  const cones2 = new THREE.InstancedMesh(cone2Geo, pineMat2, pineCount);
  const cones3 = new THREE.InstancedMesh(cone3Geo, pineMat3, pineCount);
  for (const m of [trunks, cones1, cones2, cones3]) {
    m.castShadow = false;
    m.receiveShadow = true;
    group.add(m);
  }

  for (let i = 0; i < pineCount; i++) {
    const angle = (i / pineCount) * Math.PI * 2 + (rand() - 0.5) * 0.28;
    const dist = 8.4 + rand() * 36;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = forestHeight(x, z);
    const scale = 0.85 + rand() * 0.95;
    const trunkH = 3.2 * scale;
    const yaw = rand() * Math.PI * 2;

    dummy.position.set(x, y - 0.1, z);
    dummy.rotation.set((rand() - 0.5) * 0.04, yaw, (rand() - 0.5) * 0.04);
    dummy.scale.set(scale, trunkH, scale);
    dummy.updateMatrix();
    trunks.setMatrixAt(i, dummy.matrix);

    dummy.position.set(x, y + 1.8 * scale, z);
    dummy.scale.set(scale, scale, scale);
    dummy.updateMatrix();
    cones1.setMatrixAt(i, dummy.matrix);

    dummy.position.set(x, y + 3.4 * scale, z);
    dummy.rotation.set(0, yaw + 0.4, 0);
    dummy.updateMatrix();
    cones2.setMatrixAt(i, dummy.matrix);

    dummy.position.set(x, y + 4.9 * scale, z);
    dummy.rotation.set(0, yaw + 0.8, 0);
    dummy.updateMatrix();
    cones3.setMatrixAt(i, dummy.matrix);
  }
  for (const m of [trunks, cones1, cones2, cones3]) {
    m.instanceMatrix.needsUpdate = true;
  }

  // Broadleaf / Birch-style trees for natural woodland variety
  const leafTreeCount = 26;
  const leafTrunkGeo = new THREE.CylinderGeometry(0.11, 0.2, 3.2, 6);
  leafTrunkGeo.translate(0, 1.6, 0);
  const leafTrunkMat = new THREE.MeshLambertMaterial({
    color: 0x574837,
    flatShading: true,
  });
  const crownGeo = new THREE.DodecahedronGeometry(1.5, 1);
  const crownMat = new THREE.MeshLambertMaterial({
    color: 0x4b6a35,
    flatShading: true,
  });

  const leafTrunks = new THREE.InstancedMesh(leafTrunkGeo, leafTrunkMat, leafTreeCount);
  const crowns = new THREE.InstancedMesh(crownGeo, crownMat, leafTreeCount * 2);
  leafTrunks.castShadow = crowns.castShadow = false;
  leafTrunks.receiveShadow = crowns.receiveShadow = true;
  group.add(leafTrunks, crowns);

  for (let i = 0; i < leafTreeCount; i++) {
    const angle = rand() * Math.PI * 2;
    const dist = 10.5 + rand() * 34;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = forestHeight(x, z);
    const s = 0.8 + rand() * 0.75;

    dummy.position.set(x, y - 0.1, z);
    dummy.rotation.set((rand() - 0.5) * 0.08, rand() * Math.PI * 2, (rand() - 0.5) * 0.08);
    dummy.scale.set(s, s, s);
    dummy.updateMatrix();
    leafTrunks.setMatrixAt(i, dummy.matrix);

    dummy.position.set(x, y + 3.4 * s, z);
    dummy.scale.set(s * 1.15, s * 0.9, s * 1.15);
    dummy.updateMatrix();
    crowns.setMatrixAt(i * 2, dummy.matrix);

    dummy.position.set(x + (rand() - 0.5) * 1.0, y + 4.1 * s, z + (rand() - 0.5) * 1.0);
    dummy.scale.set(s * 0.85, s * 0.78, s * 0.85);
    dummy.updateMatrix();
    crowns.setMatrixAt(i * 2 + 1, dummy.matrix);
  }
  leafTrunks.instanceMatrix.needsUpdate = true;
  crowns.instanceMatrix.needsUpdate = true;

  // Mossy boulders & fallen logs along the clearing border
  const rockGeo = new THREE.IcosahedronGeometry(0.85, 1);
  const rPos = rockGeo.attributes.position;
  for (let i = 0; i < rPos.count; i++) {
    const vx = rPos.getX(i);
    const vy = rPos.getY(i);
    const vz = rPos.getZ(i);
    const n = 0.82 + 0.28 * Math.sin(vx * 3.8 + vy * 2.5 + vz * 3.1);
    rPos.setXYZ(i, vx * n, vy * n * 0.68, vz * n);
  }
  rockGeo.computeVertexNormals();
  const mossRockMat = new THREE.MeshLambertMaterial({
    color: 0x4f5b48,
    flatShading: true,
  });
  const rocks = new THREE.InstancedMesh(rockGeo, mossRockMat, 32);
  rocks.castShadow = false;
  rocks.receiveShadow = true;
  for (let i = 0; i < 32; i++) {
    const angle = rand() * Math.PI * 2;
    const dist = 6.2 + rand() * 24;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = forestHeight(x, z);
    const s = 0.4 + rand() * 1.1;
    dummy.position.set(x, y + s * 0.2, z);
    dummy.rotation.set(rand() * 0.4, rand() * Math.PI * 2, rand() * 0.4);
    dummy.scale.set(s * 1.2, s * 0.75, s);
    dummy.updateMatrix();
    rocks.setMatrixAt(i, dummy.matrix);
  }
  rocks.instanceMatrix.needsUpdate = true;
  group.add(rocks);

  // Underbrush fern / grass blade clusters
  const tuftGeo = createGrassClusterGeometry();
  const tuftMat = new THREE.MeshLambertMaterial({
    color: 0x425e2c,
    flatShading: true,
  });
  const tuftCount = 190;
  const tufts = new THREE.InstancedMesh(tuftGeo, tuftMat, tuftCount);
  tufts.receiveShadow = true;
  for (let i = 0; i < tuftCount; i++) {
    const angle = rand() * Math.PI * 2;
    const dist = 4.6 + rand() * 26;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = forestHeight(x, z);
    const s = 0.8 + rand() * 1.1;
    dummy.position.set(x, y - 0.02, z);
    dummy.rotation.set((rand() - 0.5) * 0.15, rand() * Math.PI * 2, (rand() - 0.5) * 0.15);
    dummy.scale.set(s * 1.1, s * (0.85 + rand() * 0.55), s * 1.1);
    dummy.updateMatrix();
    tufts.setMatrixAt(i, dummy.matrix);
  }
  tufts.instanceMatrix.needsUpdate = true;
  group.add(tufts);

  // Sunlit forest pollen motes + tire earth kickup
  const particleTex = createParticleTexture();
  const moteCount = 70;
  const motePos = new Float32Array(moteCount * 3);
  const moteBase = new Float32Array(moteCount * 3);
  for (let i = 0; i < moteCount; i++) {
    const x = (rand() - 0.5) * 22;
    const y = 0.2 + rand() * 5.0;
    const z = (rand() - 0.5) * 22;
    motePos[i * 3] = moteBase[i * 3] = x;
    motePos[i * 3 + 1] = moteBase[i * 3 + 1] = y;
    motePos[i * 3 + 2] = moteBase[i * 3 + 2] = z;
  }
  const moteGeo = new THREE.BufferGeometry();
  moteGeo.setAttribute('position', new THREE.BufferAttribute(motePos, 3));
  const moteMat = new THREE.PointsMaterial({
    map: particleTex,
    color: 0xdff0bf,
    size: 0.13,
    transparent: true,
    opacity: 0.42,
    depthWrite: false,
  });
  group.add(new THREE.Points(moteGeo, moteMat));

  // Tire forest soil / mud spray particles
  const sprayCount = 48;
  const spPos = new Float32Array(sprayCount * 3);
  const spLife = new Float32Array(sprayCount);
  const spVel = new Float32Array(sprayCount * 3);
  const wheelCenters = [
    [-0.76, 0.12, -1.298],
    [0.76, 0.12, -1.298],
    [-0.76, 0.12, 1.298],
    [0.76, 0.12, 1.298],
  ];
  for (let i = 0; i < sprayCount; i++) {
    spLife[i] = rand();
    const wc = wheelCenters[i % 4];
    spPos[i * 3] = wc[0];
    spPos[i * 3 + 1] = wc[1];
    spPos[i * 3 + 2] = wc[2];
    spVel[i * 3] = (rand() - 0.5) * 0.42;
    spVel[i * 3 + 1] = 0.28 + rand() * 0.52;
    spVel[i * 3 + 2] = 1.3 + rand() * 1.3;
  }
  const spGeo = new THREE.BufferGeometry();
  spGeo.setAttribute('position', new THREE.BufferAttribute(spPos, 3));
  const spMat = new THREE.PointsMaterial({
    map: particleTex,
    color: 0x5c533c,
    size: 0.36,
    transparent: true,
    opacity: 0.32,
    depthWrite: false,
  });
  group.add(new THREE.Points(spGeo, spMat));

  let elapsed = 0;

  return {
    group,
    fog,
    skyDome,
    update(dt: number, wheelSpeed: number) {
      elapsed += dt;
      const pAttr = moteGeo.attributes.position as THREE.BufferAttribute;
      for (let i = 0; i < moteCount; i++) {
        let x = moteBase[i * 3] + Math.sin(elapsed * 0.45 + i * 0.7) * 0.65;
        let y = moteBase[i * 3 + 1] + Math.cos(elapsed * 0.6 + i) * 0.22;
        const z = moteBase[i * 3 + 2] + Math.cos(elapsed * 0.4 + i * 0.5) * 0.55;
        pAttr.setXYZ(i, x, y, z);
      }
      pAttr.needsUpdate = true;

      const absSpd = Math.abs(wheelSpeed);
      spMat.opacity = THREE.MathUtils.clamp(absSpd / 10, 0, 1) * 0.32;
      const spAttr = spGeo.attributes.position as THREE.BufferAttribute;
      const dirSign = wheelSpeed >= 0 ? 1 : -1;

      for (let i = 0; i < sprayCount; i++) {
        spLife[i] += dt * (0.85 + absSpd * 0.18);
        if (spLife[i] >= 1) {
          spLife[i] -= 1;
          const wc = wheelCenters[i % 4];
          spAttr.setXYZ(
            i,
            wc[0] + (rand() - 0.5) * 0.18,
            wc[1] + rand() * 0.08,
            wc[2] + dirSign * 0.2
          );
        } else if (absSpd > 0.25) {
          spAttr.setXYZ(
            i,
            spAttr.getX(i) + spVel[i * 3] * dt,
            spAttr.getY(i) + spVel[i * 3 + 1] * dt,
            spAttr.getZ(i) + dirSign * spVel[i * 3 + 2] * (0.3 + absSpd * 0.2) * dt
          );
        }
      }
      spAttr.needsUpdate = true;
    },
  };
}
