// 2D sprite species: a three-headed Ghidorah desk pet drawn from PNG frames.
// It exposes the small subset of the K.cat surface that behavior.js touches, so the proxy in
// cat.js can switch between the 3D cat and this without the behaviour code knowing.
'use strict';
(() => {
  const scene = K.scene;

  // The DOM sprite plane the frames are drawn on, laid flat facing the camera in the same world
  // spot the cat sits (its feet on the desk, just behind the keyboard).
  const plane = new THREE.Group();
  plane.position.set(0.02, 0, 0.16);
  plane.visible = false;
  scene.add(plane);

  const frames = {};
  const FRAME_NAMES = ['idle', 'type', 'fire', 'pet', 'sleep', 'angry', 'type_left', 'type_mid', 'type_right'];
  let loaded = 0;
  for (const n of FRAME_NAMES) {
    const tex = new THREE.Texture();
    const img = new Image();
    img.onload = () => {
      tex.image = img;
      tex.needsUpdate = true;
      tex.colorSpace = THREE.SRGBColorSpace;
      frames[n].ready = true;
      loaded++;
    };
    img.src = 'species/ghidorah/' + n + '.webp';
    tex.minFilter = THREE.LinearFilter; tex.magFilter = THREE.LinearFilter;
    frames[n] = { tex, ready: false };
  }

  // A plane sized in world units; its aspect follows the 1000x1000 canvas (square).
  const mat = new THREE.MeshBasicMaterial({ map: frames.idle.tex, transparent: true, alphaTest: 0.5, depthWrite: false });
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(3.2, 3.2), mat);
  mesh.position.y = 1.55;      // centre it so the feet land near the desk
  mesh.renderOrder = 30;
  plane.add(mesh);

  let current = 'idle';
  function show(name) {
    if (!frames[name] || !frames[name].ready) return;
    if (current === name) return;
    current = name;
    mat.map = frames[name].tex;
    mat.needsUpdate = true;
  }

  // --- typing cycle: left -> mid -> right -> idle ---
  let typing = false, typeIdx = 0, typeClock = 0;
  const TYPE_SEQ = ['type_left', 'type_mid', 'type_right', 'idle'];
  function setTyping(on) { typing = on; if (on) { typeIdx = 0; typeClock = 0; show(TYPE_SEQ[0]); } }

  // --- mood overrides (fire/pet/sleep/angry) with a timeout back to idle/typing ---
  let mood = null, moodUntil = 0;
  function setMood(name, seconds) { mood = name; moodUntil = performance.now() / 1000 + seconds; show(name); }

  function tick(now, dt) {
    // mood wins; then typing cycle; else idle
    if (mood) {
      if (now < moodUntil) { show(mood); return; }
      mood = null;
    }
    if (typing) {
      typeClock += dt;
      if (typeClock >= 0.16) {
        typeClock = 0;
        typeIdx = (typeIdx + 1) % TYPE_SEQ.length;
        show(TYPE_SEQ[typeIdx]);
      }
    } else {
      show('idle');
    }
  }

  // --- the K.cat-compatible surface (only what behaviour.js calls) ---
  const noop = () => {};
  const fakeVec = new THREE.Vector3(0, 0, 0);
  K.ghidorah = {
    isSprite: true,
    plane, mesh,
    setVisible(on) { plane.visible = on; },
    tick, setTyping, setMood, show,
    // Frames are pre-drawn, so the 3D-only calls become no-ops.
    arms: [],
    blushMat: { opacity: 0 },
    look: { blush: false, coat: 'godzilla' },
    coat: { cheek: 0 },
    setLook: noop, updateArm: noop, updateTail: noop, setLid: noop, setYawn: noop,
    setLick: noop, kickHind: noop, setOutfit: noop, placeCollar: noop, attach: noop,
    bend: noop, bendBody: noop, placeHead: noop, turnEar: noop, swingScarf: noop,
    tailTip: (out) => (out ? out.copy(fakeVec) : fakeVec.clone()),
    petMeshes: [], dragMeshes: [],
    NECK: 1.2,
  };
})();
