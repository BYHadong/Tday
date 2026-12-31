(function () {
  const RELEASES_PAGE = 'https://github.com/BYHadong/Tday/releases/latest';
  const API_URL = 'https://api.github.com/repos/BYHadong/Tday/releases/latest';

  function formatSize(bytes) {
    if (!bytes || typeof bytes !== 'number') return '';
    return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
  }

  function formatDate(iso) {
    if (!iso) return '';
    try {
      return new Date(iso).toLocaleDateString('ko-KR', {
        year: 'numeric',
        month: 'long',
        day: 'numeric',
      });
    } catch (_) {
      return iso.slice(0, 10);
    }
  }

  function shortSha(digest) {
    if (!digest || typeof digest !== 'string') return '';
    const clean = digest.replace(/^sha256:/i, '');
    return clean.length > 16 ? clean.slice(0, 12) + '…' + clean.slice(-4) : clean;
  }

  function isAtLeastV020(tag) {
    const m = /^v?(\d+)\.(\d+)/.exec(tag || '');
    if (!m) return false;
    return Number(m[1]) > 0 || Number(m[2]) >= 2;
  }

  function detectOs() {
    const ua = (navigator.userAgent || '').toLowerCase();
    if (ua.includes('android')) return 'android';
    if (ua.includes('windows')) return 'windows';
    return null;
  }

  function applyOsHighlight() {
    const os = detectOs();
    if (!os) return;
    document.querySelectorAll('[data-platform="' + os + '"]').forEach((el) => {
      el.classList.add('recommended');
      const tag = el.querySelector('.rec-tag');
      if (tag) tag.hidden = false;
    });
  }

  function setFallback(message) {
    const badge = document.getElementById('version-badge');
    if (badge) badge.textContent = message || '최신 버전은 GitHub Releases에서 확인';
    document.querySelectorAll('[data-dl]').forEach((a) => {
      a.href = RELEASES_PAGE;
    });
  }

  async function loadLatestRelease() {
    try {
      const res = await fetch(API_URL, { headers: { Accept: 'application/vnd.github+json' } });
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const data = await res.json();
      const tag = data.tag_name || '';
      const dateStr = formatDate(data.published_at);

      const badge = document.getElementById('version-badge');
      if (badge && tag) {
        badge.textContent = '최신 버전 ' + tag + (dateStr ? ' · ' + dateStr : '');
      }

      if (isAtLeastV020(tag)) {
        document.querySelectorAll('.badge-soon').forEach((b) => b.classList.add('hidden'));
      }

      const assets = Array.isArray(data.assets) ? data.assets : [];
      const androidAsset = assets.find((a) => /android.*\.apk$/i.test(a.name || ''));
      const windowsInstallerAsset = assets.find(
        (a) => /windows.*setup.*\.exe$/i.test(a.name || '') || /windows.*\.exe$/i.test(a.name || ''),
      );
      const windowsZipAsset = assets.find((a) => /windows.*\.zip$/i.test(a.name || ''));
      const wearAsset = assets.find((a) => /wear.*\.apk$/i.test(a.name || ''));

      bindPlatform('android', androidAsset, tag, dateStr);
      bindPlatform('windows', windowsInstallerAsset || windowsZipAsset, tag, dateStr);
      document.querySelectorAll('[data-dl="windows-zip"]').forEach((btn) => {
        btn.href = windowsZipAsset && windowsZipAsset.browser_download_url
          ? windowsZipAsset.browser_download_url
          : RELEASES_PAGE;
      });
      bindPlatform('wear', wearAsset, tag, dateStr);
    } catch (_) {
      setFallback('최신 버전은 GitHub Releases에서 확인');
    }
  }

  function bindPlatform(platform, asset, tag, dateStr) {
    document.querySelectorAll('[data-dl="' + platform + '"]').forEach((btn) => {
      btn.href = asset && asset.browser_download_url ? asset.browser_download_url : RELEASES_PAGE;
    });
    const meta = document.getElementById('meta-' + platform);
    if (meta && asset) {
      const parts = [];
      if (platform === 'wear') {
        const wm = /v\d+\.\d+\.\d+/i.exec(asset.name || '');
        if (wm) parts.push('버전 ' + wm[0]);
        else if (tag) parts.push('버전 ' + tag);
      } else if (tag) {
        parts.push('버전 ' + tag);
      }
      if (asset.size) parts.push(formatSize(asset.size));
      if (dateStr) parts.push(dateStr);
      meta.textContent = parts.join(' · ');
    }
    const shaWrap = document.getElementById('sha-' + platform);
    const shaCode = document.getElementById('sha-code-' + platform);
    const shaBtn = document.getElementById('sha-copy-' + platform);
    if (shaWrap && shaCode && asset && asset.digest) {
      const full = String(asset.digest).replace(/^sha256:/i, '');
      shaCode.textContent = shortSha(full);
      shaWrap.hidden = false;
      if (shaBtn) {
        shaBtn.addEventListener('click', async () => {
          try {
            await navigator.clipboard.writeText(full);
            shaBtn.textContent = '복사됨';
            setTimeout(() => { shaBtn.textContent = '복사'; }, 1600);
          } catch (_) {
            shaBtn.textContent = '실패';
          }
        });
      }
    }
  }

  function initGallery() {
    const tabs = document.querySelectorAll('.seg button[data-tab]');
    const panels = document.querySelectorAll('.carousel[data-panel]');
    tabs.forEach((tab) => {
      tab.addEventListener('click', () => {
        const target = tab.getAttribute('data-tab');
        tabs.forEach((t) => t.setAttribute('aria-selected', String(t === tab)));
        panels.forEach((p) => p.classList.toggle('hidden', p.getAttribute('data-panel') !== target));
      });
    });

    const dialog = document.getElementById('lightbox');
    const lbImg = document.getElementById('lb-img');
    const lbCap = document.getElementById('lb-cap');
    const lbClose = document.getElementById('lb-close');
    if (!dialog || !lbImg || !lbCap) return;

    document.querySelectorAll('.shot-card').forEach((card) => {
      card.addEventListener('click', () => {
        const img = card.querySelector('img');
        const cap = card.querySelector('span');
        if (!img) return;
        lbImg.src = img.src;
        lbImg.alt = img.alt;
        lbCap.textContent = cap ? cap.textContent : '';
        dialog.showModal();
      });
    });
    if (lbClose) lbClose.addEventListener('click', () => dialog.close());
    dialog.addEventListener('click', (e) => {
      if (e.target === dialog) dialog.close();
    });
  }

  function initMobileNav() {
    const btn = document.getElementById('nav-toggle');
    const drawer = document.getElementById('mobile-drawer');
    if (!btn || !drawer) return;
    btn.addEventListener('click', () => {
      const open = drawer.classList.toggle('open');
      btn.setAttribute('aria-expanded', String(open));
    });
    drawer.querySelectorAll('a').forEach((a) => {
      a.addEventListener('click', () => {
        drawer.classList.remove('open');
        btn.setAttribute('aria-expanded', 'false');
      });
    });
  }

  function initReveal() {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    if (!('IntersectionObserver' in window)) return;
    const els = document.querySelectorAll('.reveal');
    els.forEach((el) => el.classList.add('pending'));
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.remove('pending');
          io.unobserve(entry.target);
        }
      });
    }, { threshold: 0.02, rootMargin: '0px 0px 80px 0px' });
    els.forEach((el) => io.observe(el));
  }

  applyOsHighlight();
  loadLatestRelease();
  initGallery();
  initMobileNav();
  initReveal();
})();
