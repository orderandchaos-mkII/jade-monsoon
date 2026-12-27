(function () {
  'use strict';

  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const scrollBehavior = () => reducedMotion.matches ? 'instant' : 'smooth';

  /* ---------- 1. Subtle Monsoon Rain Canvas ---------- */
  const rainCanvas = document.getElementById('rain-canvas');
  if (rainCanvas && !reducedMotion.matches && rainCanvas.getContext) {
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
    heroVideo.play().catch(() => heroPlayBtn?.classList.remove('hidden'));
    if (heroPlayBtn) heroPlayBtn.classList.add('hidden');
  }
  if (heroPlayBtn) heroPlayBtn.addEventListener('click', startTrailerWithAudio);
  if (heroWatchCta) {
    heroWatchCta.addEventListener('click', () => {
      heroVideo.scrollIntoView({ behavior: scrollBehavior(), block: 'center' });
      startTrailerWithAudio();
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
  let gameFrame;
  window.addEventListener('message', (event) => {
    if (!gameFrame || event.source !== gameFrame.contentWindow || event.origin !== location.origin) return;
    if (event.data === 'jade-ready') {
      wasmStatus.textContent = 'LIVE // WASM SIGNAL ACTIVE';
      wasmDot.classList.add('green');
    } else if (event.data === 'jade-boot-failed' || event.data === 'jade-runtime-failed') {
      wasmStatus.textContent = event.data === 'jade-runtime-failed' ? 'GAME INTERRUPTED' : 'BOOT INTERRUPTED';
      wasmDot.classList.remove('green');
    } else if (event.data === 'jade-retrying') {
      wasmStatus.textContent = 'LOADING // STARTING ENGINE';
    }
  });

  function bootWasmDemo() {
    if (gameFrame || !wasmViewport) return;
    if (wasmCover) wasmCover.remove();
    const iframe = document.createElement('iframe');
    iframe.src = document.getElementById('open-game').href;
    iframe.title = 'Jade Monsoon Playable WebAssembly Demo';
    iframe.allow = 'autoplay; fullscreen; gamepad';
    gameFrame = iframe;
    wasmStatus.textContent = 'LOADING // STARTING ENGINE';
    wasmViewport.appendChild(iframe);
  }

  function scrollAndBoot(e) {
    if (e) e.preventDefault();
    const sec = document.getElementById('play');
    if (sec) sec.scrollIntoView({ behavior: scrollBehavior(), block: 'start' });
    setTimeout(bootWasmDemo, 320);
  }

  document.getElementById('packs-play-demo')?.addEventListener('click', scrollAndBoot);
  if (bootBtn) bootBtn.addEventListener('click', bootWasmDemo);
  if (heroPlayDemoBtn) heroPlayDemoBtn.addEventListener('click', scrollAndBoot);
  if (topPlayDemoBtn) topPlayDemoBtn.addEventListener('click', scrollAndBoot);
  if (fsBtn && wasmViewport) {
    const shell = wasmViewport.closest('.wasm-shell');
    const hint = document.getElementById('wasm-fs-hint');
    fsBtn.hidden = !document.fullscreenEnabled;
    document.addEventListener('fullscreenchange', () => {
      fsBtn.textContent = document.fullscreenElement === shell ? '⛶ EXIT FULLSCREEN' : '⛶ FULLSCREEN';
    });
    fsBtn.addEventListener('click', async () => {
      bootWasmDemo();
      hint.hidden = true;
      fsBtn.disabled = true;
      try {
        if (document.fullscreenElement) await document.exitFullscreen();
        else await shell.requestFullscreen();
      } catch {
        hint.hidden = false;
      } finally {
        fsBtn.disabled = false;
      }
    });
  }

  /* ---------- 4. Real-Time 3D Parallax + Sunpillar Foil Cards ---------- */
  function attachHoloTilt(card) {
    if (reducedMotion.matches) return;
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
    applyTilt(0, 0);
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
      doctrine: 'ORBITAL DROP-PODS · HEAVY ARMOR · COORDINATED SURGE',
      copy: 'Solari drop-lancers descend through storm clouds ahead of the walkers. Use orbital drops to reach exposed flanks, then attack from several hexes to activate Surge.',
      chips: ['DROP-POD DEPLOY', 'HEAVY ARMOR', 'ARTILLERY BARRAGE', 'ORBITAL STRIKES', 'TIER III APEX'],
    },
    riverine: {
      code: 'FACTION 02 // 05  ·  7TH RIVERINE',
      name: '7TH RIVERINE',
      doctrine: 'AIR-CAV MOBILITY · NAPALM BARRAGE · MEDEVAC EXTRACTION',
      copy: 'Fly past a ground screen, unload troops beside a grove and bring in reinforcements from a mobile APC. Riverine crews cross rivers without the usual movement penalty.',
      chips: ['AIRLIFT', 'MOBILE SPAWN APC', 'DEFOLIATE', 'SUPPLY DROPS', 'HOT-LZ REINFORCE'],
    },
    mycelial: {
      code: 'FACTION 03 // 05  ·  MYCELIAL CHOIR',
      name: 'MYCELIAL CHOIR',
      doctrine: 'SPORE RECLAIM · LIVING REGENERATION · BIOMASS FLOOD',
      copy: 'The canopy grows wherever the Choir advances. Win an assault with Spore Reclaim to spread spores across a captured hex and earn Resin. Keep the brood in supply to regenerate.',
      chips: ['REGENERATION', 'SPORE RECLAIM', 'VOLATILE DETONATORS', 'ROOT-TAP SHRINE', 'DISCARD RECURSION'],
    },
    kuronoir: {
      code: 'FACTION 04 // 05  ·  KURO-NOIR SYNDICATE',
      name: 'KURO-NOIR',
      doctrine: 'STEALTH WETWORK · STACK HIJACK · BLACK-MARKET EXCHANGE',
      copy: 'Wiretap enemy HQs to read a hand, then hold a counter for the right moment. Kuro-Noir agents can sabotage a collector, hunt a hero or hijack an enemy card on the stack.',
      chips: ['STEALTH & RECON', 'ZERO-DAY COUNTER', 'STACK HIJACK', 'PILLAGE & BOUNTY', '2→1 BLACK MARKET'],
    },
    rusted: {
      code: 'FACTION 05 // 05  ·  RUSTED CHORUS',
      name: 'RUSTED CHORUS',
      doctrine: 'AUTO-FOUNDRY · SIEGE ARTILLERY · SCRAP RECLAIM',
      copy: 'Automated foundries feed armored walkers. Use radar to expose ambushes and ballistic silos to bombard ground targets two to six hexes away. Scrap Reclaim recovers Alloy after a loss.',
      chips: ['HEAVY ARMOR', 'SIEGE (+2 VS FAC)', 'SCRAP RECLAIM', 'RAIL-ARTILLERY SILO', 'ANTI-AIR FLAK'],
    }
  };

  const facStage = document.getElementById('faction-stage');
  const facTabs = [...document.querySelectorAll('.fac-tab')];

  function renderFaction(tab) {
    const fid = tab.dataset.faction;
    const f = FACTIONS[fid];
    const source = document.querySelector(`.foil-grid [data-signature="${fid}"]`);
    if (!f || !source || !facStage) return;
    for (const button of facTabs) {
      button.classList.toggle('active', button === tab);
      button.setAttribute('aria-selected', String(button === tab));
      button.tabIndex = button === tab ? 0 : -1;
    }
    facStage.setAttribute('aria-labelledby', tab.id);
    facStage.style.setProperty('--fac-col', tab.style.getPropertyValue('--tab-col'));
    facStage.innerHTML = `
      <div>
        <div class="fac-code">${f.code}</div>
        <h3 class="fac-title">${f.name}</h3>
        <div class="fac-doctrine">${f.doctrine}</div>
        <p class="fac-copy">${f.copy}</p>
        <div class="fac-chips">${f.chips.map((c) => `<span class="fac-chip">${c}</span>`).join('')}</div>
        <div class="fac-meta-grid">
          <div class="fac-meta-box"><small>HEADQUARTERS</small><strong></strong></div>
          <div class="fac-meta-box"><small>FAVORED RESOURCES</small><strong></strong></div>
          <div class="fac-meta-box"><small>SIGNATURE CARD</small><strong></strong></div>
        </div>
      </div>`;
    const values = [source.dataset.hqs, source.dataset.resources, source.dataset.name];
    facStage.querySelectorAll('.fac-meta-box strong').forEach((el, i) => el.textContent = values[i]);
    const card = source.cloneNode(true);
    facStage.appendChild(card);
    attachHoloTilt(card.querySelector('.holo-card'));
  }

  facTabs.forEach((tab, i) => {
    tab.id = 'tab-' + tab.dataset.faction;
    tab.setAttribute('role', 'tab');
    tab.setAttribute('aria-controls', 'faction-stage');
    tab.addEventListener('click', () => renderFaction(tab));
    tab.addEventListener('keydown', event => {
      const count = facTabs.length;
      const next = { ArrowLeft: (i + count - 1) % count, ArrowRight: (i + 1) % count, Home: 0, End: count - 1 }[event.key];
      if (next == null) return;
      event.preventDefault();
      renderFaction(facTabs[next]);
      facTabs[next].focus();
    });
  });
  renderFaction(facTabs[0]);

  /* ---------- 6. Interactive 2-Window LIFO Combat Stack Stepper ---------- */
  const STACK_STEPS = [
    {
      win: 'WINDOW 1 // PRE-COMBAT STACK',
      log: 'Both commanders pass in Attacks. Contested battle opens at Resin Grove [6,4]. Defender holds priority and flashes [Mycelial Spore Podfall] onto the Stack!',
      items: [
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3) joins the defense', top: true }
      ]
    },
    {
      win: 'WINDOW 1 // PRE-COMBAT STACK',
      log: 'Attacker responds in priority! Casts [Zero-Day Override] on TOP of the Stack to counter the reinforcement and gain +1 Hero Fate.',
      items: [
        { num: '#2 · ATTACKER (NEXT ▶)', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 HERO FATE', top: true },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3)', top: false }
      ]
    },
    {
      win: 'WINDOW 1 // COUNTER-WAR (LIFO)',
      log: 'Defender fires back with [Choir Neural Static] on top of Zero-Day Override! Both players pass — Stack resolves Last-In, First-Out!',
      items: [
        { num: '#3 · DEFENDER (NEXT ▶)', name: 'CHOIR NEURAL STATIC', eff: 'COUNTER TOP STACK CARD', top: true },
        { num: '#2 · ATTACKER', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 FATE', top: false },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3)', top: false }
      ]
    },
    {
      win: 'LIFO RESOLUTION -> ENGAGEMENT DICE',
      log: '#3 counters #2! Zero-Day Override fizzles, so #1 resolves cleanly and Spore-Hound Pack drops in before the dice roll. Two hits get through.',
      items: [
        { num: '#2 · COUNTERED', name: 'ZERO-DAY OVERRIDE', eff: 'NEUTRALIZED BY CHOIR NEURAL STATIC', countered: true },
        { num: '#1 · RESOLVED ✓', name: 'MYCELIAL SPORE PODFALL', eff: 'SPORE-HOUND PACK JOINS THE DEFENSE', top: true }
      ]
    },
    {
      win: 'WINDOW 2 // DAMAGE ON THE STACK',
      log: 'Damage is on the Stack (Defender taking 2 DMG). Before casualties lock in, Defender flashes [Hallucinogenic Mist] to cancel 2 hits — or spends Hero Fate to reroll up to three blanks.',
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
