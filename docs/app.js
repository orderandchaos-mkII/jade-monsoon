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
      copy: 'Move a Pavise Cohort into range of a distant gun. Its shield stops one hit while every attacker is out of reach. Send Lancers from a forward hex to catch the gun up close.',
      chips: ['DROP-POD DEPLOY', 'PAVISE', 'VANGUARD', 'ORBITAL STRIKES', 'TIER III APEX'],
    },
    riverine: {
      code: 'FACTION 02 // 05  ·  7TH RIVERINE',
      name: '7TH RIVERINE',
      doctrine: 'AIR-CAV MOBILITY · NAPALM BARRAGE · MEDEVAC EXTRACTION',
      copy: 'Send a gunship after exposed artillery. If flak covers the approach, launch Pathfinders two hexes from base or fly a squad to an open landing near your Heliport.',
      chips: ['AIRLIFT', 'HELIPORT', 'VANGUARD', 'SUPPLY DROPS', 'RIVER LANDING'],
    },
    mycelial: {
      code: 'FACTION 03 // 05  ·  MYCELIAL CHOIR',
      name: 'MYCELIAL CHOIR',
      doctrine: 'SPORE RECLAIM · LIVING REGENERATION · BIOMASS FLOOD',
      copy: 'Win an assault with Spore Reclaim to spread spores across a captured hex. A hidden Stalker on or beside the spores gains one movement point to slip inside a gun’s minimum range.',
      chips: ['REGENERATION', 'SPORE RECLAIM', 'VOLATILE DETONATORS', 'ROOT-TAP SHRINE', 'DISCARD RECURSION'],
    },
    kuronoir: {
      code: 'FACTION 04 // 05  ·  KURO-NOIR SYNDICATE',
      name: 'KURO-NOIR',
      doctrine: 'STEALTH WETWORK · STACK HIJACK · BLACK-MARKET EXCHANGE',
      copy: 'Scout an empty hex behind enemy lines, outside radar and at least three hexes from the enemy HQ. Vipers can strike on arrival. They enter exposed and have to wait a round to move or assassinate.',
      chips: ['STEALTH & RECON', 'ZERO-DAY COUNTER', 'STACK HIJACK', 'PILLAGE & BOUNTY', '2→1 BLACK MARKET'],
    },
    rusted: {
      code: 'FACTION 05 // 05  ·  RUSTED CHORUS',
      name: 'RUSTED CHORUS',
      doctrine: 'AUTO-FOUNDRY · SIEGE ARTILLERY · SCRAP RECLAIM',
      copy: 'Attach an ablative plate to stop up to two damage from a distant volley. Launch Hounds beside a forward base for the extra movement to reach a gun’s blind spot.',
      chips: ['HEAVY ARMOR', 'SIEGE (+2 VS FAC)', 'SCRAP RECLAIM', 'RAIL-ARTILLERY SILO', 'ANTI-AIR FLAK'],
    }
  };

  const facStage = document.getElementById('faction-stage');
  const facTabs = [...document.querySelectorAll('.fac-tab')];

  function wireDeckCode(deck) {
    const copy = deck.querySelector('.copy-deck');
    const input = deck.querySelector('input');
    const status = deck.querySelector('[role="status"]');
    copy.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(input.value);
        status.textContent = 'Copied. Paste the code in Wardeck Architect and choose Load.';
      } catch {
        input.hidden = false;
        input.focus();
        input.select();
        status.textContent = 'Copy the selected code and load it in Wardeck Architect.';
      }
    });
    input.addEventListener('click', () => input.select());
  }
  document.querySelectorAll('#starter-swaps .fac-deck').forEach(wireDeckCode);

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
    const guide = document.getElementById('guide-' + fid);
    if (guide) {
      const deck = guide.content.firstElementChild.cloneNode(true);
      facStage.firstElementChild.appendChild(deck);
      wireDeckCode(deck);
    }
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

  /* ---------- 6. A round at the Resin Grove ---------- */
  const ORDER_STEPS = [
    {
      win: 'OPERATIONS',
      log: 'You win the initiative roll and open Operations. Every order hands the next turn to your rival.',
      items: [
        { num: '01 · YOU', name: 'MOVE A SQUAD', eff: 'Advance to the grove’s edge.' },
        { num: '02 · RIVAL', name: 'DEPLOY A GUARD', eff: 'The Choir reinforces the grove.' },
        { num: '03 · YOU', name: 'EQUIP ABLATIVE PLATING', eff: 'Tap Tech, then the squad. Its plate can stop up to two damage from beyond return range.', top: true }
      ]
    },
    {
      win: 'OPERATIONS',
      log: 'A single pass gives up just one turn. Your rival acts, so the pass count goes back to zero.',
      items: [
        { num: '01 · YOU', name: '[P] PASS', eff: 'Wait and see what happens.' },
        { num: '02 · RIVAL', name: 'MOVE A SECOND SQUAD', eff: 'The Choir advances on your flank.' },
        { num: '03 · YOU', name: 'YOU CAN STILL ACT', eff: 'Respond to the move or pass again.', top: true }
      ]
    },
    {
      win: 'END OF OPERATIONS',
      log: 'Two consecutive passes close Operations. You passed first, so you open Attacks. Auto Pass switches off.',
      items: [
        { num: '01 · YOU', name: '[A] ALL', eff: 'Auto Pass covers every turn.' },
        { num: '02 · RIVAL', name: '[P] END OPERATIONS', eff: 'Your rival passes right after you.' },
        { num: '03 · YOU', name: 'TAKE INITIATIVE', eff: 'Choose the first attack.', top: true }
      ]
    },
    {
      win: 'ATTACKS',
      log: 'Auto Pass ends Attacks for you. You could also use [P] END ATTACKS. Your rival passed first, so they pick the grove battle.',
      items: [
        { num: '01 · YOU', name: 'COMMIT TO THE GROVE', eff: 'Send your last squad to attack.' },
        { num: '02 · RIVAL', name: '[P] PASS', eff: 'The Choir has staged its attacks.' },
        { num: '03 · YOU', name: '[N] IF NO ORDERS', eff: 'No legal attacks remain for you.', top: true }
      ]
    }
  ];
  const STACK_STEPS = [
    {
      win: 'PRE-COMBAT',
      log: 'The defender responds first. The Choir calls in a Spore-Hound Pack. Auto Pass never skips bids or combat responses.',
      items: [
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3) joins the defense', top: true }
      ]
    },
    {
      win: 'PRE-COMBAT',
      log: 'Play a highlighted card from your hand. If your counter resolves, you stop the reinforcement and gain one Hero Fate.',
      items: [
        { num: '#2 · ATTACKER (NEXT ▶)', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 HERO FATE', top: true },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3)', top: false }
      ]
    },
    {
      win: 'PRE-COMBAT',
      log: 'The Choir counters your card. Both sides pass. The last response played resolves first, starting with Choir Neural Static.',
      items: [
        { num: '#3 · DEFENDER (NEXT ▶)', name: 'CHOIR NEURAL STATIC', eff: 'COUNTER TOP STACK CARD', top: true },
        { num: '#2 · ATTACKER', name: 'ZERO-DAY OVERRIDE', eff: 'COUNTER TOP STACK CARD · +1 FATE', top: false },
        { num: '#1 · DEFENDER', name: 'MYCELIAL SPORE PODFALL', eff: 'Spore-Hound Pack (2/2/3)', top: false }
      ]
    },
    {
      win: 'DICE ROLL',
      log: 'Choir Neural Static cancels your counter. The Spore-Hound Pack joins the defense. Both sides roll and two of your hits get through.',
      items: [
        { num: '#2 · COUNTERED', name: 'ZERO-DAY OVERRIDE', eff: 'NEUTRALIZED BY CHOIR NEURAL STATIC', countered: true },
        { num: '#1 · RESOLVED ✓', name: 'MYCELIAL SPORE PODFALL', eff: 'SPORE-HOUND PACK JOINS THE DEFENSE', top: true }
      ]
    },
    {
      win: 'DAMAGE',
      log: 'After the roll, play a tactic or spend Hero Fate to reroll up to three blanks. The Choir cancels both hits and holds the grove.',
      items: [
        { num: '#1 · DEFENDER (DAMAGE STACK)', name: 'HALLUCINOGENIC MIST', eff: 'CANCEL 2 INCOMING HITS BEFORE CASUALTIES LOCK', top: true }
      ]
    }
  ];

  const steps = [...ORDER_STEPS, ...STACK_STEPS];
  const ordersBtn = document.getElementById('orders-demo');
  const combatBtn = document.getElementById('combat-demo');
  const stackItemsEl = document.getElementById('stack-items');
  const stackLogEl = document.getElementById('stack-log');
  const stackWinEl = document.getElementById('stack-window');
  const stackNextBtn = document.getElementById('stack-next-btn');

  function renderStep(index) {
    const st = steps[index];
    const combat = index >= ORDER_STEPS.length;
    ordersBtn.setAttribute('aria-pressed', String(!combat));
    combatBtn.setAttribute('aria-pressed', String(combat));
    stackWinEl.textContent = `${index + 1}/${steps.length} · ${st.win}`;
    stackLogEl.textContent = st.log;
    stackItemsEl.innerHTML = st.items.map((it) => `
      <div class="stack-item ${it.top ? 'top' : ''} ${it.countered ? 'countered' : ''}">
        <div class="stack-item-hdr"><span>${it.num}</span><span>${combat ? 'STACK' : 'TURN'}</span></div>
        <div class="stack-item-name">${it.name}</div>
        <div class="stack-item-eff">${it.eff}</div>
      </div>`).join('');
    const next = (index + 1) % steps.length;
    stackNextBtn.textContent = next ? 'NEXT STEP ▶' : 'REPLAY ROUND ↺';
    stackNextBtn.onclick = () => renderStep(next);
  }
  ordersBtn.addEventListener('click', () => renderStep(0));
  combatBtn.addEventListener('click', () => renderStep(ORDER_STEPS.length));
  document.getElementById('stack-reset-btn').addEventListener('click', () => renderStep(0));
  renderStep(0);
})();
