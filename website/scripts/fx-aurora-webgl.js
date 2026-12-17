(() => {
  const canvas = document.getElementById("auroraCanvas");
  const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  const MOODS = {
    obsidianDeck: [[0.22, 0.74, 0.97], [0.51, 0.55, 0.97], [0.2, 0.83, 0.6]],
    appleVibrancy: [[0.35, 0.78, 0.98], [0.75, 0.35, 0.95], [0.19, 0.82, 0.35]],
    auroraGlass: [[0.22, 0.91, 1.0], [0.75, 0.52, 0.99], [0.18, 0.83, 0.75]],
    carbonPrecision: [[0.27, 0.54, 1.0], [0.26, 0.75, 0.4], [0.74, 0.58, 1.0]],
    materialTonal: [[0.82, 0.74, 1.0], [0.5, 0.81, 1.0], [0.49, 0.86, 0.7]],
    swissEditorial: [[1.0, 0.23, 0.19], [0.98, 0.75, 0.14], [0.63, 0.63, 0.67]],
    neoBrutal: [[0.0, 0.82, 1.0], [0.98, 0.8, 0.08], [1.0, 0.18, 0.58]]
  };

  let curMood = MOODS[document.documentElement.dataset.stageMood] || MOODS.auroraGlass;
  let c1 = curMood[0].slice();
  let c2 = curMood[1].slice();
  let c3 = curMood[2].slice();
  let isLightTarget = 0;
  let isLight = 0;
  let mouse = { x: 0.5, y: 0.35, tx: 0.5, ty: 0.35 };
  let scrollNorm = 0;
  let startTime = performance.now();
  let rafId = 0;

  function syncEnvironment(snapLight = false) {
    const moodKey = document.documentElement.dataset.stageMood || "auroraGlass";
    curMood = MOODS[moodKey] || MOODS.auroraGlass;
    const meta = document.querySelector('meta[name="color-scheme"]');
    const content = meta ? meta.getAttribute("content") : "light dark";
    const lightNow = content === "light" || (content !== "dark" && !window.matchMedia("(prefers-color-scheme: dark)").matches);
    isLightTarget = lightNow ? 1 : 0;
    if (snapLight) isLight = isLightTarget;
  }

  function lerpColors() {
    const k = 0.06;
    for (let i = 0; i < 3; i++) {
      c1[i] += (curMood[0][i] - c1[i]) * k;
      c2[i] += (curMood[1][i] - c2[i]) * k;
      c3[i] += (curMood[2][i] - c3[i]) * k;
    }
    isLight += (isLightTarget - isLight) * 0.09;
    mouse.x += (mouse.tx - mouse.x) * 0.06;
    mouse.y += (mouse.ty - mouse.y) * 0.06;
    const maxS = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    scrollNorm = Math.min(1, Math.max(0, window.scrollY / maxS));
  }

  function initWebGL2() {
    if (!canvas) return null;
    const gl = canvas.getContext("webgl2", { antialias: false, alpha: false, powerPreference: "low-power" });
    if (!gl) return null;

    const vertSrc = `#version 300 es
      out vec2 v_uv;
      void main() {
        vec2 pos = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);
        v_uv = pos * 0.5 + 0.5;
        gl_Position = vec4(pos, 0.0, 1.0);
      }`;

    const fragSrc = `#version 300 es
      precision highp float;
      in vec2 v_uv;
      out vec4 fragColor;
      uniform float u_time;
      uniform vec2 u_res;
      uniform vec2 u_mouse;
      uniform float u_scroll;
      uniform float u_energy;
      uniform float u_light;
      uniform vec3 u_c1;
      uniform vec3 u_c2;
      uniform vec3 u_c3;

      float ribbon(vec2 p, float t, float freq, float phase) {
        float w1 = sin(p.x * freq + t * 0.72 + phase + cos(p.y * 1.4 - t * 0.4));
        float w2 = cos(p.x * freq * 1.6 - t * 0.52 + p.y * 1.9);
        float d = abs(p.y - (w1 * 0.24 + w2 * 0.14));
        return exp(-d * 4.4);
      }

      void main() {
        vec2 uv = v_uv;
        float aspect = u_res.x / max(u_res.y, 1.0);
        vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
        vec2 m = (vec2(u_mouse.x, 1.0 - u_mouse.y) - 0.5) * vec2(aspect, 1.0);

        float t = u_time * (0.28 + u_energy * 0.26);
        p += (m - p) * 0.14 * exp(-length(p - m) * 1.8);
        p.y += u_scroll * 0.45 - 0.18;

        float r1 = ribbon(p, t, 2.2, 0.0);
        float r2 = ribbon(p * vec2(1.15, 0.92) + vec2(0.25, -0.14), t * 1.18, 2.8, 2.1);
        float r3 = ribbon(p * vec2(0.85, 1.1) + vec2(-0.3, 0.18), -t * 0.85, 1.9, 4.3);

        float vignette = smoothstep(1.35, 0.18, length(p * vec2(0.75, 0.9)));
        float pointerGlow = exp(-length(p - m) * 2.4) * 0.36;

        vec3 darkBase = vec3(0.018, 0.025, 0.052);
        vec3 darkAurora = darkBase
          + u_c1 * (r1 * 0.34 + pointerGlow * 0.45)
          + u_c2 * (r2 * 0.32)
          + u_c3 * (r3 * 0.25);
        darkAurora = mix(darkBase, darkAurora, 0.48 + 0.52 * vignette);

        vec3 lightBase = vec3(0.956, 0.969, 0.994);
        vec3 lightAurora = mix(
          lightBase,
          mix(u_c1, u_c2, 0.5) * 0.35 + vec3(0.66),
          clamp(r1 * 0.22 + r2 * 0.18 + r3 * 0.15 + pointerGlow * 0.25, 0.0, 0.42)
        );

        vec3 col = mix(darkAurora, lightAurora, u_light);
        fragColor = vec4(col, 1.0);
      }`;

    const compile = (type, src) => {
      const sh = gl.createShader(type);
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) return null;
      return sh;
    };

    const vs = compile(gl.VERTEX_SHADER, vertSrc);
    const fs = compile(gl.FRAGMENT_SHADER, fragSrc);
    if (!vs || !fs) return null;

    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return null;

    const loc = {
      time: gl.getUniformLocation(prog, "u_time"),
      res: gl.getUniformLocation(prog, "u_res"),
      mouse: gl.getUniformLocation(prog, "u_mouse"),
      scroll: gl.getUniformLocation(prog, "u_scroll"),
      energy: gl.getUniformLocation(prog, "u_energy"),
      light: gl.getUniformLocation(prog, "u_light"),
      c1: gl.getUniformLocation(prog, "u_c1"),
      c2: gl.getUniformLocation(prog, "u_c2"),
      c3: gl.getUniformLocation(prog, "u_c3")
    };

    return (nowSec, energy) => {
      const dpr = Math.min(window.devicePixelRatio || 1, 1.5);
      const w = Math.max(1, Math.round(window.innerWidth * dpr));
      const h = Math.max(1, Math.round(window.innerHeight * dpr));
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
      gl.viewport(0, 0, w, h);
      gl.useProgram(prog);
      gl.uniform1f(loc.time, nowSec);
      gl.uniform2f(loc.res, w, h);
      gl.uniform2f(loc.mouse, mouse.x, mouse.y);
      gl.uniform1f(loc.scroll, scrollNorm);
      gl.uniform1f(loc.energy, energy);
      gl.uniform1f(loc.light, isLight);
      gl.uniform3f(loc.c1, c1[0], c1[1], c1[2]);
      gl.uniform3f(loc.c2, c2[0], c2[1], c2[2]);
      gl.uniform3f(loc.c3, c3[0], c3[1], c3[2]);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    };
  }

  function initCanvas2DFallback() {
    if (!canvas) return () => {};
    const ctx = canvas.getContext("2d");
    const toCss = (v, a) => `rgba(${Math.round(v[0] * 255)},${Math.round(v[1] * 255)},${Math.round(v[2] * 255)},${a})`;
    return (nowSec) => {
      if (!ctx) return;
      const w = window.innerWidth;
      const h = window.innerHeight;
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
      ctx.fillStyle = isLight > 0.5 ? "#eef4fb" : "#060812";
      ctx.fillRect(0, 0, w, h);
      const orbs = [
        [c1, 0.25 + Math.sin(nowSec * 0.4) * 0.12, 0.28 + Math.cos(nowSec * 0.3) * 0.08, 0.55],
        [c2, 0.72 + Math.cos(nowSec * 0.35) * 0.12, 0.38 + Math.sin(nowSec * 0.25) * 0.1, 0.52],
        [c3, mouse.x, mouse.y, 0.44]
      ];
      orbs.forEach(([col, ox, oy, rNorm]) => {
        const rad = Math.max(w, h) * rNorm;
        const g = ctx.createRadialGradient(ox * w, oy * h, 0, ox * w, oy * h, rad);
        g.addColorStop(0, toCss(col, isLight > 0.5 ? 0.26 : 0.34));
        g.addColorStop(1, toCss(col, 0));
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, w, h);
      });
    };
  }

  window.addEventListener("DOMContentLoaded", () => {
    syncEnvironment();
    isLight = isLightTarget;
    const renderGL = initWebGL2();
    const renderFrame = renderGL || initCanvas2DFallback();
    window.__hogwatchAuroraMode = renderGL ? "webgl2" : "canvas2d";

    const loop = (now) => {
      rafId = 0;
      lerpColors();
      const snap = window.HogWatchTelemetry ? window.HogWatchTelemetry.getSnapshot() : { cpu: 42 };
      const energy = Math.min(1.5, Math.max(0.25, snap.cpu / 65));
      renderFrame((now - startTime) * 0.001, energy);
      if (!document.hidden && !reduced) {
        rafId = requestAnimationFrame(loop);
      }
    };

    rafId = requestAnimationFrame(loop);
    window.addEventListener("pointermove", (e) => {
      mouse.tx = e.clientX / Math.max(1, window.innerWidth);
      mouse.ty = e.clientY / Math.max(1, window.innerHeight);
    }, { passive: true });
    window.addEventListener("hogwatch:schemechange", () => {
      syncEnvironment(true);
      if (reduced || document.hidden) requestAnimationFrame(loop);
    });
    window.addEventListener("hogwatch:moodchange", () => {
      syncEnvironment();
      if (reduced) requestAnimationFrame(loop);
    });
    document.addEventListener("visibilitychange", () => {
      if (!document.hidden && !reduced && !rafId) rafId = requestAnimationFrame(loop);
    });
  });
})();
