/* secure-keys docs: the shell shared by every page.
   - VERSION is the only place the site states the released version (see AGENTS.md, Releases).
   - NAV is the only place pages are listed: the sidebar, the previous/next links and the
     header highlight all come from it. Paths are relative to docs/.
   Each page sets <html data-root> to its path back to docs/ ("." or "..") and <body data-page>
   to its NAV path. Without JavaScript, pages still read top to bottom; only the navigation
   helpers are missing. */
(() => {
  'use strict';

  const VERSION = '3.6.0';
  const REPO = 'https://github.com/derian-cordoba/secure-keys';

  const NAV = [
    { title: 'Start', items: [
      { path: 'index.html', label: 'Overview' },
      { path: 'guide.html', label: 'Step-by-step guide' },
      { path: 'how-it-works.html', label: 'How it works' },
      { path: 'sources.html', label: 'Where values come from' },
    ] },
    { title: 'Examples', items: [
      { path: 'examples/index.html', label: 'All examples' },
      { path: 'examples/swiftui-backend.html', label: 'SwiftUI + team backend' },
      { path: 'examples/multi-environment.html', label: 'Several environments' },
      { path: 'examples/uikit-firebase.html', label: 'UIKit + Firebase' },
      { path: 'examples/enterprise-app.html', label: 'Enterprise policy' },
    ] },
    { title: 'Guides', items: [
      { path: 'recipes.html', label: 'Recipes' },
      { path: 'fastlane.html', label: 'fastlane' },
      { path: 'generators.html', label: 'Tuist and XcodeGen' },
      { path: 'ci.html', label: 'GitLab CI and Bitrise' },
      { path: 'policy.html', label: 'Organization policy' },
      { path: 'rotation.html', label: 'Key rotation' },
      { path: 'best-practices.html', label: 'Best practices' },
    ] },
    { title: 'Reference', items: [
      { path: 'security.html', label: 'Security' },
      { path: 'reference.html', label: 'CLI and configuration' },
      { href: `${REPO}#readme`, label: 'Full README', external: true },
      { href: `${REPO}/blob/main/CHANGELOG.md`, label: 'Changelog', external: true },
    ] },
  ];

  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
  const esc = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const root = document.documentElement.dataset.root || '.';
  const page = document.body.dataset.page || 'index.html';
  const href = (path) => `${root}/${path}`;

  /* Sections of the single-page site (up to 3.2) now live on their own pages */
  const MOVED = {
    build: 'how-it-works.html#build', inside: 'how-it-works.html#generated-file', modes: 'how-it-works.html#modes',
    analytics: 'how-it-works.html#analytics', sources: 'sources.html', lint: 'best-practices.html#lint',
    safety: 'security.html', migrate: 'reference.html#migrating',
  };
  if (page === 'index.html' && MOVED[location.hash.slice(1)]) location.replace(href(MOVED[location.hash.slice(1)]));

  /* Version */
  $$('[data-version]').forEach((el) => { el.textContent = `v${VERSION}`; });
  $$('[data-version-plain]').forEach((el) => { el.textContent = VERSION; });

  /* Theme: the saved choice is applied by an inline script in <head>, before first paint */
  const themeButton = $('.theme-btn');
  if (themeButton) {
    const current = () => document.documentElement.dataset.theme
      || (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');
    const label = () => themeButton.setAttribute('aria-label', current() === 'dark' ? 'Switch to light theme' : 'Switch to dark theme');
    label();
    themeButton.addEventListener('click', () => {
      document.documentElement.dataset.theme = current() === 'dark' ? 'light' : 'dark';
      try { localStorage.setItem('sk-theme', document.documentElement.dataset.theme); } catch (e) { /* private mode */ }
      label();
    });
  }

  /* Header: mark the section the page belongs to */
  $$('.site-header nav a[data-section]').forEach((link) => {
    const section = link.dataset.section;
    const inSection = section === 'examples' ? page.startsWith('examples/')
      : section === 'docs' ? !page.startsWith('examples/') && page !== 'index.html'
        : false;
    if (inSection) link.setAttribute('aria-current', 'page');
  });

  /* Sidebar */
  const sidebar = $('#sidebar');
  if (sidebar) {
    sidebar.innerHTML = NAV.map((group) => `
      <div class="group">
        <p class="group-title">${esc(group.title)}</p>
        <ul>${group.items.map((item) => {
          const url = item.external ? item.href : href(item.path);
          const current = item.path === page ? ' aria-current="page"' : '';
          const ext = item.external ? ' target="_blank" rel="noopener"' : '';
          return `<li><a href="${url}"${current}${ext}>${esc(item.label)}${item.external ? '<span class="ext" aria-hidden="true">↗</span>' : ''}</a></li>`;
        }).join('')}</ul>
      </div>`).join('');
  }
  const menu = $('.menu-btn');
  if (menu) {
    menu.addEventListener('click', () => {
      const open = document.body.classList.toggle('menu-open');
      menu.setAttribute('aria-expanded', String(open));
    });
    document.addEventListener('click', (event) => {
      if (document.body.classList.contains('menu-open') && !event.target.closest('#sidebar, .menu-btn')) {
        document.body.classList.remove('menu-open');
        menu.setAttribute('aria-expanded', 'false');
      }
    });
    document.addEventListener('keydown', (event) => {
      if (event.key === 'Escape' && document.body.classList.contains('menu-open')) {
        document.body.classList.remove('menu-open');
        menu.setAttribute('aria-expanded', 'false');
        menu.focus();
      }
    });
  }

  /* Previous / next */
  const pager = $('#pager');
  if (pager) {
    const pages = NAV.flatMap((group) => group.items).filter((item) => !item.external);
    const index = pages.findIndex((item) => item.path === page);
    const prev = pages[index - 1];
    const next = pages[index + 1];
    pager.innerHTML = (prev ? `<a class="prev" href="${href(prev.path)}"><small>Previous</small>${esc(prev.label)}</a>` : '')
      + (next ? `<a class="next" href="${href(next.path)}"><small>Next</small>${esc(next.label)}</a>` : '');
    if (!prev && !next) pager.remove();
  }

  /* Heading ids, anchors and the "On this page" list */
  const article = $('.article');
  const slug = (text) => text.toLowerCase().replace(/[`'’"]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  if (article) {
    const used = new Set($$('[id]').map((el) => el.id));
    const headings = $$('h2, h3', article).filter((h) => !h.closest('.card, .threat, .panel, .dodont, .callout'));
    headings.forEach((heading) => {
      if (!heading.id) {
        let id = slug(heading.textContent); let n = 2;
        while (used.has(id)) id = `${slug(heading.textContent)}-${n++}`;
        heading.id = id; used.add(id);
      }
      heading.insertAdjacentHTML('beforeend', `<a class="anchor" href="#${heading.id}" aria-label="Link to this section">#</a>`);
    });
    const toc = $('#toc');
    if (toc) {
      const entries = headings.filter((h) => h.tagName === 'H2' || h.dataset.toc === 'yes');
      if (entries.length < 2) {
        toc.remove();
      } else {
        toc.innerHTML = `<p class="group-title">On this page</p><ul>${entries.map((h) =>
          `<li><a href="#${h.id}"${h.tagName === 'H3' ? ' class="sub"' : ''}>${esc(h.textContent.replace(/#$/, '').trim())}</a></li>`).join('')}</ul>`;
        const links = new Map($$('a', toc).map((a) => [a.getAttribute('href').slice(1), a]));
        const observer = new IntersectionObserver((records) => {
          records.forEach((record) => {
            if (!record.isIntersecting) return;
            links.forEach((a) => a.classList.remove('active'));
            links.get(record.target.id)?.classList.add('active');
          });
        }, { rootMargin: '-80px 0px -70% 0px' });
        entries.forEach((h) => observer.observe(h));
      }
    }
  }

  /* Syntax highlighting for the small samples on these pages */
  const RULES = {
    swift: /(\/\/[^\n]*)|("(?:[^"\\\n]|\\.)*")|(@\w+|#\w+)|\b(let|var|func|enum|struct|class|final|extension|import|private|internal|public|static|return|guard|else|if|try|in|self|true|false|nil|some|init|override|super|case|for|while)\b|\b([A-Z]\w*)\b|\b(0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b/g,
    bash: /(#[^\n]*)|("(?:[^"\\\n]|\\.)*"|'[^'\n]*')|(\$\{?\w+\}?)|\b(secure-keys|security|xcodebuild|bundle|exec|gem|brew|op|aws|vault|doppler|gh|git|npm|cd|export|source|printf|curl|jq|make|xed)\b|((?!))|(\s--?[a-zA-Z][\w-]*)/g,
    yaml: /(#[^\n]*)|("(?:[^"\\\n]|\\.)*"|'[^'\n]*')|(\$\{\{[^}]*\}\})|(^\s*-?\s*[\w.-]+(?=:))|((?!))|(\b\d+\b)/gm,
    ruby: /(#[^\n]*)|("(?:[^"\\\n]|\\.)*"|'[^'\n]*')|(\b[a-z_]\w*:(?!:)|:[a-z_]\w*)|\b(lane|private_lane|platform|desc|do|end|if|unless|else|true|false|nil|def|require|import|module|class|return)\b|\b([A-Z]\w*)\b|(\b\d+\b)/g,
    json: /((?!))|("(?:[^"\\\n]|\\.)*")(?=\s*:)|((?!))|((?!))|("(?:[^"\\\n]|\\.)*")|(\b(?:true|false|null|\d+)\b)/g,
  };
  const CLASSES = ['t-com', 't-str', 't-attr', 't-kw', 't-ty', 't-flag'];
  const highlight = (text, lang) => {
    if (lang === 'diff') {
      return text.split('\n').map((line) => line.startsWith('+') ? `<span class="t-add">${esc(line)}</span>`
        : line.startsWith('-') ? `<span class="t-del">${esc(line)}</span>` : esc(line)).join('\n');
    }
    const re = RULES[lang];
    if (!re) return esc(text);
    let out = ''; let last = 0;
    text.replace(re, (match, ...groups) => {
      const offset = groups[groups.length - 2];
      const index = groups.slice(0, 6).findIndex((g) => g !== undefined);
      let cls = CLASSES[index];
      if ((lang === 'swift' || lang === 'ruby') && index === 5) cls = 't-num';
      if (lang === 'json' && index === 1) cls = 't-ty';
      if (lang === 'json' && index === 4) cls = 't-str';
      if (lang === 'json' && index === 5) cls = 't-num';
      if (lang === 'yaml' && index === 3) cls = 't-ty';
      if (lang === 'yaml' && index === 5) cls = 't-num';
      if (lang === 'bash' && index === 2) cls = 't-ty';
      out += esc(text.slice(last, offset));
      out += index < 0 ? esc(match) : `<span class="${cls}">${esc(match)}</span>`;
      last = offset + match.length;
      return match;
    });
    return out + esc(text.slice(last));
  };
  window.SecureKeysDocs = { highlight, esc, VERSION };
  $$('code[data-lang]').forEach((el) => { el.innerHTML = highlight(el.textContent.replace(/\{\{VERSION\}\}/g, VERSION), el.dataset.lang); });

  /* Copy buttons: on every code panel, and on one-line commands */
  $$('.code').forEach((block) => {
    if ($('.copy', block) || block.dataset.copy === 'no') return;
    const button = document.createElement('button');
    button.type = 'button'; button.className = 'copy'; button.textContent = 'Copy';
    const title = $('.code-title', block);
    if (title) title.appendChild(button); else block.appendChild(button);
  });
  $$('.cmd').forEach((cmd) => {
    if ($('.copy', cmd)) return;
    cmd.insertAdjacentHTML('beforeend', '<button class="copy" type="button">Copy</button>');
  });
  document.addEventListener('click', async (event) => {
    const button = event.target.closest('.copy');
    if (!button || button.dataset.action) return;
    const holder = button.closest('.code, .cmd');
    const source = button.dataset.copyFrom ? document.getElementById(button.dataset.copyFrom) : $('pre code, code', holder);
    if (!source) return;
    try {
      await navigator.clipboard.writeText(source.textContent);
      button.textContent = 'Copied';
    } catch (e) {
      const range = document.createRange(); range.selectNodeContents(source);
      const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range);
      button.textContent = 'Selected';
    }
    setTimeout(() => { button.textContent = 'Copy'; }, 1500);
  });

  /* Tabs: [data-tabs] holds buttons with aria-controls pointing at their panels */
  $$('[data-tabs]').forEach((list) => {
    const tabs = $$('button[role="tab"]', list);
    const select = (tab) => tabs.forEach((t) => {
      const on = t === tab;
      t.setAttribute('aria-selected', String(on));
      t.tabIndex = on ? 0 : -1;
      const panel = document.getElementById(t.getAttribute('aria-controls'));
      if (!panel) return;
      // Command tabs share one panel and only swap its command; other tabs show their own panel
      if (t.dataset.cmd) {
        if (on) $('code', panel).textContent = t.dataset.cmd;
      } else {
        panel.hidden = !on;
      }
    });
    tabs.forEach((tab, i) => {
      tab.addEventListener('click', () => select(tab));
      tab.addEventListener('keydown', (event) => {
        const step = event.key === 'ArrowRight' ? 1 : event.key === 'ArrowLeft' ? -1 : 0;
        if (!step) return;
        const nextTab = tabs[(i + step + tabs.length) % tabs.length];
        select(nextTab); nextTab.focus();
      });
    });
  });

  /* Footer year-free version line */
  $$('[data-repo]').forEach((link) => { link.href = REPO + (link.dataset.repo || ''); });
})();
