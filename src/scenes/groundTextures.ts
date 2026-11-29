import * as THREE from 'three';

function pseudoRandom(seed: number): () => number {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

export function createDesertGroundTextures(): {
  map: THREE.CanvasTexture;
} {
  const size = 512;
  const colorCanvas = document.createElement('canvas');
  colorCanvas.width = size;
  colorCanvas.height = size;
  const ctx = colorCanvas.getContext('2d')!;

  const cImg = ctx.createImageData(size, size);
  const rand = pseudoRandom(4219);

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const u = (x / size) * Math.PI * 2;
      const v = (y / size) * Math.PI * 2;

      // Seamless periodic sand wind ripples with baked directional shading
      const ripple =
        Math.sin(v * 14 + Math.sin(u * 2) * 1.6) * 0.5 +
        Math.sin(v * 28 + u * 2 + 1.2) * 0.25 +
        Math.cos(u * 3 + v * 7) * 0.15;

      const grain = (rand() - 0.5) * 18;
      const r = Math.min(255, Math.max(0, 210 + ripple * 16 + grain));
      const g = Math.min(255, Math.max(0, 179 + ripple * 13 + grain * 0.85));
      const b = Math.min(255, Math.max(0, 130 + ripple * 10 + grain * 0.7));

      const idx = (y * size + x) * 4;
      cImg.data[idx] = r;
      cImg.data[idx + 1] = g;
      cImg.data[idx + 2] = b;
      cImg.data[idx + 3] = 255;
    }
  }

  ctx.putImageData(cImg, 0, 0);

  const map = new THREE.CanvasTexture(colorCanvas);
  map.wrapS = map.wrapT = THREE.RepeatWrapping;
  map.repeat.set(22, 22);
  map.colorSpace = THREE.SRGBColorSpace;
  map.anisotropy = 4;

  return { map };
}

export function createForestGroundTextures(): {
  map: THREE.CanvasTexture;
} {
  const size = 512;
  const colorCanvas = document.createElement('canvas');
  colorCanvas.width = size;
  colorCanvas.height = size;
  const ctx = colorCanvas.getContext('2d')!;

  const cImg = ctx.createImageData(size, size);
  const rand = pseudoRandom(8841);

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const u = (x / size) * Math.PI * 2;
      const v = (y / size) * Math.PI * 2;

      const mossPatch =
        Math.sin(u * 3 + Math.cos(v * 2)) * 0.35 +
        Math.cos(v * 4 - Math.sin(u * 3)) * 0.35 +
        Math.sin((u + v) * 6) * 0.2;

      const speck = rand();
      const grain = (rand() - 0.5) * 20;

      // Mix dark forest soil, moss green, and pine needle litter
      let r = 68 + mossPatch * 18 + grain;
      let g = 79 + mossPatch * 26 + grain;
      let b = 46 + mossPatch * 11 + grain * 0.7;

      if (speck > 0.94) {
        r += 28;
        g += 18;
        b += 6;
      } else if (speck < 0.08) {
        r -= 16;
        g -= 18;
        b -= 12;
      }

      const idx = (y * size + x) * 4;
      cImg.data[idx] = Math.min(255, Math.max(0, r));
      cImg.data[idx + 1] = Math.min(255, Math.max(0, g));
      cImg.data[idx + 2] = Math.min(255, Math.max(0, b));
      cImg.data[idx + 3] = 255;
    }
  }

  ctx.putImageData(cImg, 0, 0);

  const map = new THREE.CanvasTexture(colorCanvas);
  map.wrapS = map.wrapT = THREE.RepeatWrapping;
  map.repeat.set(26, 26);
  map.colorSpace = THREE.SRGBColorSpace;
  map.anisotropy = 4;

  return { map };
}

export function createParticleTexture(): THREE.CanvasTexture {
  const size = 64;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d')!;

  const grad = ctx.createRadialGradient(size / 2, size / 2, 2, size / 2, size / 2, size / 2);
  grad.addColorStop(0, 'rgba(255, 255, 255, 0.9)');
  grad.addColorStop(0.45, 'rgba(255, 255, 255, 0.45)');
  grad.addColorStop(1, 'rgba(255, 255, 255, 0.0)');

  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, size, size);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export function createSkyDome(opts: {
  topColor: number;
  midColor: number;
  horizonColor: number;
  groundColor: number;
  sunDir: THREE.Vector3;
  sunColor: number;
}): THREE.Mesh {
  const geo = new THREE.SphereGeometry(210, 32, 24);
  const mat = new THREE.ShaderMaterial({
    side: THREE.BackSide,
    depthWrite: false,
    uniforms: {
      uTopColor: { value: new THREE.Color(opts.topColor) },
      uMidColor: { value: new THREE.Color(opts.midColor) },
      uHorizonColor: { value: new THREE.Color(opts.horizonColor) },
      uGroundColor: { value: new THREE.Color(opts.groundColor) },
      uSunDir: { value: opts.sunDir.clone().normalize() },
      uSunColor: { value: new THREE.Color(opts.sunColor) },
    },
    vertexShader: /* glsl */ `
      varying vec3 vWorldDir;
      void main() {
        vec4 wp = modelMatrix * vec4(position, 1.0);
        vWorldDir = normalize(wp.xyz);
        gl_Position = projectionMatrix * viewMatrix * wp;
      }
    `,
    fragmentShader: /* glsl */ `
      varying vec3 vWorldDir;
      uniform vec3 uTopColor;
      uniform vec3 uMidColor;
      uniform vec3 uHorizonColor;
      uniform vec3 uGroundColor;
      uniform vec3 uSunDir;
      uniform vec3 uSunColor;

      void main() {
        vec3 dir = normalize(vWorldDir);
        float h = dir.y;

        vec3 col = uHorizonColor;
        if (h >= 0.0) {
          float t1 = smoothstep(0.0, 0.25, h);
          float t2 = smoothstep(0.18, 0.85, h);
          col = mix(uHorizonColor, uMidColor, t1);
          col = mix(col, uTopColor, t2);
        } else {
          col = mix(uHorizonColor, uGroundColor, smoothstep(0.0, -0.25, h));
        }

        float sunDot = max(dot(dir, uSunDir), 0.0);
        col += uSunColor * pow(sunDot, 22.0) * 0.42;
        col += uSunColor * pow(sunDot, 240.0) * 1.1;

        gl_FragColor = vec4(col, 1.0);
      }
    `,
  });

  const mesh = new THREE.Mesh(geo, mat);
  mesh.name = 'SkyDome';
  return mesh;
}
