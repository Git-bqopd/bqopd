// =============================================================================
// TERMINAL // SINGLE-WORLD SMARTPHONE WEBAR TABLETOP & SYNTH-TAPE ENGINE
// - Rear camera stream (`getUserMedia` environment facing) + desktop fallback
// - Three.js WebGL + GLTFLoader rendering bundled Kenney CC0 `.glb` miniatures
// - 1 Positional Anchor QR tracker + Scan-Once (+5 QR) BarcodeDetector / jsQR
// - Raycast tap-to-move on the 8x10 tactical warehouse grid
// - Web Audio API synth-punk cassette loop for Razor's mixtape
// =============================================================================

(function () {
  const instances = new Map();
  let threePromise = null;
  let jsQrPromise = null;
  let audioCtx = null;
  let mixtapeTimer = null;
  let mixtapePlaying = false;

  async function ensureThree() {
    if (window.__TERMINAL_THREE__) return window.__TERMINAL_THREE__;
    if (!threePromise) {
      threePromise = (async () => {
        const THREE = await import('https://esm.sh/three@0.169.0');
        const { GLTFLoader } = await import(
          'https://esm.sh/three@0.169.0/examples/jsm/loaders/GLTFLoader.js'
        );
        window.__TERMINAL_THREE__ = { THREE, GLTFLoader };
        return window.__TERMINAL_THREE__;
      })();
    }
    return threePromise;
  }

  async function ensureJsQr() {
    if (typeof window.jsQR === 'function') return window.jsQR;
    if (!jsQrPromise) {
      jsQrPromise = new Promise((resolve) => {
        const s = document.createElement('script');
        s.src = 'https://cdn.jsdelivr.net/npm/jsqr@1.4.0/dist/jsQR.min.js';
        s.async = true;
        s.onload = () => resolve(window.jsQR || null);
        s.onerror = () => resolve(null);
        document.head.appendChild(s);
      });
    }
    return jsQrPromise;
  }

  // --- Web Audio Synth-Punk Mixtape ("CHROME RUST VOL. 4") ---
  window.playTerminalMixtapeSynth = function (shouldPlay) {
    if (!shouldPlay) {
      mixtapePlaying = false;
      if (mixtapeTimer) {
        clearInterval(mixtapeTimer);
        mixtapeTimer = null;
      }
      return;
    }
    if (mixtapePlaying) return;
    try {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) return;
      if (!audioCtx) audioCtx = new Ctx();
      if (audioCtx.state === 'suspended') audioCtx.resume();

      mixtapePlaying = true;
      // Cyberpunk minor-pentatonic bass + lead pattern (77-42 cadence!)
      const bassNotes = [110, 110, 130.81, 146.83, 110, 164.81, 146.83, 130.81];
      let step = 0;

      mixtapeTimer = setInterval(() => {
        if (!mixtapePlaying || !audioCtx) return;
        const now = audioCtx.currentTime;
        const freq = bassNotes[step % bassNotes.length];

        const osc = audioCtx.createOscillator();
        const gain = audioCtx.createGain();
        osc.type = step % 4 === 3 ? 'square' : 'sawtooth';
        osc.frequency.setValueAtTime(freq, now);
        if (step % 2 === 1) {
          osc.frequency.exponentialRampToValueAtTime(freq * 2, now + 0.12);
        }

        gain.gain.setValueAtTime(0.06, now);
        gain.gain.exponentialRampToValueAtTime(0.001, now + 0.19);

        osc.connect(gain);
        gain.connect(audioCtx.destination);
        osc.start(now);
        osc.stop(now + 0.2);
        step++;
      }, 220);

      // Auto-stop after ~14 seconds so it feels like a crisp cassette preview
      setTimeout(() => {
        if (mixtapePlaying) window.playTerminalMixtapeSynth(false);
      }, 14000);
    } catch (err) {
      console.warn('[TerminalWebAr] Audio synth unavailable:', err);
    }
  };

  window.mountTerminalWebAr = async function (
    containerId,
    sceneJson,
    onQrDetected,
    onTileTapped
  ) {
    const host = document.getElementById(containerId);
    if (!host) return;

    if (instances.has(containerId)) {
      window.updateTerminalWebArScene(containerId, sceneJson);
      return;
    }

    let sceneData = {};
    try {
      sceneData = JSON.parse(sceneJson);
    } catch (_) {}

    host.innerHTML = '';
    host.style.position = 'relative';
    host.style.overflow = 'hidden';
    host.style.background = '#050811';
    host.style.userSelect = 'none';

    // 1. Rear Smartphone Camera Layer
    const video = document.createElement('video');
    video.setAttribute('playsinline', 'true');
    video.setAttribute('autoplay', 'true');
    video.muted = true;
    video.style.cssText =
      'position:absolute;inset:0;width:100%;height:100%;object-fit:cover;opacity:0.78;z-index:1;';
    host.appendChild(video);

    // Cyberpunk Tabletop Fallback Backdrop (visible before camera starts or on desktop without camera)
    const fallbackBg = document.createElement('div');
    fallbackBg.style.cssText =
      'position:absolute;inset:0;z-index:0;background:radial-gradient(circle at 50% 35%, #0f291e 0%, #050811 75%);';
    host.appendChild(fallbackBg);

    // 2. Three.js Transparent AR Hologram Canvas Layer
    const glWrap = document.createElement('div');
    glWrap.style.cssText = 'position:absolute;inset:0;z-index:2;';
    host.appendChild(glWrap);

    // 3. Tactical Reticle & Anchor Status HUD Overlay
    const hud = document.createElement('div');
    hud.style.cssText =
      'position:absolute;top:8px;left:8px;right:8px;z-index:3;display:flex;justify-content:space-between;align-items:center;pointer-events:none;font-family:monospace;font-size:10px;';
    const statusPill = document.createElement('div');
    statusPill.style.cssText =
      'background:rgba(5,8,17,0.82);border:1px solid #00FF41;color:#00FF41;padding:3px 7px;border-radius:4px;';
    statusPill.textContent = 'INITIALIZING WEBAR OPTICS...';
    const hintPill = document.createElement('div');
    hintPill.style.cssText =
      'background:rgba(5,8,17,0.82);border:1px solid #EC4899;color:#f8fafc;padding:3px 7px;border-radius:4px;';
    hintPill.textContent = 'TAP GRID TILE TO MOVE · DRAG TO ORBIT';
    hud.appendChild(statusPill);
    hud.appendChild(hintPill);
    host.appendChild(hud);

    const scanReticle = document.createElement('div');
    scanReticle.style.cssText =
      'display:none;position:absolute;top:50%;left:50%;width:150px;height:150px;transform:translate(-50%,-50%);border:2px dashed #EC4899;box-shadow:0 0 24px rgba(236,72,153,0.45);border-radius:10px;z-index:3;pointer-events:none;align-items:flex-end;justify-content:center;padding-bottom:6px;color:#EC4899;font-family:monospace;font-size:10px;font-weight:bold;background:rgba(236,72,153,0.06);';
    scanReticle.textContent = 'AIM AT PLAYER / ITEM QR';
    host.appendChild(scanReticle);

    const inst = {
      containerId,
      host,
      video,
      glWrap,
      statusPill,
      scanReticle,
      stream: null,
      disposed: false,
      scanOnceActive: false,
      anchorLocked: true,
      sceneData,
      onQrDetected,
      onTileTapped,
      glbCache: new Map(),
      unitMeshes: new Map(),
      soundRing: null,
      yaw: 0.0,
      pitch: 0.92,
      zoom: 10.5,
      anchorOffsetX: 0,
      anchorOffsetZ: 0,
      rafId: 0,
      qrTimer: null,
      renderer: null,
      rebuildScene: null,
    };
    instances.set(containerId, inst);

    // Start rear camera asynchronously
    if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
      navigator.mediaDevices
        .getUserMedia({
          video: {
            facingMode: { ideal: 'environment' },
            width: { ideal: 960 },
            height: { ideal: 720 },
          },
          audio: false,
        })
        .then((stream) => {
          if (inst.disposed) {
            stream.getTracks().forEach((t) => t.stop());
            return;
          }
          inst.stream = stream;
          video.srcObject = stream;
          video.play().catch(() => {});
          statusPill.textContent =
            'CAMERA LIVE · 1 ANCHOR LOCKED [' +
            (inst.sceneData.anchorMarkerId || 'QR-7G-WH01') +
            ']';
          startQrScannerLoop(inst);
        })
        .catch(() => {
          if (!inst.disposed) {
            video.style.display = 'none';
            statusPill.textContent =
              'SIMULATED TABLETOP OPTICS · 1 ANCHOR [' +
              (inst.sceneData.anchorMarkerId || 'QR-7G-WH01') +
              ']';
          }
        });
    } else {
      video.style.display = 'none';
      statusPill.textContent =
        'TABLETOP HOLO-GRID · ANCHOR [' +
        (inst.sceneData.anchorMarkerId || 'QR-7G-WH01') +
        ']';
    }

    // Boot Three.js + GLTFLoader scene
    try {
      const { THREE, GLTFLoader } = await ensureThree();
      if (inst.disposed) return;
      initThreeTabletop(inst, THREE, GLTFLoader);
    } catch (err) {
      console.warn('[TerminalWebAr] Three.js fallback to 2D canvas:', err);
      initCanvas2dFallback(inst);
    }
  };

  function startQrScannerLoop(inst) {
    const offscreen = document.createElement('canvas');
    offscreen.width = 320;
    offscreen.height = 240;
    const ctx = offscreen.getContext('2d', { willReadFrequently: true });
    let detector = null;
    if ('BarcodeDetector' in window) {
      try {
        detector = new window.BarcodeDetector({ formats: ['qr_code'] });
      } catch (_) {}
    } else {
      ensureJsQr();
    }

    inst.qrTimer = setInterval(async () => {
      if (inst.disposed || !inst.video || inst.video.readyState < 2) return;
      try {
        ctx.drawImage(inst.video, 0, 0, offscreen.width, offscreen.height);
        let rawCode = null;
        let centerNormX = 0.5;
        let centerNormY = 0.5;

        if (detector) {
          const codes = await detector.detect(offscreen);
          if (codes && codes.length > 0) {
            rawCode = codes[0].rawValue;
            const bb = codes[0].boundingBox;
            if (bb) {
              centerNormX = (bb.x + bb.width * 0.5) / offscreen.width;
              centerNormY = (bb.y + bb.height * 0.5) / offscreen.height;
            }
          }
        } else if (typeof window.jsQR === 'function') {
          const imgData = ctx.getImageData(0, 0, offscreen.width, offscreen.height);
          const qr = window.jsQR(imgData.data, offscreen.width, offscreen.height);
          if (qr && qr.data) {
            rawCode = qr.data;
            if (qr.location && qr.location.topLeftCorner) {
              centerNormX = qr.location.topLeftCorner.x / offscreen.width;
              centerNormY = qr.location.topLeftCorner.y / offscreen.height;
            }
          }
        }

        if (!rawCode) return;
        const clean = String(rawCode).trim();
        const anchorId = String(inst.sceneData.anchorShortCode || '7GWH01').toUpperCase();

        // If scanning the primary anchor sheet, gently align positional grid offset!
        if (!inst.scanOnceActive && clean.toUpperCase().includes(anchorId)) {
          inst.anchorOffsetX = (centerNormX - 0.5) * 2.2;
          inst.anchorOffsetZ = (centerNormY - 0.5) * 2.2;
          inst.statusPill.textContent = 'OPTICAL ANCHOR TRACKED: ' + anchorId;
          return;
        }

        // If in Scan-Once (+5 QR) participant ingest mode, emit to Dart!
        if (inst.scanOnceActive && inst.onQrDetected) {
          inst.scanOnceActive = false;
          inst.scanReticle.style.display = 'none';
          inst.statusPill.textContent = 'QR INGESTED: ' + clean;
          // Extract trailing shortcode if QR contains a full URL like https://bqopd.com/s/7GDS01
          const parts = clean.split('/').filter(Boolean);
          const token = parts.length > 0 ? parts[parts.length - 1] : clean;
          inst.onQrDetected(token);
        }
      } catch (_) {}
    }, 220);
  }

  function initThreeTabletop(inst, THREE, GLTFLoader) {
    const w = Math.max(280, inst.glWrap.clientWidth || 360);
    const h = Math.max(240, inst.glWrap.clientHeight || 300);

    const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(w, h);
    renderer.setClearColor(0x000000, 0);
    inst.glWrap.appendChild(renderer.domElement);
    inst.renderer = renderer;

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(46, w / h, 0.1, 100);

    const hemi = new THREE.HemisphereLight(0xa7f3d0, 0x0f172a, 1.35);
    scene.add(hemi);
    const dir = new THREE.DirectionalLight(0xffffff, 1.15);
    dir.position.set(6, 12, 8);
    scene.add(dir);

    const boardRoot = new THREE.Group();
    scene.add(boardRoot);

    const staticGroup = new THREE.Group();
    const dynamicGroup = new THREE.Group();
    boardRoot.add(staticGroup);
    boardRoot.add(dynamicGroup);

    // Invisible ground plane for touch/click raycasting onto the 8x10 grid
    const pickPlane = new THREE.Mesh(
      new THREE.PlaneGeometry(30, 30),
      new THREE.MeshBasicMaterial({ visible: false })
    );
    pickPlane.rotation.x = -Math.PI / 2;
    boardRoot.add(pickPlane);

    const loader = new GLTFLoader();

    function loadGlbTemplate(path) {
      if (inst.glbCache.has(path)) return inst.glbCache.get(path);
      const p = new Promise((resolve) => {
        loader.load(
          path,
          (gltf) => resolve(gltf.scene),
          undefined,
          () => {
            const fallback = new THREE.Mesh(
              new THREE.BoxGeometry(0.5, 0.5, 0.5),
              new THREE.MeshStandardMaterial({ color: 0x00ff41 })
            );
            fallback.position.y = 0.25;
            const g = new THREE.Group();
            g.add(fallback);
            resolve(g);
          }
        );
      });
      inst.glbCache.set(path, p);
      return p;
    }

    function gridToWorld(gx, gy, gridW, gridH) {
      return {
        x: gx - (gridW - 1) / 2,
        z: gy - (gridH - 1) / 2,
      };
    }

    let lastStaticKey = '';

    async function rebuildScene() {
      if (inst.disposed) return;
      const d = inst.sceneData || {};
      const gridW = d.width || 8;
      const gridH = d.height || 10;

      // Rebuild static architecture & grid lines when room changes
      const staticKey = `${d.roomId || 'wh'}_${gridW}x${gridH}_${(d.tiles || []).length}`;
      if (staticKey !== lastStaticKey) {
        lastStaticKey = staticKey;
        staticGroup.clear();

        // Translucent neon fanzine page base plate
        const baseGeo = new THREE.PlaneGeometry(gridW, gridH);
        const baseMat = new THREE.MeshBasicMaterial({
          color: 0x051b14,
          transparent: true,
          opacity: 0.44,
          side: THREE.DoubleSide,
        });
        const baseMesh = new THREE.Mesh(baseGeo, baseMat);
        baseMesh.rotation.x = -Math.PI / 2;
        baseMesh.position.y = -0.01;
        staticGroup.add(baseMesh);

        // Tactical grid lines matching 8x10 cells
        const lineMat = new THREE.LineBasicMaterial({
          color: 0x00ff41,
          transparent: true,
          opacity: 0.55,
        });
        const pts = [];
        const halfW = gridW / 2;
        const halfH = gridH / 2;
        for (let x = 0; x <= gridW; x++) {
          pts.push(new THREE.Vector3(x - halfW, 0.01, -halfH));
          pts.push(new THREE.Vector3(x - halfW, 0.01, halfH));
        }
        for (let y = 0; y <= gridH; y++) {
          pts.push(new THREE.Vector3(-halfW, 0.01, y - halfH));
          pts.push(new THREE.Vector3(halfW, 0.01, y - halfH));
        }
        const lineGeo = new THREE.BufferGeometry().setFromPoints(pts);
        staticGroup.add(new THREE.LineSegments(lineGeo, lineMat));

        // Load Kenney `.glb` walls, shutter doors, desks & cargo cover
        for (const tile of d.tiles || []) {
          if (!tile.glbPath) continue;
          const tmpl = await loadGlbTemplate(tile.glbPath);
          if (inst.disposed) return;
          const clone = tmpl.clone(true);
          const wp = gridToWorld(tile.x, tile.y, gridW, gridH);
          clone.position.set(wp.x, 0, wp.z);
          staticGroup.add(clone);
        }
      }

      // Rebuild interactive props & living/dead character miniatures
      dynamicGroup.clear();
      inst.unitMeshes.clear();
      inst.soundRing = null;

      for (const prop of d.props || []) {
        if (!prop.glbPath) continue;
        const tmpl = await loadGlbTemplate(prop.glbPath);
        if (inst.disposed) return;
        const clone = tmpl.clone(true);
        const wp = gridToWorld(prop.x, prop.y, gridW, gridH);
        clone.position.set(wp.x, 0, wp.z);
        dynamicGroup.add(clone);

        if (prop.isBoombox) {
          const ringGeo = new THREE.RingGeometry(0.28, 0.36, 24);
          const ringMat = new THREE.MeshBasicMaterial({
            color: 0xec4899,
            side: THREE.DoubleSide,
            transparent: true,
            opacity: 0.85,
          });
          const ring = new THREE.Mesh(ringGeo, ringMat);
          ring.rotation.x = -Math.PI / 2;
          ring.position.set(wp.x, 0.12, wp.z);
          dynamicGroup.add(ring);
          inst.soundRing = ring;
        }
      }

      for (const unit of d.units || []) {
        if (!unit.glbPath) continue;
        const tmpl = await loadGlbTemplate(unit.glbPath);
        if (inst.disposed) return;
        const holder = new THREE.Group();
        const clone = tmpl.clone(true);
        if (!unit.isAlive) {
          // Knocked flat on the warehouse floor!
          clone.rotation.x = -Math.PI / 2;
          clone.position.y = 0.12;
        }
        holder.add(clone);

        // Selection / faction base ring
        const ringColor = !unit.isAlive
          ? 0xff3b30
          : unit.isSelected
            ? 0x00ff41
            : unit.isHostile
              ? 0xec4899
              : 0x38bdf8;
        const baseRing = new THREE.Mesh(
          new THREE.RingGeometry(0.32, unit.isSelected ? 0.45 : 0.39, 24),
          new THREE.MeshBasicMaterial({
            color: ringColor,
            side: THREE.DoubleSide,
          })
        );
        baseRing.rotation.x = -Math.PI / 2;
        baseRing.position.y = 0.02;
        holder.add(baseRing);

        const wp = gridToWorld(unit.x, unit.y, gridW, gridH);
        holder.position.set(wp.x, 0, wp.z);
        holder.userData = { isAlive: unit.isAlive, phase: (unit.x + unit.y) * 0.7 };
        dynamicGroup.add(holder);
        inst.unitMeshes.set(unit.id, holder);
      }
    }

    inst.rebuildScene = rebuildScene;
    rebuildScene();

    // Pointer drag-to-orbit + tap-to-move raycaster
    let pointerDown = false;
    let moved = false;
    let startX = 0;
    let startY = 0;
    const raycaster = new THREE.Raycaster();
    const ndc = new THREE.Vector2();

    const dom = renderer.domElement;
    dom.style.touchAction = 'none';

    dom.addEventListener('pointerdown', (e) => {
      pointerDown = true;
      moved = false;
      startX = e.clientX;
      startY = e.clientY;
    });

    dom.addEventListener('pointermove', (e) => {
      if (!pointerDown) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      if (Math.abs(dx) > 4 || Math.abs(dy) > 4) moved = true;
      inst.yaw -= dx * 0.008;
      inst.pitch = Math.max(0.42, Math.min(1.42, inst.pitch + dy * 0.008));
      startX = e.clientX;
      startY = e.clientY;
    });

    dom.addEventListener('pointerup', (e) => {
      if (!pointerDown) return;
      pointerDown = false;
      if (moved) return;

      const rect = dom.getBoundingClientRect();
      ndc.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
      ndc.y = -((e.clientY - rect.top) / rect.height) * 2 + 1;
      raycaster.setFromCamera(ndc, camera);
      const hits = raycaster.intersectObject(pickPlane, false);
      if (hits && hits.length > 0) {
        const localPt = boardRoot.worldToLocal(hits[0].point.clone());
        const d = inst.sceneData || {};
        const gridW = d.width || 8;
        const gridH = d.height || 10;
        const gx = Math.round(localPt.x + (gridW - 1) / 2);
        const gy = Math.round(localPt.z + (gridH - 1) / 2);
        if (gx >= 0 && gx < gridW && gy >= 0 && gy < gridH && inst.onTileTapped) {
          inst.onTileTapped(gx, gy);
        }
      }
    });

    dom.addEventListener(
      'wheel',
      (e) => {
        e.preventDefault();
        inst.zoom = Math.max(5.5, Math.min(16.0, inst.zoom + e.deltaY * 0.006));
      },
      { passive: false }
    );

    const clockStart = performance.now();
    function animate(now) {
      if (inst.disposed) return;
      inst.rafId = requestAnimationFrame(animate);

      const cw = inst.glWrap.clientWidth;
      const ch = inst.glWrap.clientHeight;
      if (cw > 0 && ch > 0 && (dom.width !== cw || dom.height !== ch)) {
        renderer.setSize(cw, ch, false);
        camera.aspect = cw / ch;
        camera.updateProjectionMatrix();
      }

      const t = (now - clockStart) * 0.001;

      // Smoothly ease boardRoot toward optical QR anchor position
      boardRoot.position.x += (inst.anchorOffsetX - boardRoot.position.x) * 0.12;
      boardRoot.position.z += (inst.anchorOffsetZ - boardRoot.position.z) * 0.12;

      // Orbit camera around tabletop center
      camera.position.set(
        Math.sin(inst.yaw) * Math.cos(inst.pitch) * inst.zoom,
        Math.sin(inst.pitch) * inst.zoom,
        Math.cos(inst.yaw) * Math.cos(inst.pitch) * inst.zoom
      );
      camera.lookAt(boardRoot.position.x, 0, boardRoot.position.z);

      // Idle hover animation on living units
      inst.unitMeshes.forEach((group) => {
        if (group.userData && group.userData.isAlive) {
          group.position.y = Math.abs(Math.sin(t * 2.4 + group.userData.phase)) * 0.06;
        }
      });

      // Pulse boombox soundwave ring!
      if (inst.soundRing) {
        const speed = mixtapePlaying ? 4.5 : 1.6;
        const pulse = 1.0 + ((t * speed) % 1.0) * (mixtapePlaying ? 2.1 : 0.8);
        inst.soundRing.scale.set(pulse, pulse, 1);
        inst.soundRing.material.opacity = Math.max(
          0.1,
          0.9 - ((t * speed) % 1.0) * 0.8
        );
      }

      renderer.render(scene, camera);
    }
    inst.rafId = requestAnimationFrame(animate);
  }

  function initCanvas2dFallback(inst) {
    const canvas = document.createElement('canvas');
    canvas.width = 360;
    canvas.height = 300;
    canvas.style.cssText = 'width:100%;height:100%;';
    inst.glWrap.appendChild(canvas);
    const ctx = canvas.getContext('2d');

    inst.rebuildScene = function () {
      const d = inst.sceneData || {};
      const gw = d.width || 8;
      const gh = d.height || 10;
      ctx.clearRect(0, 0, canvas.width, canvas.height);
      const cell = 24;
      const ox = (canvas.width - gw * cell) / 2;
      const oy = (canvas.height - gh * cell) / 2;
      ctx.strokeStyle = '#00FF41';
      for (let y = 0; y < gh; y++) {
        for (let x = 0; x < gw; x++) {
          ctx.strokeRect(ox + x * cell, oy + y * cell, cell, cell);
        }
      }
      for (const u of d.units || []) {
        ctx.fillStyle = u.isAlive ? '#00FF41' : '#ff3b30';
        ctx.beginPath();
        ctx.arc(ox + (u.x + 0.5) * cell, oy + (u.y + 0.5) * cell, 7, 0, Math.PI * 2);
        ctx.fill();
      }
    };
    inst.rebuildScene();
  }

  window.updateTerminalWebArScene = function (containerId, sceneJson) {
    const inst = instances.get(containerId);
    if (!inst) return;
    try {
      inst.sceneData = JSON.parse(sceneJson);
      if (inst.rebuildScene) inst.rebuildScene();
    } catch (_) {}
  };

  window.setTerminalWebArScanMode = function (containerId, enabled) {
    const inst = instances.get(containerId);
    if (!inst) return;
    inst.scanOnceActive = !!enabled;
    inst.scanReticle.style.display = enabled ? 'flex' : 'none';
  };

  window.disposeTerminalWebAr = function (containerId) {
    const inst = instances.get(containerId);
    if (!inst) return;
    inst.disposed = true;
    if (inst.rafId) cancelAnimationFrame(inst.rafId);
    if (inst.qrTimer) clearInterval(inst.qrTimer);
    if (inst.stream) {
      inst.stream.getTracks().forEach((t) => t.stop());
    }
    if (inst.renderer) {
      try {
        inst.renderer.dispose();
      } catch (_) {}
    }
    instances.delete(containerId);
  };
})();
