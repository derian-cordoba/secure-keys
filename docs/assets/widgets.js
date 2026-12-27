/* Interactive parts of the docs. Each one starts only when its element is on the page.
   The lint playground mirrors lib/secure_keys/domain/scanning/sink_rule.rb: keep SINKS and
   ACCESS in step with that file (AGENTS.md, Documentation). */
(() => {
  'use strict';

  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
  const { highlight, esc } = window.SecureKeysDocs;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const random = (n) => { const bytes = new Uint8Array(n); crypto.getRandomValues(bytes); return [...bytes]; };
  const hex = (byte) => byte.toString(16).padStart(2, '0');

  /* Terminal screencast: complete at rest, replays on demand */
  const screen = $('#screencast');
  if (screen) {
    const transcript = screen.innerHTML;
    let playing = false;
    $('#replay')?.addEventListener('click', async () => {
      if (playing) return;
      if (reduce) { screen.innerHTML = transcript; return; }
      playing = true;
      screen.innerHTML = '';
      for (const line of transcript.split('\n')) {
        if (line.startsWith('<span class="p">$</span>')) {
          const holder = document.createElement('span'); holder.innerHTML = line;
          const plain = holder.textContent.slice(2);
          screen.insertAdjacentHTML('beforeend', '<span class="p">$</span> ');
          const typed = document.createElement('span'); screen.appendChild(typed);
          const caret = document.createElement('span'); caret.className = 'caret'; screen.appendChild(caret);
          for (const char of plain) { typed.textContent += char; await sleep(plain.length > 60 ? 12 : 26); }
          caret.remove(); typed.remove();
          screen.insertAdjacentHTML('beforeend', `${line.replace('<span class="p">$</span> ', '')}\n`);
          await sleep(320);
        } else {
          screen.insertAdjacentHTML('beforeend', `${line}\n`);
          await sleep(line.includes('BUILD') ? 560 : 240);
        }
      }
      screen.innerHTML = transcript;
      playing = false;
    });
  }

  /* Hero split key: K = A ⊕ B, new random bytes on every click */
  const hero = $('#hero-split');
  if (hero) {
    const row = (cls, label, bytes) => `<div class="keyrow ${cls}"><span>${label}</span><div class="bytes">${bytes.map((b) => `<span>${hex(b)}</span>`).join('')}</div></div>`;
    const render = () => {
      const key = random(8); const a = random(8); const b = key.map((k, i) => k ^ a[i]);
      hero.innerHTML = row('k', 'key K', key) + row('a', 'share A', a) + row('b', 'share B', b) + row('r', 'A ⊕ B', a.map((x, i) => x ^ b[i]));
    };
    render();
    $('#hero-split-again')?.addEventListener('click', render);
  }

  /* Build pipeline */
  const pipeline = $('#pipeline');
  if (pipeline) {
    const steps = [
      { title: 'Xcode starts the phase', text: 'The "[secure-keys] Generate secrets" phase is the target\'s first build phase and runs on every build. Xcode can\'t see changes in the Keychain or the environment, so it never skips it as up to date.',
        log: '<span class="dim">PhaseScriptExecution [secure-keys]\\ Generate\\ secrets</span>\n<span class="dim">cd "$SRCROOT"</span>\nsecure-keys source --output "$SCRIPT_OUTPUT_FILE_0"' },
      { title: 'Read the secrets', text: 'It reads the list of names, then each value: from the Keychain entry named after the identifier, from environment variables in CI, or from a secret manager. A missing value stops the build with the name that is missing.',
        log: 'source: <span class="ok">keychain</span>  identifier: secure-keys\nnames: apiKey, mapsKey\n<span class="dim">reading apiKey … ok</span>\n<span class="dim">reading mapsKey … ok</span>' },
      { title: 'Check what\'s allowed', text: 'Names listed under server_only in .secure-keys.yml are refused, and so is any value that looks like a live credential (sk_live_…, an AWS access key…) unless you pass --allow-production.',
        log: 'server_only: paymentsSecretKey <span class="dim">(not requested)</span>\napiKey   <span class="ok">allowed</span>\nmapsKey  <span class="ok">allowed</span>\n<span class="dim">for example:</span>\n<span class="bad">Secret \'stripeKey\' looks like a Stripe Secret Key. Keep it on a server (see App Attest / App Check), or pass --allow-production to embed it anyway.</span>' },
      { title: 'Encrypt', text: 'Each value gets a fresh random 256-bit key and is sealed with AES-256-GCM. The key is split into two XOR shares written at opposite ends of the file. When nothing changed since the last build, the file is left as it is.',
        log: 'apiKey   AES-256-GCM  key → <span class="warn">_sk0a ⊕ _sk0b</span>\nmapsKey  AES-256-GCM  key → <span class="warn">_sk1a ⊕ _sk1b</span>\n<span class="dim">new keys and nonces whenever anything changed</span>' },
      { title: 'Write and compile', text: 'The file is written atomically, with 0600 permissions, to .secure-keys/Generated/SecureKeys.swift, which is git-ignored. Xcode compiles it with the rest of your app; there is nothing to import.',
        log: '<span class="ok">Generated 2 secret(s) in .secure-keys/Generated/SecureKeys.swift</span>\n<span class="dim">CompileSwift … SecureKeys.swift</span>\n<span class="ok">** BUILD SUCCEEDED **</span>' },
    ];
    const stages = $$('.stage', pipeline);
    let current = 0; let timer = null;
    const show = (i) => {
      current = i;
      stages.forEach((stage, n) => {
        stage.classList.toggle('active', n === i);
        stage.classList.toggle('done', n < i);
        stage.setAttribute('aria-pressed', String(n === i));
      });
      $('#stage-title').textContent = steps[i].title;
      $('#stage-text').textContent = steps[i].text;
      $('#stage-log').innerHTML = steps[i].log;
    };
    stages.forEach((stage) => stage.addEventListener('click', () => { clearInterval(timer); show(Number(stage.dataset.i)); }));
    $('#step-next').addEventListener('click', () => { clearInterval(timer); show((current + 1) % steps.length); });
    $('#run-build').addEventListener('click', () => {
      clearInterval(timer); show(0);
      if (reduce) { show(steps.length - 1); return; }
      timer = setInterval(() => { if (current >= steps.length - 1) { clearInterval(timer); return; } show(current + 1); }, 1500);
    });
    show(0);
  }

  /* Annotated generated file */
  const anno = $('#anno');
  if (anno) {
    const notes = $$('.anno-note', anno);
    notes.forEach((note) => note.addEventListener('click', () => {
      const on = note.getAttribute('aria-pressed') !== 'true';
      notes.forEach((n) => n.setAttribute('aria-pressed', 'false'));
      $$('.l', anno).forEach((line) => line.classList.remove('on'));
      anno.classList.toggle('focus', on);
      if (!on) return;
      note.setAttribute('aria-pressed', 'true');
      $$(`.l[data-g="${note.dataset.g}"]`, anno).forEach((line) => line.classList.add('on'));
    }));
  }

  /* Key split, regenerated on demand */
  const bytes = $('#bytes');
  if (bytes) {
    let version = 1;
    const render = () => {
      const key = random(8); const a = random(8); const b = key.map((k, i) => k ^ a[i]); const back = a.map((x, i) => x ^ b[i]);
      const row = (cls, name, sub, values) => `<div class="brow ${cls}"><div class="name"><b>${name}</b>${sub}</div><div class="hex">${values.map((x) => `<span>${hex(x)}</span>`).join('')}</div></div>`;
      bytes.innerHTML = row('k', 'Key K', 'random, never stored', key)
        + row('', 'Share A', '_sk0a, top of the file', a)
        + row('', 'Share B', '_sk0b = K ⊕ A, bottom', b)
        + '<div class="xor">at runtime: A ⊕ B</div>'
        + row('r', 'Recovered K', back.every((x, i) => x === key[i]) ? 'matches K ✓' : 'mismatch', back);
      $('#build-no').textContent = `Version #${version}`;
    };
    $('#rebuild').addEventListener('click', () => { version += 1; render(); });
    render();
  }

  /* Default, redacted and strict */
  const modesRoot = $('#mode-demo');
  if (modesRoot) {
    const MODES = {
      plain: {
        install: 'secure-keys source install --target MyApp',
        code: [['', 'let apiKey = key(for: \\.apiKey)                 // String'], ['ok', 'request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")'], ['', ''], ['bad', 'print(apiKey)'], ['bad', 'logger.info("key \\(apiKey)")'], ['bad', 'let url = "https://api.example.com?key=\\(apiKey)"']],
        log: '<span class="ok">** BUILD SUCCEEDED **</span>\n\n<span class="dim">Console</span>\ndemo-api-key-123\nkey demo-api-key-123',
        meta: [['ok', 'builds'], ['err', 'value printed in logs']],
      },
      redacted: {
        install: 'secure-keys source install --target MyApp --redacted',
        code: [['', 'let apiKey = key(for: \\.apiKey)                 // SecureKeys.Secret'], ['ok', 'request.setValue(apiKey.reveal(), forHTTPHeaderField: "X-Api-Key")'], ['', ''], ['warn', 'print(apiKey)'], ['warn', 'logger.info("key \\(apiKey)")'], ['warn', 'let url = "https://api.example.com?key=\\(apiKey)"']],
        log: '<span class="warn">NetworkClient.swift:4:1: warning: \'print(_:separator:terminator:)\' is deprecated: Secrets must not be printed</span>\n<span class="warn">NetworkClient.swift:5:19: warning: \'appendInterpolation\' is deprecated: Secrets must not be interpolated</span>\n<span class="warn">NetworkClient.swift:6:41: warning: \'appendInterpolation\' is deprecated: Secrets must not be interpolated</span>\n<span class="ok">** BUILD SUCCEEDED **</span>\n\n<span class="dim">Console</span>\n&lt;redacted&gt;\nkey &lt;redacted&gt;',
        meta: [['ok', 'builds'], ['warn', '3 warnings'], ['ok', 'prints <redacted>']],
      },
      strict: {
        install: 'secure-keys source install --target MyApp --strict',
        code: [['', 'let apiKey = key(for: \\.apiKey)                 // SecureKeys.Secret'], ['ok', 'request.setValue(apiKey.reveal(), forHTTPHeaderField: "X-Api-Key")'], ['', ''], ['bad', 'print(apiKey)'], ['bad', 'logger.info("key \\(apiKey)")'], ['bad', 'let url = "https://api.example.com?key=\\(apiKey)"']],
        log: '<span class="bad">NetworkClient.swift:4:1: error: \'print(_:separator:terminator:)\' is deprecated: Secrets must not be printed</span>\n<span class="bad">NetworkClient.swift:5:19: error: \'appendInterpolation\' is deprecated: Secrets must not be interpolated</span>\n<span class="bad">NetworkClient.swift:6:41: error: \'appendInterpolation\' is deprecated: Secrets must not be interpolated</span>\n<span class="bad">** BUILD FAILED **</span>',
        meta: [['err', 'build fails'], ['err', '3 errors'], ['ok', 'nothing leaks']],
      },
    };
    const mark = (mode, kind) => {
      if (kind === 'ok') return '<span class="mark" style="color:var(--tok-str)">✓</span>';
      if (!kind) return '<span class="mark"></span>';
      if (mode === 'plain') return '<span class="mark" style="color:#ff8f84" title="leaks the value">!</span>';
      if (mode === 'redacted') return '<span class="mark" style="color:var(--tok-num)" title="warning">⚠</span>';
      return '<span class="mark" style="color:#ff8f84" title="error">✕</span>';
    };
    const buttons = $$('[data-mode]', modesRoot);
    const set = (mode) => {
      const m = MODES[mode];
      buttons.forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.mode === mode)));
      $('#mode-install').textContent = m.install;
      $('#mode-code').innerHTML = m.code.map(([kind, line]) => `${mark(mode, kind)} ${highlight(line, 'swift')}`).join('\n');
      $('#mode-log').innerHTML = m.log;
      $('#mode-meta').innerHTML = m.meta.map(([kind, text]) => `<span class="tag ${kind}">${esc(text)}</span>`).join('');
    };
    buttons.forEach((b) => b.addEventListener('click', () => set(b.dataset.mode)));
    set('strict');
  }

  /* Which variables CI tries: the exact name, then - to _ and uppercased, then SECURE_KEYS_ + that */
  const lookupInput = $('#lookup-name');
  if (lookupInput) {
    const render = () => {
      const name = lookupInput.value.trim() || 'apiKey';
      const normalized = name.replace(/-/g, '_').toUpperCase();
      const tried = [...new Set([name, normalized, `SECURE_KEYS_${normalized}`])];
      $('#lookup-out').innerHTML = tried.map((v) => `<li><code>${esc(v)}</code></li>`).join('');
    };
    lookupInput.addEventListener('input', render);
    render();
  }

  /* Build configuration → environment */
  const envSelect = $('#env-config');
  if (envSelect) {
    const ENVS = {
      Debug: [['SECURE_KEYS_ENV', 'development'], ['Source', 'Keychain (account my-app-dev)'], ['Embedded', 'apiKey, mapsKey, debugMenuToken']],
      Release: [['SECURE_KEYS_ENV', 'production'], ['Source', 'environment variables'], ['Embedded', 'apiKey, mapsKey'], ['Refused', 'paymentsSecretKey (server_only)']],
    };
    const render = () => {
      $('#env-out').innerHTML = ENVS[envSelect.value].map(([k, v]) => `<tr><th scope="row">${k}</th><td><code>${esc(v)}</code></td></tr>`).join('');
    };
    envSelect.addEventListener('change', render);
    render();
  }

  /* Lint playground: the same rule as lib/secure_keys/domain/scanning/sink_rule.rb */
  const lintSource = $('#lint-src');
  if (lintSource) {
    const SINKS = [
      /\b(?:print|debugPrint|dump|NSLog|os_log|fatalError|assertionFailure|preconditionFailure|assert|precondition)\s*\(/,
      /\.(?:trace|debug|info|notice|warning|error|critical|fault|log)\s*\(/,
    ];
    const ACCESS = /\bkey\(\s*(?:for:\s*)?\\?\.\w+\)?|\bSecureKeys\.\w+|\.reveal\(\)|\.withValue\b|\.secretKey\b|\.decryptedValue\b/;
    lintSource.value = [
      'let apiKey = key(for: \\.apiKey)',
      'request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")',
      '',
      'print("API key: \\(key(for: \\.apiKey))")',
      'logger.info("token \\(SecureKeys.githubToken)")',
      '// print(key(for: \\.apiKey))   comments are skipped',
      'print("apiKey loaded: \\(!AppConstants.apiKey.isEmpty)")   // no secret access on this line',
      'assert(!key(\\.mapsKey).reveal().isEmpty)',
    ].join('\n');
    const lint = () => {
      const findings = [];
      lintSource.value.split('\n').forEach((line, i) => {
        const trimmed = line.trim();
        if (trimmed.startsWith('//') || trimmed.startsWith('/*') || trimmed.startsWith('*')) return;
        const sink = SINKS.map((re) => line.match(re)).filter(Boolean).sort((a, b) => a.index - b.index)[0];
        if (!sink) return;
        const access = line.slice(sink.index + sink[0].length).match(ACCESS);
        if (!access) return;
        findings.push({ line: i + 1, column: sink.index, text: `${sink[0].replace(/\($/, '').trim()}(… ${access[0].trim()} …)` });
      });
      const count = $('#lint-count');
      count.textContent = findings.length ? `${findings.length} finding${findings.length > 1 ? 's' : ''} · exit 1` : 'clean · exit 0';
      count.className = `tag ${findings.length ? 'err' : 'ok'}`;
      $('#lint-out').innerHTML = findings.length
        ? findings.map((f) => `<li class="finding"><div class="where">Sources/Client.swift:${f.line}:${f.column} · secret_logged · high</div><div class="what">${esc(f.text)}</div></li>`).join('')
        : '<li class="finding clean"><div class="what">No secrets passed to print or logging calls</div></li>';
    };
    lintSource.addEventListener('input', lint);
    lint();
  }
})();
