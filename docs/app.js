/* Jade Monsoon — Interactive Marketing Site Controller
 * - Subtle monsoon rain particle canvas
 * - Real-time 3D Parallax + Sunpillar Holographic Foil mouse/touch tilt (2-layer Apple Vision cutouts!)
 * - 5-Faction interactive dossier switcher
 * - Interactive 2-Window LIFO Combat Stack stepper
 * - On-demand Godot 4.8 WebAssembly Terminal launcher + Fullscreen API
 */
(function () {
  'use strict';

  /* ---------- 1. Subtle Monsoon Rain Canvas ---------- */
  const rainCanvas = document.getElementById('rain-canvas');
  if (rainCanvas && rainCanvas.getContext) {
    const ctx = rainCanvas.getContext('2d');
    let rw = 0, rh = 0;
    const drops = [];
    function resizeRain() {
      rw = rainCanvas.width = window.innerWidth;
      rh = rainCanvas.height = window.innerHeight;
    }
    resizeRain();
    window.addEventListener('resize', resizeRain, { passive: true });
    for (let i = 0; i < 82; i++) {
      drops.push({
        x: Math.random() * rw,
        y: Math.random() * rh,
        v: 11 + Math.random() * 14,
        len: 20 + Math.random() * 34,
        a: 0.08 + Math.random() * 0.16,
      });
    }
    let lastTs = 0;
    function tickRain(ts) {
      if (ts - lastTs > 28) {
        lastTs = ts;
        ctx.clearRect(0, 0, rw, rh);
        ctx.lineWidth = 1;
        for (const d of drops) {
          d.y += d.v;
          d.x -= d.v * 0.22;
          if (d.y > rh + 40) { d.y = -40; d.x = Math.random() * (rw + 200); }
          if (d.x < -40) { d.x = rw + 40; }
          ctx.strokeStyle = `rgba(198, 238, 224, ${d.a.toFixed(2)})`;
          ctx.beginPath();
          ctx.moveTo(d.x, d.y);
          ctx.lineTo(d.x - d.len * 0.22, d.y + d.len);
          ctx.stroke();
        }
      }
      requestAnimationFrame(tickRain);
    }
    requestAnimationFrame(tickRain);
  }

  /* ---------- 2. Hero Promo Video Player ---------- */
  const heroVideo = document.getElementById('hero-video');
  const heroPlayBtn = document.getElementById('hero-play-btn');
  const heroWatchCta = document.getElementById('watch-trailer-cta');

  function startTrailerWithAudio() {
    if (!heroVideo) return;
    heroVideo.muted = false;
    heroVideo.controls = true;
    heroVideo.play().catch(() => {});
    if (heroPlayBtn) heroPlayBtn.classList.add('hidden');
  }
  if (heroPlayBtn) heroPlayBtn.addEventListener('click', startTrailerWithAudio);
  if (heroWatchCta) {
    heroWatchCta.addEventListener('click', () => {
      heroVideo.scrollIntoView({ behavior: 'smooth', block: 'center' });
      setTimeout(startTrailerWithAudio, 250);
    });
  }
  if (heroVideo) {
    heroVideo.addEventListener('ended', () => {
      if (heroPlayBtn) heroPlayBtn.classList.remove('hidden');
    });
  }

  /* ---------- 3. Live Godot 4.8 WebAssembly Terminal ---------- */
  const wasmCover = document.getElementById('wasm-cover');
  const wasmViewport = document.getElementById('wasm-viewport');
  const bootBtn = document.getElementById('boot-wasm-btn');
  const heroPlayDemoBtn = document.getElementById('hero-play-demo');
  const topPlayDemoBtn = document.getElementById('top-play-demo');
  const fsBtn = document.getElementById('wasm-fs-btn');
  const wasmStatus = document.getElementById('wasm-status-lbl');
  const wasmDot = document.getElementById('wasm-status-dot');
  let wasmBooted = false;

  function bootWasmDemo() {
    if (wasmBooted || !wasmViewport) return;
    wasmBooted = true;
    if (wasmCover) wasmCover.remove();
    const iframe = document.createElement('iframe');
    iframe.src = 'play/index.html';
    iframe.title = 'Jade Monsoon Playable WebAssembly Demo';
    iframe.allow = 'autoplay; fullscreen; gamepad';
    iframe.allowFullscreen = true;
    wasmViewport.appendChild(iframe);
    if (wasmStatus) wasmStatus.textContent = 'LIVE // WASM SIGNAL ACTIVE';
    if (wasmDot) wasmDot.classList.add('green');
  }

  function scrollAndBoot(e) {
    if (e) e.preventDefault();
    const sec = document.getElementById('play');
    if (sec) sec.scrollIntoView({ behavior: 'smooth', block: 'start' });
    setTimeout(bootWasmDemo, 320);
  }

  if (bootBtn) bootBtn.addEventListener('click', bootWasmDemo);
  if (heroPlayDemoBtn) heroPlayDemoBtn.addEventListener('click', scrollAndBoot);
  if (topPlayDemoBtn) topPlayDemoBtn.addEventListener('click', scrollAndBoot);
  if (fsBtn && wasmViewport) {
    fsBtn.addEventListener('click', () => {
      if (!wasmBooted) bootWasmDemo();
      const target = wasmViewport;
      if (document.fullscreenElement) {
        document.exitFullscreen().catch(() => {});
      } else if (target.requestFullscreen) {
        target.requestFullscreen().catch(() => {});
      }
    });
  }

  /* ---------- 4. Real-Time 3D Parallax + Sunpillar Foil Cards ---------- */
  function attachHoloTilt(card) {
    const maxTilt = 14;
    const maxShift = 9;
    function applyTilt(nx, ny) {
      const rx = (-ny * maxTilt).toFixed(2);
      const ry = (nx * maxTilt).toFixed(2);
      const px = ((nx * 0.5 + 0.5) * 100).toFixed(1);
      const py = ((ny * 0.5 + 0.5) * 100).toFixed(1);
      const tx = (nx * maxShift).toFixed(1);
      const ty = (ny * maxShift * 0.72).toFixed(1);
      card.style.setProperty('--rx', rx + 'deg');
      card.style.setProperty('--ry', ry + 'deg');
      card.style.setProperty('--px', px + '%');
      card.style.setProperty('--py', py + '%');
      card.style.setProperty('--tx', tx + 'px');
      card.style.setProperty('--ty', ty + 'px');
    }
    card.addEventListener('pointermove', (ev) => {
      const rect = card.getBoundingClientRect();
      const nx = Math.max(-1, Math.min(1, ((ev.clientX - rect.left) / rect.width) * 2 - 1));
      const ny = Math.max(-1, Math.min(1, ((ev.clientY - rect.top) / rect.height) * 2 - 1));
      applyTilt(nx, ny);
    });
    card.addEventListener('pointerleave', () => applyTilt(0, 0));
  }

  document.querySelectorAll('.holo-card').forEach(attachHoloTilt);

  /* ---------- 5. Five Factions Interactive Dossier Switcher ---------- */
  const FACTIONS = {
    solari: {
      code: 'FACTION 01 // 05  ·  HOUSE SOLARI',
      name: 'HOUSE SOLARI',
      color: '#f2b84b',
      doctrine: 'ORBITAL DROP-PODS · HEAVY ARMOR · COMMAND RATING',
      copy: 'Gilded cathedral-walkers and orbital drop-lancers descending through Vespera-IV storm cells. House Solari controls tempo through high-command heroes, Aegis Drop-Pad Forward Outposts, and unstoppable Tier III Apex breakthroughs.',
      chips: ['DROP-POD DEPLOY', 'HEAVY ARMOR', 'ARTILLERY BARRAGE', 'ORBITAL STRIKES', 'TIER III APEX'],
      hq: 'Archon Bastion / Orbital Carrier Helios',
      res: 'Alloy + Manpower Focus',
      apex: 'Archon Strider Mk.IX (10/9/6)',
      card: {
        id: 'sol_dreadnought', pts: '10', name: 'ARCHON STRIDER MK.IX',
        sub: 'SOL.T3 // ARMOR // HOLO', ab: 'BREAKTHROUGH · HEAVY ARMOR · ARTILLERY BARRAGE',
        atk: '10', def: '9', hp: '6'
      }
    },
    riverine: {
      code: 'FACTION 02 // 05  ·  7TH RIVERINE',
      name: '7TH RIVERINE',
      color: '#c8ff2e',
      doctrine: 'AIR-CAV MOBILITY · NAPALM BARRAGE · MEDEVAC EXTRACTION',
      copy: 'Tilt-rotor gunships, amphibious Amtrac APC mobile spawners, and jungle recon teams fighting dirty along flooded tributaries. 7th Riverine outmaneuvers slower armor with airlift pivots, defoliate strikes, and emergency dust-offs.',
      chips: ['AIRLIFT', 'MOBILE SPAWN APC', 'DEFOLIATE', 'SUPPLY DROPS', 'HOT-LZ REINFORCE'],
      hq: 'Firebase Saigon-9 / Command Barge Mekong-4',
      res: 'Juice + Manpower Focus',
      apex: 'AC-99 Monsoon Gunship (8/5/4)',
      card: {
        id: 'riv_spooky', pts: '10', name: 'AC-99 MONSOON GUNSHIP',
        sub: 'RIV.T3 // AIR // HOLO', ab: 'ARTILLERY BARRAGE · BREAKTHROUGH · AIRLIFT',
        atk: '8', def: '5', hp: '4'
      }
    },
    mycelial: {
      code: 'FACTION 03 // 05  ·  MYCELIAL CHOIR',
      name: 'MYCELIAL CHOIR',
      color: '#00e5c3',
      doctrine: 'SPORE RECLAIM · LIVING REGENERATION · BIOMASS FLOOD',
      copy: 'A sentient fungal canopy turning Vespera-IV itself into a weapon. Every casualty feeds Spore Reclaim, Brood Carriers spawn fresh tendrils at the frontline, and bioluminescent Leviathans regenerate through punishing artillery duels.',
      chips: ['REGENERATION', 'SPORE RECLAIM', 'VOLATILE DETONATORS', 'ROOT-TAP SHRINE', 'DISCARD RECURSION'],
      hq: 'The Mother Cap / Abyssal Spore Heart',
      res: 'Resin + Manpower Focus',
      apex: 'Mycelial Leviathan (9/8/6)',
      card: {
        id: 'myc_goliath', pts: '10', name: 'MYCELIAL LEVIATHAN',
        sub: 'MYC.T3 // ARMOR // HOLO', ab: 'BREAKTHROUGH · REGEN · SPORE RECLAIM',
        atk: '9', def: '8', hp: '6'
      }
    },
    kuronoir: {
      code: 'FACTION 04 // 05  ·  KURO-NOIR SYNDICATE',
      name: 'KURO-NOIR',
      color: '#ff3b6b',
      doctrine: 'STEALTH WETWORK · STACK HIJACK · BLACK-MARKET EXCHANGE',
      copy: 'Neon-drenched riverboat fixers, invisible spy cells, and ruthless counter-intelligence specialists. Kuro-Noir reveals enemy hands through active recon, converts resources 2→1 at Black-Market Exchanges, and hijacks enemy cards right off the Combat Stack.',
      chips: ['STEALTH & RECON', 'ZERO-DAY COUNTER', 'STACK HIJACK', 'PILLAGE & BOUNTY', '2→1 BLACK MARKET'],
      hq: 'Blue Note Spire / Velvet Syndicate Spire',
      res: 'Juice + Resin Focus',
      apex: "Agent Rei 'Sax' Kuroda (5/3/3)",
      card: {
        id: 'kur_hero_rei', pts: '08', name: "AGENT REI 'SAX' KURODA",
        sub: 'KUR.T2 // SPY // HOLO', ab: 'SPY · ASSASSINATE · SABOTAGE · SNIPER',
        atk: '5', def: '3', hp: '3'
      }
    },
    rusted: {
      code: 'FACTION 05 // 05  ·  RUSTED CHORUS',
      name: 'RUSTED CHORUS',
      color: '#ff7a2e',
      doctrine: 'AUTO-FOUNDRY · SIEGE ARTILLERY · SCRAP RECLAIM',
      copy: 'Autonomous iron kilns and moss-draped siege behemoths marching relentlessly out of the jungle fog. The Rusted Chorus salvages destroyed hardware via Scrap Reclaim, pounds enemy hexes from 3 tiles away with Rail-Artillery Silos, and crushes defenses under heavy armor.',
      chips: ['HEAVY ARMOR', 'SIEGE (+2 VS FAC)', 'SCRAP RECLAIM', 'RAIL-ARTILLERY SILO', 'ANTI-AIR FLAK'],
      hq: 'Furnace Core Zero / Scrap-Cathedral Kiln',
      res: 'Alloy + Resin Focus',
      apex: 'Aegis-Zero Behemoth (9/9/6)',
      card: {
        id: 'rus_colossus', pts: '10', name: 'AEGIS-ZERO BEHEMOTH',
        sub: 'RUS.T3 // ARMOR // HOLO', ab: 'HEAVY ARMOR · BREAKTHROUGH · SIEGE',
        atk: '9', def: '9', hp: '6'
      }
    }
  };

  const facStage = document.getElementById('faction-stage');
  const facTabs = document.querySelectorAll('.fac-tab');

  function renderFaction(fid) {
    const f = FACTIONS[fid];
    if (!f || !facStage) return;
    facTabs.forEach((b) => b.classList.toggle('active', b.dataset.faction === fid));
    facStage.style.setProperty('--fac-col', f.color);
    facStage.innerHTML = `
      <div>
        <div class="fac-code">${f.code}</div>
        <h3 class="fac-title">${f.name}</h3>
        <div class="fac-doctrine">${f.doctrine}</div>
        <p class="fac-copy">${f.copy}</p>
        <div class="fac-chips">${f.chips.map((c) => `<span class="fac-chip">${c}</span>`).join('')}</div>
        <div class="fac-meta-grid">
          <div class="fac-meta-box"><small>HEADQUARTERS</small><strong>${f.hq}</strong></div>
          <div class="fac-meta-box"><small>RESOURCE ENGINE</small><strong>${f.res}</strong></div>
          <div class="fac-meta-box"><small>SIGNATURE APEX</small><strong>${f.apex}</strong></div>
        </div>
      </div>
      <div class="holo-card-wrap">
        <div class="holo-card" style="--accent:${f.color}">
          <div class="holo-art-win">
            <img class="holo-layer holo-bg" src="assets/cards/${f.card.id}_bg.webp" alt="${f.card.name} background">
            <div class="holo-sunpillar-bg"></div>
            <img class="holo-layer holo-shadow" src="assets/cards/${f.card.id}_fg.webp" alt="">
            <img class="holo-layer holo-fg" src="assets/cards/${f.card.id}_fg.webp" alt="${f.card.name}">
            <div class="holo-sunpillar-fg"></div>
          </div>
          <div class="holo-fade"></div>
          <div class="holo-glare"></div>
          <div class="holo-frame-border"></div>
          <div class="holo-pts">${f.card.pts}</div>
          <div class="holo-badge">★ SUNPILLAR HOLO</div>
          <div class="holo-plate">
            <div class="holo-seam"></div>
            <div class="holo-name">✦ ${f.card.name}</div>
            <div class="holo-sub">${f.card.sub}</div>
            <div class="holo-ability">${f.card.ab}</div>
            <div class="holo-stats">
              <div class="stat-pill"><span>ATK</span><strong>${f.card.atk}</strong></div>
              <div class="stat-pill def"><span>DEF</span><strong>${f.card.def}</strong></div>
              <div class="stat-pill hp"><span>HP</span><strong>${f.card.hp}</strong></div>
            </div>
          </div>
        </div>
      </div>`;
    const newCard = facStage.querySelector('.holo-card');
    if (newCard) attachHoloTilt(newCard);
  }

  facTabs.forEach((btn) => btn.addEventListener('click', () => renderFaction(btn.dataset.faction)));
  renderFaction('solari');

  /* ---------- 6. Interactive 2-Window LIFO Combat Stack Stepper ---------- */
  const STACK_STEPS = [
    {
      win: 'WINDOW 1 // PRE-COMBAT STACK',
      log: 'Both players finish Action Phases. Contested battle opens at Resin Grove [6,4]. Defender holds priority and flashes [Mycelial Spore Podfall] onto the Stack!',
      items: [
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'REINFORCE: Spore-Hound Pack (4/4/2) into Front Row', top: true }
      ]
    },
    {
      win: 'WINDOW 1 // PRE-COMBAT STACK',
      log: 'Attacker responds in priority! Casts [Zero-Day Override] on TOP of the Stack to counter the reinforcement and gain +1 Hero Fate.',
      items: [
        { num: '#2 · ATTACKER (NEXT ▶)', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 HERO FATE', top: true },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'REINFORCE: Spore-Hound Pack (4/4/2)', top: false }
      ]
    },
    {
      win: 'WINDOW 1 // COUNTER-WAR (LIFO)',
      log: 'Defender fires back with [Choir Neural Static] on top of Zero-Day Override! Both players pass — Stack resolves Last-In, First-Out!',
      items: [
        { num: '#3 · DEFENDER (NEXT ▶)', name: 'CHOIR NEURAL STATIC', eff: 'COUNTER TOP STACK CARD', top: true },
        { num: '#2 · ATTACKER', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 FATE', top: false },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'REINFORCE: Spore-Hound Pack (4/4/2)', top: false }
      ]
    },
    {
      win: 'LIFO RESOLUTION -> ENGAGEMENT DICE',
      log: '#3 counters #2! Zero-Day Override fizzles, so #1 resolves cleanly and Spore-Hound Pack drops in before Engagement Dice roll (6/12 hits vs 5/12 saves)!',
      items: [
        { num: '#2 · COUNTERED', name: 'ZERO-DAY OVERRIDE', eff: 'NEUTRALIZED BY CHOIR NEURAL STATIC', countered: true },
        { num: '#1 · RESOLVED ✓', name: 'MYCELIAL SPORE PODFALL', eff: 'SPORE-HOUND PACK JOINED DEFENDER FRONT ROW', top: true }
      ]
    },
    {
      win: 'WINDOW 2 // DAMAGE ON THE STACK',
      log: 'Damage is on the Stack (Defender taking 2 DMG). Before casualties lock in, Defender flashes [Hallucinogenic Mist] to cancel 2 hits — or spends Hero Fate to reroll 3 dice!',
      items: [
        { num: '#1 · DEFENDER (DAMAGE STACK)', name: 'HALLUCINOGENIC MIST', eff: 'CANCEL 2 INCOMING HITS BEFORE CASUALTIES LOCK', top: true }
      ]
    }
  ];

  let stackIdx = 0;
  const stackItemsEl = document.getElementById('stack-items');
  const stackLogEl = document.getElementById('stack-log');
  const stackWinEl = document.getElementById('stack-window');
  const stackNextBtn = document.getElementById('stack-next-btn');
  const stackResetBtn = document.getElementById('stack-reset-btn');

  function renderStackStep() {
    const st = STACK_STEPS[stackIdx];
    if (!stackItemsEl) return;
    stackWinEl.textContent = st.win;
    stackLogEl.textContent = st.log;
    stackItemsEl.innerHTML = st.items.map((it) => `
      <div class="stack-item ${it.top ? 'top' : ''} ${it.countered ? 'countered' : ''}">
        <div class="stack-item-hdr"><span>${it.num}</span><span>LIFO</span></div>
        <div class="stack-item-name">${it.name}</div>
        <div class="stack-item-eff">${it.eff}</div>
      </div>`).join('');
    if (stackNextBtn) {
      stackNextBtn.textContent = stackIdx < STACK_STEPS.length - 1
        ? `STEP ${stackIdx + 2}/${STACK_STEPS.length} // ADVANCE STACK ▶`
        : 'REPLAY STACK SEQUENCE ↺';
    }
  }
  if (stackNextBtn) {
    stackNextBtn.addEventListener('click', () => {
      stackIdx = (stackIdx + 1) % STACK_STEPS.length;
      renderStackStep();
    });
  }
  if (stackResetBtn) {
    stackResetBtn.addEventListener('click', () => {
      stackIdx = 0;
      renderStackStep();
    });
  }
  renderStackStep();
})();
