// Injected by the iOS app. In-app game updates: checks for a newer game version,
// shows an update button, downloads it through the app, then reloads.
(function () {
  if (window.trsApp || !window.webkit || !webkit.messageHandlers.trsApp) return;
  var post = function (m) { webkit.messageHandlers.trsApp.postMessage(m); };
  var box = null, lastCheck = 0, manual = false, info = null, dismissed = 0;

  function css() {
    var st = document.createElement('style');
    st.textContent =
      '#trs-upd{position:fixed;left:50%;transform:translateX(-50%);top:calc(env(safe-area-inset-top,0px) + 8px);' +
      'z-index:2147483000;background:#127a7a;color:#fff;border-radius:14px;padding:10px 12px;display:flex;gap:10px;' +
      'align-items:center;box-shadow:0 6px 24px rgba(0,0,0,.35);font:500 14px/1.35 Mitr,"IBM Plex Sans Thai",system-ui,sans-serif;' +
      'max-width:calc(100vw - 24px)}' +
      '#trs-upd button{font:inherit;border:0;border-radius:10px;padding:7px 12px;cursor:pointer}' +
      '#trs-upd .go{background:#ff6a45;color:#fff;font-weight:600}' +
      '#trs-upd .x{background:transparent;color:#fff;padding:4px 6px;opacity:.8}' +
      '#trs-upd .bar{height:6px;background:rgba(255,255,255,.25);border-radius:3px;overflow:hidden;margin-top:6px;min-width:180px}' +
      '#trs-upd .bar i{display:block;height:100%;width:0;background:#fff;transition:width .2s}';
    document.head.appendChild(st);
  }
  function show(html) {
    if (!box) { box = document.createElement('div'); box.id = 'trs-upd'; document.body.appendChild(box); }
    box.innerHTML = html;
    var x = box.querySelector('.x');
    if (x) x.onclick = function () { dismissed = Date.now(); hide(); };
    var go = box.querySelector('.go');
    if (go) go.onclick = install;
  }
  function hide() { if (box) { box.remove(); box = null; } }
  function mb(b) { return (b / 1048576).toFixed(b < 10485760 ? 1 : 0) + ' MB'; }
  function save() {
    try { if (typeof mode !== 'undefined' && mode === 'play' && typeof window.save === 'function') window.save(true); } catch (e) {}
  }
  function install() {
    save();
    show('<div><div>กำลังดาวน์โหลดเกมเวอร์ชันใหม่…</div><div class="bar"><i></i></div></div>');
    post({ cmd: 'install' });
  }

  window.trsApp = {
    save: save,
    // Call trsApp.check(true) from a game menu button to check right away and
    // also show "already up to date". Calls with false only show news.
    check: function (byUser) {
      manual = !!byUser;
      if (!manual && Date.now() - lastCheck < 10 * 60 * 1000) return;
      lastCheck = Date.now();
      if (manual) show('<span>กำลังตรวจหาอัปเดต…</span>');
      post({ cmd: 'check' });
    },
    install: install,
    version: function () { return info; },
    onInfo: function (i) { info = i; },
    onCheck: function (r) {
      if (r.available) {
        if (!manual && Date.now() - dismissed < 30 * 60 * 1000) return;
        show('<span>🆕 มีเกมเวอร์ชันใหม่ ' + (r.label || '') + ' (' + mb(r.bytes) + ')<br><small>เกมจะเซฟแล้วรีโหลดเอง เซฟไม่หาย</small></span>' +
             '<button class="go">อัปเดต</button><button class="x" aria-label="ปิด">✕</button>');
      } else if (manual) {
        show('<span>' + (r.error ? 'เชื่อมต่ออินเทอร์เน็ตไม่ได้ ลองใหม่อีกครั้ง' : 'เกมเป็นเวอร์ชันล่าสุดแล้ว ' + (r.current || '')) + '</span><button class="x" aria-label="ปิด">✕</button>');
        setTimeout(hide, 4000);
      }
      manual = false;
    },
    onProgress: function (p) {
      var i = box && box.querySelector('.bar i');
      if (i) i.style.width = (p.total ? Math.round(p.done / p.total * 100) : 100) + '%';
      if (p.done >= p.total && box) box.firstChild.firstChild.textContent = 'ติดตั้งแล้ว กำลังเปิดเกมใหม่…';
    },
    onError: function () {
      show('<span>ดาวน์โหลดไม่สำเร็จ เกมเดิมยังเล่นได้ตามปกติ</span><button class="go">ลองอีกครั้ง</button><button class="x" aria-label="ปิด">✕</button>');
    }
  };
  css();
  post({ cmd: 'info' });
  setTimeout(function () { trsApp.check(false); }, 4000);
})();
