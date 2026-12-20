// My Bike — Client SPA (100% English UI, exported as JS string for Cloudflare Worker)
export const APP_JS = String.raw`
(function () {
  'use strict';

  // ---- Icons (crisp minimal SVG) ----
  const ICO = {
    home: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 10.5L12 3l9 7.5"/><path d="M5 10v10a1 1 0 001 1h12a1 1 0 001-1V10"/></svg>',
    history: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12a9 9 0 109-9 9.75 9.75 0 00-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l3 2"/></svg>',
    expense: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 22V4a2 2 0 012-2h6a2 2 0 012 2v18"/><path d="M13 10h2a2 2 0 012 2v6a2 2 0 002 2h0a2 2 0 002-2V9l-3-3"/><path d="M1 22h14"/><path d="M6 7h4"/></svg>',
    report: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 3v18h18"/><path d="M7 16v-5"/><path d="M12 16V8"/><path d="M17 16v-3"/></svg>',
    more: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/><circle cx="5" cy="12" r="1"/></svg>',
    bike: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="5.5" cy="16.5" r="3.5"/><circle cx="18.5" cy="16.5" r="3.5"/><path d="M5.5 16.5l4-7h5l4 7"/><path d="M9.5 9.5l2 7h-6"/><path d="M14.5 9.5l1-3h2"/></svg>',
    bell: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 00-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 01-3.46 0"/></svg>',
    mic: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="12" rx="3"/><path d="M19 10v2a7 7 0 01-14 0v-2"/><path d="M12 19v3"/></svg>',
    cam: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14.5 4h-5L7 7H4a2 2 0 00-2 2v9a2 2 0 002 2h16a2 2 0 002-2V9a2 2 0 00-2-2h-3l-2.5-3z"/><circle cx="12" cy="13" r="3"/></svg>',
    chev: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9l6 6 6-6"/></svg>',
    plus: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    x: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M18 6L6 18M6 6l12 12"/></svg>',
    wrench: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 000 1.4l1.6 1.6a1 1 0 001.4 0l3.77-3.77a6 6 0 01-7.94 7.94l-6.91 6.91a2.12 2.12 0 01-3-3l6.91-6.91a6 6 0 017.94-7.94l-3.76 3.76z"/></svg>',
    doc: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6"/><path d="M16 13H8M16 17H8M10 9H8"/></svg>',
    fuel: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 22V4a2 2 0 012-2h6a2 2 0 012 2v18"/><path d="M13 10h2a2 2 0 012 2v6a2 2 0 004 0V9l-3-3"/><path d="M6 7h4"/></svg>',
    warn: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z"/><path d="M12 9v4M12 17h.01"/></svg>',
    check: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6L9 17l-5-5"/></svg>',
    dl: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4"/><path d="M7 10l5 5 5-5M12 15V3"/></svg>',
    print: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9V2h12v7"/><path d="M6 18H4a2 2 0 01-2-2v-5a2 2 0 012-2h16a2 2 0 012 2v5a2 2 0 01-2 2h-2"/><rect x="6" y="14" width="12" height="8"/></svg>',
    pin: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0118 0z"/><circle cx="12" cy="10" r="3"/></svg>',
    gear: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 00.33 1.82l.06.06a2 2 0 010 2.83 2 2 0 01-2.83 0l-.06-.06a1.65 1.65 0 00-1.82-.33 1.65 1.65 0 00-1 1.51V21a2 2 0 01-4 0v-.09A1.65 1.65 0 009 19.4a1.65 1.65 0 00-1.82.33l-.06.06a2 2 0 01-2.83-2.83l.06-.06a1.65 1.65 0 00.33-1.82 1.65 1.65 0 00-1.51-1H3a2 2 0 010-4h.09A1.65 1.65 0 004.6 9a1.65 1.65 0 00-.33-1.82l-.06-.06a2 2 0 012.83-2.83l.06.06a1.65 1.65 0 001.82.33H9a1.65 1.65 0 001-1.51V3a2 2 0 014 0v.09a1.65 1.65 0 001 1.51 1.65 1.65 0 001.82-.33l.06-.06a2 2 0 012.83 2.83l-.06.06a1.65 1.65 0 00-.33 1.82V9a1.65 1.65 0 001.51 1H21a2 2 0 010 4h-.09a1.65 1.65 0 00-1.51 1z"/></svg>',
    trash: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M3 6h18M8 6V4h8v2M19 6l-1 14a2 2 0 01-2 2H8a2 2 0 01-2-2L5 6"/></svg>',
    edit: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 20h9M16.5 3.5a2.12 2.12 0 013 3L7 19l-4 1 1-4L16.5 3.5z"/></svg>',
    sun: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="5"/><path d="M12 1v2M12 21v2M4.22 4.22l1.42 1.42M18.36 18.36l1.42 1.42M1 12h2M21 12h2M4.22 19.78l1.42-1.42M18.36 5.64l1.42-1.42"/></svg>',
  };

  // ---- App State ----
  const state = {
    auth: { checked: false, pin_set: true, authenticated: false },
    tab: 'home',
    expenseSub: 'fuel',
    moreSection: null, // null | bikes | documents | services | masters | settings
    reportPeriod: 'monthly',
    reportDate: todayLocal(),
    reportMonth: todayLocal().slice(0, 7),
    reportFrom: todayLocal().slice(0, 7) + '-01',
    reportTo: todayLocal(),
    historyMonth: todayLocal().slice(0, 7),
    selectedBikeId: localStorage.getItem('majhi_bike_id') || '',
    theme: localStorage.getItem('majhi_bike_theme') || 'system',
    dashboard: null,
    history: [],
    fuelData: null,
    bills: [],
    documents: [],
    services: [],
    vendors: [],
    items: [],
    report: null,
    pinBuffer: '',
    pinConfirm: '',
    pinStep: 1,
    listening: false,
    revealedDocs: {},
  };

  function applyTheme(t) {
    state.theme = t;
    localStorage.setItem('majhi_bike_theme', t);
    if (t === 'dark') document.documentElement.setAttribute('data-theme', 'dark');
    else if (t === 'light') document.documentElement.setAttribute('data-theme', 'light');
    else document.documentElement.removeAttribute('data-theme');
  }
  applyTheme(state.theme);

  // ---- Helpers ----
  function todayLocal() {
    const d = new Date(Date.now() + 5.5 * 3600000);
    return d.toISOString().slice(0, 10);
  }
  const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function fmtDate(ds) {
    if (!ds) return '-';
    const p = ds.split('-');
    if (p.length !== 3) return ds;
    return Number(p[2]) + ' ' + (MONTHS[Number(p[1]) - 1] || p[1]) + ' ' + p[0];
  }
  function fmtTime(iso) {
    if (!iso) return 'No time';
    const d = new Date(iso);
    const ist = new Date(d.getTime() + 5.5 * 3600000);
    let h = ist.getUTCHours(), m = String(ist.getUTCMinutes()).padStart(2, '0');
    const ap = h >= 12 ? 'PM' : 'AM';
    h = h % 12 || 12;
    return h + ':' + m + ' ' + ap;
  }
  function fmtKm(m) {
    if (m === null || m === undefined) return '—';
    return (m / 1000).toLocaleString('en-IN', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  }
  function fmtL(ml) {
    if (ml === null || ml === undefined) return '—';
    return (ml / 1000).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }
  function fmtRs(paise) {
    if (paise === null || paise === undefined) return '—';
    return '₹' + (paise / 100).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }
  function fmtRsShort(paise) {
    if (paise === null || paise === undefined) return '—';
    const rs = paise / 100;
    return '₹' + rs.toLocaleString('en-IN', { minimumFractionDigits: rs % 1 === 0 ? 0 : 2, maximumFractionDigits: 2 });
  }
  function esc(s) {
    return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }
  function maskDoc(s) {
    if (!s) return '—';
    if (s.length <= 4) return '••••';
    return '•••• ' + s.slice(-4);
  }
  function idemKey() {
    return (crypto && crypto.randomUUID) ? crypto.randomUUID() : String(Date.now()) + Math.random();
  }
  let toastTimer = null;
  function toast(msg, ms) {
    const el = document.getElementById('toast');
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), ms || 2800);
  }

  async function api(path, opts) {
    const o = Object.assign({ method: 'GET', headers: {} }, opts || {});
    if (o.body && typeof o.body === 'object' && !(o.body instanceof FormData)) {
      o.headers['Content-Type'] = 'application/json';
      o.body = JSON.stringify(o.body);
    }
    const res = await fetch(path, o);
    let data = {};
    try { data = await res.json(); } catch (e) {}
    if (res.status === 401 && data.needs_auth) {
      state.auth.authenticated = false;
      render();
    }
    return { status: res.status, ok: res.ok, data: data };
  }

  // ---- Image Compression + R2 Upload + Optional OCR ----
  async function compressImageFile(file) {
    if (file.type === 'application/pdf') {
      return await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve({ dataUrl: reader.result, mime: 'application/pdf' });
        reader.onerror = reject;
        reader.readAsDataURL(file);
      });
    }
    return await new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => {
        const img = new Image();
        img.onload = () => {
          const maxDim = 1280;
          let w = img.width, h = img.height;
          if (w > maxDim || h > maxDim) {
            if (w > h) { h = Math.round(h * maxDim / w); w = maxDim; }
            else { w = Math.round(w * maxDim / h); h = maxDim; }
          }
          const c = document.createElement('canvas');
          c.width = w; c.height = h;
          const ctx = c.getContext('2d');
          ctx.drawImage(img, 0, 0, w, h);
          resolve({ dataUrl: c.toDataURL('image/jpeg', 0.78), mime: 'image/jpeg' });
        };
        img.onerror = reject;
        img.src = reader.result;
      };
      reader.onerror = reject;
      reader.readAsDataURL(file);
    });
  }

  async function uploadMediaData(dataUrl, mime, category) {
    const r = await api('/api/media/upload', {
      method: 'POST',
      body: { data_base64: dataUrl, mime_type: mime, category: category, bike_id: state.selectedBikeId || null }
    });
    if (!r.ok) throw new Error(r.data.error || 'Upload failed');
    return r.data.key;
  }

  async function runOcr(dataUrl, mime, task) {
    return await api('/api/ai/ocr', {
      method: 'POST',
      body: { data_base64: dataUrl, mime_type: mime, task: task }
    });
  }

  // ---- Modal Helpers ----
  function openModal(title, bodyHtml, footHtml) {
    const root = document.getElementById('modal-root');
    root.innerHTML =
      '<div class="modal-backdrop" id="mb-bg">' +
        '<div class="modal-sheet" role="dialog" aria-modal="true">' +
          '<div class="modal-handle"></div>' +
          '<div class="modal-head"><h2 class="modal-title">' + esc(title) + '</h2>' +
            '<button class="icon-btn" id="mb-close" aria-label="Close">' + ICO.x + '</button></div>' +
          '<div class="modal-body" id="mb-body">' + bodyHtml + '</div>' +
          (footHtml ? '<div class="modal-foot" id="mb-foot">' + footHtml + '</div>' : '') +
        '</div>' +
      '</div>';
    document.getElementById('mb-close').onclick = closeModal;
    document.getElementById('mb-bg').onclick = function (e) { if (e.target.id === 'mb-bg') closeModal(); };
  }
  function closeModal() { document.getElementById('modal-root').innerHTML = ''; }
  function openImagePreview(url, title) {
    openModal(title || 'Photo', '<div style="text-align:center"><img src="' + esc(url) + '" style="max-width:100%;border-radius:12px" /></div>', '');
  }

  // ---- Data Loading ----
  async function loadDashboard() {
    const q = state.selectedBikeId ? ('?bike_id=' + encodeURIComponent(state.selectedBikeId)) : '';
    const r = await api('/api/dashboard' + q);
    if (r.ok) {
      state.dashboard = r.data;
      if (r.data.selected_bike) {
        state.selectedBikeId = r.data.selected_bike.id;
        localStorage.setItem('majhi_bike_id', state.selectedBikeId);
      }
    }
  }
  async function loadHistory() {
    const q = '?bike_id=' + encodeURIComponent(state.selectedBikeId) + '&month=' + encodeURIComponent(state.historyMonth);
    const r = await api('/api/history' + q);
    if (r.ok) state.history = r.data.groups || [];
  }
  async function loadExpenses() {
    const q = '?bike_id=' + encodeURIComponent(state.selectedBikeId);
    const [f, m, v, i] = await Promise.all([
      api('/api/fuel' + q),
      api('/api/maintenance' + q),
      api('/api/vendors'),
      api('/api/items'),
    ]);
    if (f.ok) state.fuelData = f.data;
    if (m.ok) state.bills = m.data.bills || [];
    if (v.ok) state.vendors = v.data.vendors || [];
    if (i.ok) state.items = i.data.items || [];
  }
  async function loadMoreData() {
    const q = state.selectedBikeId ? ('?bike_id=' + encodeURIComponent(state.selectedBikeId)) : '';
    const [d, s, v, i] = await Promise.all([
      api('/api/documents' + q),
      api('/api/services' + q),
      api('/api/vendors'),
      api('/api/items'),
    ]);
    if (d.ok) state.documents = d.data.documents || [];
    if (s.ok) state.services = s.data.services || [];
    if (v.ok) state.vendors = v.data.vendors || [];
    if (i.ok) state.items = i.data.items || [];
  }
  async function loadReport() {
    let q = '?bike_id=' + encodeURIComponent(state.selectedBikeId) + '&period=' + state.reportPeriod;
    if (state.reportPeriod === 'daily') q += '&date=' + encodeURIComponent(state.reportDate);
    else if (state.reportPeriod === 'monthly') q += '&month=' + encodeURIComponent(state.reportMonth);
    else q += '&from=' + encodeURIComponent(state.reportFrom) + '&to=' + encodeURIComponent(state.reportTo);
    const r = await api('/api/reports' + q);
    if (r.ok) state.report = r.data;
  }
  async function refreshCurrentTab() {
    await loadDashboard();
    if (state.selectedBikeId) {
      if (state.tab === 'history') await loadHistory();
      else if (state.tab === 'expense') await loadExpenses();
      else if (state.tab === 'report') await loadReport();
      else if (state.tab === 'more') await loadMoreData();
    }
    render();
  }

  // ---- Auth / PIN Screen ----
  function renderPinScreen() {
    const isSetup = !state.auth.pin_set;
    const title = isSetup ? (state.pinStep === 1 ? 'Set your 4-digit PIN' : 'Confirm your PIN') : 'Unlock My Bike';
    const sub = isSetup ? 'Keeps your odometer logs, photos, RC & PUC private.' : 'Enter your 4-digit PIN to continue';
    let dots = '';
    for (let i = 0; i < 4; i++) dots += '<div class="pin-dot ' + (state.pinBuffer.length > i ? 'filled' : '') + '"></div>';
    const keys = ['1','2','3','4','5','6','7','8','9','','0','⌫'];
    let kHtml = '';
    for (const k of keys) {
      if (!k) kHtml += '<div></div>';
      else kHtml += '<button class="key-btn" data-key="' + k + '">' + k + '</button>';
    }
    document.getElementById('app').innerHTML =
      '<div class="pin-screen">' +
        '<div class="pin-hero">' +
          '<img src="/icon.svg" width="68" height="68" alt="My Bike" />' +
          '<h1>' + title + '</h1>' +
          '<p>' + sub + '</p>' +
        '</div>' +
        '<div class="pin-dots">' + dots + '</div>' +
        '<div class="keypad">' + kHtml + '</div>' +
      '</div>';
    document.querySelectorAll('.key-btn').forEach((btn) => {
      btn.onclick = async () => {
        const k = btn.getAttribute('data-key');
        if (k === '⌫') { state.pinBuffer = state.pinBuffer.slice(0, -1); renderPinScreen(); return; }
        if (state.pinBuffer.length >= 4) return;
        state.pinBuffer += k;
        renderPinScreen();
        if (state.pinBuffer.length === 4) {
          const entered = state.pinBuffer;
          state.pinBuffer = '';
          if (isSetup) {
            if (state.pinStep === 1) { state.pinConfirm = entered; state.pinStep = 2; renderPinScreen(); return; }
            if (entered !== state.pinConfirm) { toast('PINs do not match. Try again.'); state.pinStep = 1; state.pinConfirm = ''; renderPinScreen(); return; }
            const r = await api('/api/auth/setup', { method: 'POST', body: { pin: entered } });
            if (r.ok) { state.auth.pin_set = true; state.auth.authenticated = true; toast('PIN set! Welcome.'); await refreshCurrentTab(); }
            else { toast(r.data.error || 'Error setting PIN'); state.pinStep = 1; renderPinScreen(); }
          } else {
            const r = await api('/api/auth/login', { method: 'POST', body: { pin: entered } });
            if (r.ok) { state.auth.authenticated = true; await refreshCurrentTab(); }
            else { toast(r.data.error || 'Incorrect PIN'); renderPinScreen(); }
          }
        }
      };
    });
  }

  // ---- Top Bar & Bottom Nav ----
  function renderTopBar() {
    const d = state.dashboard || {};
    const bike = d.selected_bike;
    const count = d.alert_count || 0;
    return '<header class="topbar no-print">' +
      '<button class="bike-picker" id="btn-bike-picker">' +
        '<div class="bike-avatar">' + ICO.bike + '</div>' +
        '<div>' +
          '<div class="bike-picker-name">' + esc(bike ? bike.name : 'Add Bike') + '</div>' +
          '<div class="bike-picker-sub">' + esc(bike ? (bike.reg_number || 'No plate yet') : 'Get started') + ' ' + ICO.chev + '</div>' +
        '</div>' +
      '</button>' +
      '<div class="topbar-actions">' +
        '<button class="icon-btn mic-fab ' + (state.listening ? 'listening' : '') + '" id="btn-voice" aria-label="Voice entry">' + ICO.mic + '</button>' +
        '<button class="icon-btn" id="btn-alerts" aria-label="Alerts">' + ICO.bell +
          (count > 0 ? '<span class="badge-dot">' + count + '</span>' : '') +
        '</button>' +
      '</div>' +
    '</header>';
  }

  function renderBottomNav() {
    const items = [
      { id: 'home', label: 'Today', ico: ICO.home },
      { id: 'history', label: 'Log', ico: ICO.history },
      { id: 'expense', label: 'Expenses', ico: ICO.expense },
      { id: 'report', label: 'Reports', ico: ICO.report },
      { id: 'more', label: 'More', ico: ICO.more },
    ];
    return '<nav class="bottom-nav no-print">' + items.map((it) =>
      '<button class="nav-btn ' + (state.tab === it.id ? 'active' : '') + '" data-tab="' + it.id + '">' +
        '<div class="nav-pill">' + it.ico + '</div><span>' + it.label + '</span>' +
      '</button>'
    ).join('') + '</nav>';
  }

  // ---- HOME TAB (Today) ----
  function renderHomeTab() {
    const d = state.dashboard;
    if (!d || !d.selected_bike) {
      return '<div class="card empty" style="margin-top:24px">' +
        '<div style="color:var(--primary)">' + ICO.bike + '</div>' +
        '<h3>Welcome to My Bike!</h3>' +
        '<p>Add your motorcycle name, tank size, and opening odometer reading to start tracking.</p>' +
        '<button class="btn btn-primary btn-block" id="btn-add-first-bike">' + ICO.plus + ' Add Bike</button>' +
      '</div>';
    }
    const open = d.open_ride;
    const fa = d.fuel_analytics || {};
    const isOldOpen = open && open.business_date < d.today;
    const statusPill = open
      ? (isOldOpen
          ? '<span class="pill pill-warning">' + ICO.warn + ' Unclosed ride</span>'
          : '<span class="pill pill-success">● Ride Active</span>')
      : '<span class="pill pill-neutral">Idle</span>';

    const pct = fa.estimated_fuel_percent;
    const fillCls = pct !== null ? (pct <= 20 ? 'low' : pct <= 40 ? 'mid' : '') : '';
    const fuelText = fa.estimated_fuel_ml !== null
      ? ('Est. ' + fmtL(fa.estimated_fuel_ml) + ' L' + (fa.tank_capacity_ml ? ' / ' + (fa.tank_capacity_ml / 1000).toFixed(1) + ' L' : ''))
      : 'Not enough data yet';
    const fuelSub = fa.estimated_fuel_ml !== null
      ? ((fa.estimated_range_km !== null ? ('Est. ~' + fa.estimated_range_km + ' km range · ') : '') + 'as of ' + fmtKm(d.latest_odo_m) + ' km')
      : 'Set tank size and record a full tank to track fuel';

    const mileageVal = fa.active_mileage_kmpl ? (fa.active_mileage_kmpl.toFixed(1) + ' km/L') : '—';
    const mileageSub = fa.mileage_basis === 'measured_full_to_full'
      ? 'Full-to-full measured'
      : (fa.mileage_basis === 'owner_estimate' ? 'Your estimate' : 'Fill full tank twice');

    let alertsHtml = '';
    if (d.bike_alerts && d.bike_alerts.length > 0) {
      alertsHtml = d.bike_alerts.slice(0, 2).map((a) =>
        '<div class="alert-item alert-' + a.severity + '" data-alert-nav="' + esc(a.section || a.tab) + '">' +
          ICO.warn +
          '<div class="alert-body"><div class="alert-title">' + esc(a.title) + '</div><div class="alert-sub">' + esc(a.subtitle) + '</div></div>' +
        '</div>'
      ).join('');
    }

    const actHtml = (d.recent_activity || []).length === 0
      ? '<div class="card-sub">No activity yet. Start your first ride above!</div>'
      : (d.recent_activity || []).map((it) => {
          if (it.kind === 'ride') {
            const st = it.status === 'open' ? '<span class="pill pill-success">Active</span>' : (it.close_method === 'rollover' ? '<span class="pill pill-warning">Auto-closed</span>' : '');
            return '<div class="list-row"><div class="row-icon">' + ICO.bike + '</div>' +
              '<div class="row-main"><div class="row-title">' + esc(it.start_place || 'Ride') + (it.end_place ? ' → ' + esc(it.end_place) : '') + ' ' + st + '</div>' +
              '<div class="row-sub">' + fmtDate(it.business_date) + ' · ' + fmtKm(it.start_odo_m) + (it.end_odo_m !== null ? ' → ' + fmtKm(it.end_odo_m) : '') + ' km</div></div>' +
              '<div class="row-right"><div class="row-val">' + (it.distance_m !== null ? fmtKm(it.distance_m) + ' km' : 'Open') + '</div></div></div>';
          }
          if (it.kind === 'fuel') {
            return '<div class="list-row"><div class="row-icon" style="color:var(--warning)">' + ICO.fuel + '</div>' +
              '<div class="row-main"><div class="row-title">Fuel ' + (it.is_full_tank ? '<span class="pill pill-primary">Full Tank</span>' : '') + '</div>' +
              '<div class="row-sub">' + fmtDate(it.business_date) + (it.pump_name ? ' · ' + esc(it.pump_name) : '') + ' · ' + fmtL(it.qty_ml) + ' L</div></div>' +
              '<div class="row-right"><div class="row-val">' + fmtRsShort(it.amount_paise) + '</div></div></div>';
          }
          return '<div class="list-row"><div class="row-icon" style="color:var(--error)">' + ICO.wrench + '</div>' +
            '<div class="row-main"><div class="row-title">Maintenance Bill</div>' +
            '<div class="row-sub">' + fmtDate(it.business_date) + (it.vendor_name ? ' · ' + esc(it.vendor_name) : '') + '</div></div>' +
            '<div class="row-right"><div class="row-val">' + fmtRsShort(it.total_paise) + '</div></div></div>';
        }).join('');

    return '' +
      '<div class="meter-hero">' +
        '<div class="meter-top-row">' +
          '<div>' +
            '<div class="meter-label">Last confirmed odometer</div>' +
            '<div class="meter-value">' + fmtKm(d.latest_odo_m) + '<span class="meter-unit">km</span></div>' +
            '<div class="meter-meta">' + (d.latest_reading ? fmtDate(d.latest_reading.business_date) + ' · ' + fmtTime(d.latest_reading.reading_at) : 'Opening reading') + '</div>' +
          '</div>' +
          statusPill +
        '</div>' +
        '<div class="fuel-gauge-wrap">' +
          '<div style="display:flex;justify-content:space-between;font-size:12.5px;margin-bottom:4px">' +
            '<span><strong>Tank Level:</strong> ' + fuelText + '</span>' +
            (pct !== null ? '<span class="num"><strong>' + pct + '%</strong></span>' : '') +
          '</div>' +
          '<div class="fuel-bar-track"><div class="fuel-bar-fill ' + fillCls + '" style="width:' + (pct !== null ? pct : 0) + '%"></div></div>' +
          '<div class="meter-meta" style="margin-top:4px">' + fuelSub + (fa.needs_fuel_check ? ' · <span style="color:var(--warning)">Check level</span>' : '') + '</div>' +
        '</div>' +
      '</div>' +

      (open
        ? '<div class="btn-row">' +
            '<button class="btn btn-primary" id="btn-close-ride">' + ICO.cam + ' End Ride</button>' +
            '<button class="btn btn-soft" id="btn-add-fuel">' + ICO.fuel + ' Add Fuel</button>' +
          '</div>' +
          '<div class="btn-row">' +
            '<button class="btn btn-outline btn-sm" id="btn-add-stop">' + ICO.pin + ' Add Stop</button>' +
            '<button class="btn btn-outline btn-sm" id="btn-start-ride">' + ICO.plus + ' New Start</button>' +
          '</div>'
        : '<div class="btn-row">' +
            '<button class="btn btn-primary" id="btn-start-ride">' + ICO.cam + ' Start Ride</button>' +
            '<button class="btn btn-soft" id="btn-add-fuel">' + ICO.fuel + ' Add Fuel</button>' +
          '</div>') +

      (open
        ? '<div class="card card-tight" style="border-color:var(--primary)">' +
            '<div style="display:flex;justify-content:space-between;align-items:center">' +
              '<div><div class="stat-label">Active Ride (' + fmtDate(open.business_date) + ')</div>' +
              '<div style="font-weight:700">From ' + fmtKm(open.start_odo_m) + ' km' + (open.start_place ? ' · ' + esc(open.start_place) : '') + '</div></div>' +
              '<span class="pill pill-primary">' + (d.latest_odo_m > open.start_odo_m ? ('+' + fmtKm(d.latest_odo_m - open.start_odo_m) + ' km') : 'Open') + '</span>' +
            '</div>' +
          '</div>'
        : '') +

      '<div class="stats-grid">' +
        '<div class="stat-box"><div class="stat-label">Today Completed</div><div class="stat-val">' + fmtKm(d.today_completed_m) + ' km</div><div class="stat-sub">' + (d.today_ride_count || 0) + ' rides</div></div>' +
        '<div class="stat-box"><div class="stat-label">Live Average</div><div class="stat-val">' + mileageVal + '</div><div class="stat-sub">' + mileageSub + '</div></div>' +
        '<div class="stat-box"><div class="stat-label">This Month</div><div class="stat-val">' + fmtKm(d.month_summary.distance_m) + ' km</div><div class="stat-sub">' + d.month_summary.rides + ' rides</div></div>' +
        '<div class="stat-box"><div class="stat-label">Month Spend</div><div class="stat-val">' + fmtRsShort(d.month_summary.fuel_paise + d.month_summary.maint_paise) + '</div><div class="stat-sub">Fuel ' + fmtRsShort(d.month_summary.fuel_paise) + '</div></div>' +
      '</div>' +

      (alertsHtml ? '<div class="list">' + alertsHtml + '</div>' : '') +

      '<div class="card">' +
        '<div class="card-head"><h3 class="card-title">Recent Activity</h3><button class="btn btn-outline btn-sm" id="btn-go-maint">' + ICO.wrench + ' Add Part</button></div>' +
        '<div class="list">' + actHtml + '</div>' +
      '</div>';
  }

  // ---- HISTORY TAB (Log) ----
  function renderHistoryTab() {
    let html = '<div class="card card-tight" style="display:flex;align-items:center;justify-content:space-between;gap:10px">' +
      '<strong style="font-size:14px">Select Month</strong>' +
      '<input type="month" class="input" id="hist-month" style="width:auto;min-height:40px" value="' + esc(state.historyMonth) + '" />' +
    '</div>';

    if (!state.history.length) {
      html += '<div class="card empty"><h3>No logs for this month</h3><p>Start a ride or add fuel/maintenance entries.</p></div>';
      return html;
    }

    for (const grp of state.history) {
      html += '<div class="date-hdr"><span>' + fmtDate(grp.date) + '</span><span class="num">' + fmtKm(grp.total_distance_m) + ' km' + (grp.total_spend_paise > 0 ? ' · ' + fmtRsShort(grp.total_spend_paise) : '') + '</span></div>';
      html += '<div class="list">';
      for (const it of grp.items) {
        if (it.kind === 'ride') {
          const badges = [];
          if (it.status === 'open') badges.push('<span class="pill pill-success">Active</span>');
          if (it.close_method === 'rollover') badges.push('<span class="pill pill-warning">Auto-closed</span>');
          if (it.close_method === 'overnight_closed') badges.push('<span class="pill pill-primary">Overnight</span>');
          if (it.is_corrected) badges.push('<span class="pill pill-neutral">Edited</span>');
          const stopTxt = (it.stops && it.stops.length) ? ('<div class="row-sub">Stops: ' + it.stops.map((s) => esc(s.name)).join(' → ') + '</div>') : '';
          html += '<div class="list-row"><div class="row-icon">' + ICO.bike + '</div>' +
            '<div class="row-main"><div class="row-title">' + esc(it.start_place || 'Start') + (it.end_place ? ' → ' + esc(it.end_place) : '') + ' ' + badges.join(' ') + '</div>' +
            '<div class="row-sub num">' + fmtKm(it.start_odo_m) + (it.end_odo_m !== null ? ' → ' + fmtKm(it.end_odo_m) : '') + ' km · ' + fmtTime(it.start_at) + (it.end_time_known ? ' – ' + fmtTime(it.end_at) : (it.close_method === 'rollover' ? ' (end time unavailable)' : '')) + '</div>' +
            stopTxt + '</div>' +
            '<div class="row-right"><div class="row-val">' + (it.distance_m !== null ? fmtKm(it.distance_m) + ' km' : 'Open') + '</div>' +
            '<button class="btn btn-outline btn-sm" style="margin-top:4px;min-height:30px;padding:2px 8px" data-edit-ride="' + it.id + '">' + ICO.edit + '</button></div></div>';
        } else if (it.kind === 'fuel') {
          const thumbs = [it.meter_photo_key, it.pump_photo_key, it.receipt_photo_key].filter(Boolean)
            .map((k) => '<img class="thumb" src="/api/media/' + encodeURIComponent(k) + '" data-preview="/api/media/' + encodeURIComponent(k) + '" />').join('');
          html += '<div class="list-row" style="align-items:flex-start"><div class="row-icon" style="color:var(--warning)">' + ICO.fuel + '</div>' +
            '<div class="row-main"><div class="row-title">Fuel ' + (it.is_full_tank ? '<span class="pill pill-primary">Full Tank</span>' : '') + '</div>' +
            '<div class="row-sub num">' + fmtL(it.qty_ml) + ' L × ' + fmtRs(it.rate_paise) + '/L · ODO ' + fmtKm(it.odo_m) + ' km</div>' +
            (it.pump_name ? '<div class="row-sub">' + esc(it.pump_name) + (it.place ? ' · ' + esc(it.place) : '') + '</div>' : '') +
            (thumbs ? '<div class="thumbs">' + thumbs + '</div>' : '') + '</div>' +
            '<div class="row-right"><div class="row-val">' + fmtRsShort(it.amount_paise) + '</div></div></div>';
        } else {
          html += '<div class="list-row"><div class="row-icon" style="color:var(--error)">' + ICO.wrench + '</div>' +
            '<div class="row-main"><div class="row-title">Maintenance' + (it.vendor_name ? ' · ' + esc(it.vendor_name) : '') + '</div>' +
            '<div class="row-sub">' + (it.odo_m ? fmtKm(it.odo_m) + ' km · ' : '') + (it.bill_number ? 'Bill #' + esc(it.bill_number) : 'Parts / Service') + '</div></div>' +
            '<div class="row-right"><div class="row-val">' + fmtRsShort(it.total_paise) + '</div></div></div>';
        }
      }
      html += '</div>';
    }
    return html;
  }

  // ---- EXPENSE TAB (Expenses) ----
  function renderExpenseTab() {
    let html = '<div class="seg">' +
      '<button class="' + (state.expenseSub === 'fuel' ? 'active' : '') + '" data-expsub="fuel">Fuel</button>' +
      '<button class="' + (state.expenseSub === 'maint' ? 'active' : '') + '" data-expsub="maint">Maintenance & Parts</button>' +
    '</div>';

    if (state.expenseSub === 'fuel') {
      const fd = state.fuelData || { fuel_logs: [], analytics: {} };
      const a = fd.analytics || {};
      html += '<button class="btn btn-primary btn-block" id="btn-exp-add-fuel">' + ICO.fuel + ' Add Fuel (Photos + Auto Amount)</button>';
      html += '<div class="stats-grid">' +
        '<div class="stat-box"><div class="stat-label">Measured Average</div><div class="stat-val">' + (a.measured_mileage_kmpl ? a.measured_mileage_kmpl.toFixed(1) + ' km/L' : '—') + '</div><div class="stat-sub">Full-to-full cycles: ' + ((a.cycles || []).length) + '</div></div>' +
        '<div class="stat-box"><div class="stat-label">Est. Fuel in Tank</div><div class="stat-val">' + (a.estimated_fuel_ml !== null && a.estimated_fuel_ml !== undefined ? fmtL(a.estimated_fuel_ml) + ' L' : '—') + '</div><div class="stat-sub">' + (a.estimated_range_km ? '~' + a.estimated_range_km + ' km range' : 'Set tank size') + '</div></div>' +
      '</div>';

      if (a.cycles && a.cycles.length > 0) {
        html += '<div class="card"><h3 class="card-title" style="margin-bottom:8px">Full-to-Full Mileage Cycles</h3>' +
          '<table class="rep-table"><thead><tr><th>Period</th><th class="num">km</th><th class="num">L</th><th class="num">km/L</th></tr></thead><tbody>' +
          a.cycles.map((c) => '<tr><td>' + fmtDate(c.start_date) + ' → ' + fmtDate(c.end_date) + '</td><td class="num">' + fmtKm(c.distance_m) + '</td><td class="num">' + fmtL(c.fuel_ml) + '</td><td class="num"><strong>' + c.mileage_kmpl.toFixed(1) + '</strong></td></tr>').join('') +
          '</tbody></table></div>';
      }

      html += '<div class="list">' + (fd.fuel_logs.length === 0 ? '<div class="card empty"><h3>No fuel entries yet</h3><p>Log meter, pump, and optional slip photos.</p></div>' :
        fd.fuel_logs.map((f) => {
          const thumbs = [f.meter_photo_key, f.pump_photo_key, f.receipt_photo_key].filter(Boolean)
            .map((k) => '<img class="thumb" src="/api/media/' + encodeURIComponent(k) + '" data-preview="/api/media/' + encodeURIComponent(k) + '" />').join('');
          return '<div class="list-row" style="align-items:flex-start"><div class="row-icon" style="color:var(--warning)">' + ICO.fuel + '</div>' +
            '<div class="row-main"><div class="row-title">' + fmtDate(f.business_date) + ' ' + (f.is_full_tank ? '<span class="pill pill-primary">Full Tank</span>' : '') + '</div>' +
            '<div class="row-sub num">' + fmtL(f.qty_ml) + ' L × ' + fmtRs(f.rate_paise) + ' · ODO ' + fmtKm(f.odo_m) + ' km</div>' +
            (f.pump_name ? '<div class="row-sub">' + esc(f.pump_name) + '</div>' : '') +
            (thumbs ? '<div class="thumbs">' + thumbs + '</div>' : '') + '</div>' +
            '<div class="row-right"><div class="row-val">' + fmtRsShort(f.amount_paise) + '</div>' +
            '<button class="btn btn-danger btn-sm" style="margin-top:6px;min-height:30px;padding:2px 8px" data-del-fuel="' + f.id + '">' + ICO.trash + '</button></div></div>';
        }).join('')) + '</div>';
    } else {
      html += '<button class="btn btn-primary btn-block" id="btn-exp-add-maint">' + ICO.wrench + ' Add Part / Maintenance</button>';
      html += '<div class="list">' + (state.bills.length === 0 ? '<div class="card empty"><h3>No maintenance bills yet</h3><p>Add even a single part — item & vendor lists auto-build for next time!</p></div>' :
        state.bills.map((b) => {
          const itemLines = (b.items || []).map((it) => '<div class="row-sub">• ' + esc(it.item_name) + ' × ' + it.qty + ' = ' + fmtRsShort(it.line_total_paise) + '</div>').join('');
          return '<div class="list-row" style="align-items:flex-start"><div class="row-icon">' + ICO.wrench + '</div>' +
            '<div class="row-main"><div class="row-title">' + esc(b.vendor_name || 'Maintenance') + (b.is_service ? ' <span class="pill pill-success">Service</span>' : '') + '</div>' +
            '<div class="row-sub">' + fmtDate(b.business_date) + (b.odo_m ? ' · ' + fmtKm(b.odo_m) + ' km' : '') + '</div>' +
            itemLines + (b.labour_paise > 0 ? '<div class="row-sub">Labour: ' + fmtRsShort(b.labour_paise) + '</div>' : '') +
            (b.bill_photo_key ? '<div class="thumbs"><img class="thumb" src="/api/media/' + encodeURIComponent(b.bill_photo_key) + '" data-preview="/api/media/' + encodeURIComponent(b.bill_photo_key) + '" /></div>' : '') +
            '</div>' +
            '<div class="row-right"><div class="row-val">' + fmtRsShort(b.total_paise) + '</div>' +
            '<button class="btn btn-danger btn-sm" style="margin-top:6px;min-height:30px;padding:2px 8px" data-del-bill="' + b.id + '">' + ICO.trash + '</button></div></div>';
        }).join('')) + '</div>';
    }
    return html;
  }

  // ---- REPORT TAB (Reports) ----
  function renderReportTab() {
    const rep = state.report;
    let html = '<div class="seg no-print">' +
      '<button class="' + (state.reportPeriod === 'daily' ? 'active' : '') + '" data-repper="daily">Daily</button>' +
      '<button class="' + (state.reportPeriod === 'monthly' ? 'active' : '') + '" data-repper="monthly">Monthly</button>' +
      '<button class="' + (state.reportPeriod === 'range' ? 'active' : '') + '" data-repper="range">Range</button>' +
    '</div>';

    if (state.reportPeriod === 'daily') {
      html += '<div class="card card-tight no-print"><input type="date" class="input" id="rep-date" value="' + esc(state.reportDate) + '" /></div>';
    } else if (state.reportPeriod === 'monthly') {
      html += '<div class="card card-tight no-print"><input type="month" class="input" id="rep-month" value="' + esc(state.reportMonth) + '" /></div>';
    } else {
      html += '<div class="card card-tight no-print"><div class="form-row">' +
        '<input type="date" class="input" id="rep-from" value="' + esc(state.reportFrom) + '" />' +
        '<input type="date" class="input" id="rep-to" value="' + esc(state.reportTo) + '" />' +
      '</div></div>';
    }

    if (!rep) return html + '<div class="card empty">Loading report...</div>';
    const s = rep.summary;
    const bikeName = (state.dashboard && state.dashboard.selected_bike) ? state.dashboard.selected_bike.name : '';

    html += '<div class="print-only" style="margin-bottom:12px"><h2>My Bike Report — ' + esc(bikeName) + '</h2><p>' + fmtDate(rep.from) + ' to ' + fmtDate(rep.to) + '</p></div>';

    html += '<div class="btn-row no-print">' +
      '<button class="btn btn-primary btn-sm" id="btn-export-xlsx">' + ICO.dl + ' Export Excel</button>' +
      '<button class="btn btn-outline btn-sm" id="btn-print-rep">' + ICO.print + ' Print / PDF</button>' +
    '</div>';

    html += '<div class="stats-grid">' +
      '<div class="stat-box"><div class="stat-label">Total Distance</div><div class="stat-val">' + fmtKm(s.total_distance_m) + ' km</div><div class="stat-sub">' + s.total_rides + ' rides</div></div>' +
      '<div class="stat-box"><div class="stat-label">Cost per km</div><div class="stat-val">' + (s.cost_per_km_rs !== null ? '₹' + s.cost_per_km_rs.toFixed(2) : 'N/A') + '</div><div class="stat-sub">Total ' + fmtRsShort(s.total_spend_paise) + '</div></div>' +
      '<div class="stat-box"><div class="stat-label">Fuel Spend</div><div class="stat-val">' + fmtRsShort(s.total_fuel_paise) + '</div><div class="stat-sub">' + fmtL(s.total_fuel_ml) + ' L purchased</div></div>' +
      '<div class="stat-box"><div class="stat-label">Maint. & Docs</div><div class="stat-val">' + fmtRsShort(s.total_maint_paise + s.total_doc_paise) + '</div><div class="stat-sub">' + (s.unrecorded_gap_m > 0 ? 'Unrecorded gap: ' + fmtKm(s.unrecorded_gap_m) + ' km' : 'Continuous log') + '</div></div>' +
    '</div>';

    html += '<div class="card"><h3 class="card-title" style="margin-bottom:8px">Daily Breakdown (Where & How Far)</h3>' +
      (rep.daily.length === 0 ? '<div class="card-sub">No data for this period.</div>' :
      '<table class="rep-table"><thead><tr><th>Date</th><th>Places</th><th class="num">km</th><th class="num">Spend</th></tr></thead><tbody>' +
      rep.daily.map((r) => {
        const uniq = [];
        for (const p of r.places) if (p && uniq[uniq.length - 1] !== p) uniq.push(p);
        return '<tr><td>' + fmtDate(r.date) + '</td><td>' + esc(uniq.join(' → ') || '—') + '</td><td class="num">' + fmtKm(r.distance_m) + '</td><td class="num">' + fmtRsShort(r.fuel_paise + r.maint_paise) + '</td></tr>';
      }).join('') + '</tbody></table>') + '</div>';
    return html;
  }

  // ---- MORE TAB (More) ----
  function renderMoreTab() {
    if (state.moreSection === 'bikes') return renderBikesSection();
    if (state.moreSection === 'documents') return renderDocsSection();
    if (state.moreSection === 'services') return renderServicesSection();
    if (state.moreSection === 'masters') return renderMastersSection();
    if (state.moreSection === 'settings') return renderSettingsSection();

    const ai = (state.dashboard && state.dashboard.ai) || {};
    const docAlerts = state.documents.filter((d) => d.is_current && d.computed && ['overdue','due','urgent','soon'].includes(d.computed.status)).length;
    const svcAlerts = state.services.filter((s) => s.computed && ['overdue','due','soon'].includes(s.computed.status)).length;

    return '<div class="list">' +
      '<div class="list-row clickable" data-more="bikes"><div class="row-icon">' + ICO.bike + '</div><div class="row-main"><div class="row-title">My Bikes (Asset Master)</div><div class="row-sub">Add bikes, tank size, expected mileage</div></div>' + ICO.chev + '</div>' +
      '<div class="list-row clickable" data-more="documents"><div class="row-icon">' + ICO.doc + '</div><div class="row-main"><div class="row-title">Documents (RC, PUC, Insurance)</div><div class="row-sub">Auto-fetch expiry dates & renewal alerts</div></div>' + (docAlerts ? '<span class="pill pill-error">' + docAlerts + '</span>' : '') + ICO.chev + '</div>' +
      '<div class="list-row clickable" data-more="services"><div class="row-icon">' + ICO.wrench + '</div><div class="row-main"><div class="row-title">Service Schedule & Alerts</div><div class="row-sub">Reminders by date and/or odometer km</div></div>' + (svcAlerts ? '<span class="pill pill-warning">' + svcAlerts + '</span>' : '') + ICO.chev + '</div>' +
      '<div class="list-row clickable" data-more="masters"><div class="row-icon">' + ICO.plus + '</div><div class="row-main"><div class="row-title">Parts & Vendors Master</div><div class="row-sub">Auto-built lists (' + state.items.length + ' items · ' + state.vendors.length + ' vendors)</div></div>' + ICO.chev + '</div>' +
      '<div class="list-row clickable" data-more="settings"><div class="row-icon">' + ICO.gear + '</div><div class="row-main"><div class="row-title">Settings, AI & Backup</div><div class="row-sub">Theme, Claude AI (' + (ai.claude_configured ? 'Connected' : 'Not set') + '), JSON backup, PIN</div></div>' + ICO.chev + '</div>' +
    '</div>';
  }

  function backMoreBtn(title) {
    return '<div style="display:flex;align-items:center;gap:8px;margin-bottom:4px">' +
      '<button class="btn btn-outline btn-sm" id="btn-more-back">← Back</button>' +
      '<strong style="font-size:16px">' + esc(title) + '</strong></div>';
  }

  function renderBikesSection() {
    const bikes = (state.dashboard && state.dashboard.bikes) || [];
    return backMoreBtn('My Bikes (Asset Master)') +
      '<button class="btn btn-primary btn-block" id="btn-sec-add-bike">' + ICO.plus + ' Add New Bike</button>' +
      '<div class="list">' + bikes.map((b) =>
        '<div class="list-row"><div class="row-icon">' + ICO.bike + '</div>' +
          '<div class="row-main"><div class="row-title">' + esc(b.name) + (b.id === state.selectedBikeId ? ' <span class="pill pill-primary">Active</span>' : '') + '</div>' +
          '<div class="row-sub">' + esc(b.reg_number || 'No plate') + (b.tank_capacity_ml ? ' · Tank ' + (b.tank_capacity_ml/1000).toFixed(1) + ' L' : '') + (b.expected_mileage_kmpl ? ' · Est ' + b.expected_mileage_kmpl + ' km/L' : '') + '</div></div>' +
          '<button class="btn btn-outline btn-sm" data-edit-bike="' + b.id + '">' + ICO.edit + '</button></div>'
      ).join('') + '</div>';
  }

  function renderDocsSection() {
    const current = state.documents.filter((d) => d.is_current);
    const old = state.documents.filter((d) => !d.is_current);
    const statusPill = (c) => {
      if (!c) return '';
      if (c.status === 'overdue') return '<span class="pill pill-error">' + esc(c.label) + '</span>';
      if (c.status === 'due' || c.status === 'urgent') return '<span class="pill pill-warning">' + esc(c.label) + '</span>';
      if (c.status === 'soon' || c.status === 'check_date') return '<span class="pill pill-primary">' + esc(c.label) + '</span>';
      return '<span class="pill pill-success">' + esc(c.label) + '</span>';
    };
    return backMoreBtn('Government Documents') +
      '<button class="btn btn-primary btn-block" id="btn-add-doc">' + ICO.cam + ' Add Document (Auto Expiry)</button>' +
      '<div class="list">' + (current.length === 0 ? '<div class="card empty"><h3>No documents uploaded</h3><p>Add RC, PUC, Insurance or License — expiry dates are auto-fetched with AI OCR!</p></div>' :
        current.map((d) => {
          const rev = !!state.revealedDocs[d.id];
          return '<div class="list-row" style="align-items:flex-start"><div class="row-icon">' + ICO.doc + '</div>' +
            '<div class="row-main"><div class="row-title">' + esc(d.title) + ' <span class="pill pill-neutral">' + esc(d.doc_type) + '</span></div>' +
            '<div class="row-sub">' + statusPill(d.computed) + (d.expiry_date ? ' · Exp ' + fmtDate(d.expiry_date) : '') + '</div>' +
            (d.doc_number ? '<div class="row-sub" style="cursor:pointer" data-reveal-doc="' + d.id + '">No.: ' + esc(rev ? d.doc_number : maskDoc(d.doc_number)) + (rev ? '' : ' (tap to show)') + '</div>' : '') +
            (d.file_key ? '<div class="thumbs"><button class="btn btn-outline btn-sm" style="min-height:30px" data-preview="/api/media/' + encodeURIComponent(d.file_key) + '">View Copy</button></div>' : '') +
            '</div>' +
            '<div class="row-right" style="display:flex;flex-direction:column;gap:4px">' +
              '<button class="btn btn-soft btn-sm" style="min-height:32px" data-renew-doc="' + d.id + '">Renew</button>' +
              '<button class="btn btn-danger btn-sm" style="min-height:30px" data-del-doc="' + d.id + '">' + ICO.trash + '</button>' +
            '</div></div>';
        }).join('')) + '</div>' +
      (old.length ? '<div class="card"><h3 class="card-title">Renewal History</h3><div class="list" style="margin-top:8px">' +
        old.map((d) => '<div class="row-sub">• ' + esc(d.title) + ' (' + esc(d.doc_type) + ') — Expired ' + fmtDate(d.expiry_date) + '</div>').join('') + '</div></div>' : '');
  }

  function renderServicesSection() {
    const pill = (c) => {
      if (!c) return '';
      if (c.status === 'overdue') return '<span class="pill pill-error">' + esc(c.label) + '</span>';
      if (c.status === 'due' || c.status === 'soon') return '<span class="pill pill-warning">' + esc(c.label) + '</span>';
      if (c.status === 'completed') return '<span class="pill pill-success">Done</span>';
      return '<span class="pill pill-neutral">' + esc(c.label) + '</span>';
    };
    return backMoreBtn('Service Schedule & Alerts') +
      '<button class="btn btn-primary btn-block" id="btn-add-svc">' + ICO.plus + ' Add Service Reminder</button>' +
      '<div class="list">' + (state.services.length === 0 ? '<div class="card empty"><h3>No service schedule yet</h3><p>Add your first service date or km from the owner manual.</p></div>' :
        state.services.map((s) =>
          '<div class="list-row" style="align-items:flex-start"><div class="row-icon">' + ICO.wrench + '</div>' +
            '<div class="row-main"><div class="row-title">' + esc(s.title) + '</div>' +
            '<div class="row-sub">' + pill(s.computed) + '</div>' +
            '<div class="row-sub">' + (s.due_date ? 'Due: ' + fmtDate(s.due_date) : '') + (s.due_odo_m ? ' · Target: ' + fmtKm(s.due_odo_m) + ' km' : '') + '</div></div>' +
            (s.status !== 'completed' ? '<div class="row-right" style="display:flex;flex-direction:column;gap:4px">' +
              '<button class="btn btn-success btn-sm" style="min-height:32px" data-done-svc="' + s.id + '">' + ICO.check + '</button>' +
              '<button class="btn btn-outline btn-sm" style="min-height:30px" data-snooze-svc="' + s.id + '">+3d</button>' +
            '</div>' : '') +
          '</div>'
        ).join('')) + '</div>';
  }

  function renderMastersSection() {
    return backMoreBtn('Parts & Vendors (Auto-Built)') +
      '<div class="card"><h3 class="card-title" style="margin-bottom:8px">Parts & Items (' + state.items.length + ')</h3>' +
      (state.items.length === 0 ? '<div class="card-sub">Items automatically appear here as you log maintenance.</div>' :
      '<div class="list">' + state.items.map((it) =>
        '<div class="list-row" style="padding:8px 10px"><div class="row-main"><div class="row-title">' + esc(it.name) + '</div><div class="row-sub">Used ' + it.use_count + '×</div></div>' +
        '<div class="row-right">' + (it.last_rate_paise ? fmtRsShort(it.last_rate_paise) : '—') + '</div></div>'
      ).join('') + '</div>') + '</div>' +
      '<div class="card"><h3 class="card-title" style="margin-bottom:8px">Vendors & Fuel Pumps (' + state.vendors.length + ')</h3>' +
      (state.vendors.length === 0 ? '<div class="card-sub">Garages and pumps automatically appear here as you log expenses.</div>' :
      '<div class="list">' + state.vendors.map((v) =>
        '<div class="list-row" style="padding:8px 10px"><div class="row-main"><div class="row-title">' + esc(v.name) + ' <span class="pill pill-neutral">' + esc(v.vendor_type === 'pump' ? 'Pump' : 'Garage') + '</span></div>' +
        '<div class="row-sub">' + v.use_count + ' entries' + (v.place ? ' · ' + esc(v.place) : '') + '</div></div></div>'
      ).join('') + '</div>') + '</div>';
  }

  function renderSettingsSection() {
    const ai = (state.dashboard && state.dashboard.ai) || {};
    return backMoreBtn('Settings, AI & Backup') +
      '<div class="card"><h3 class="card-title" style="margin-bottom:8px">' + ICO.sun + ' Appearance</h3>' +
        '<div class="seg">' +
          '<button class="' + (state.theme === 'system' ? 'active' : '') + '" data-theme-set="system">Auto</button>' +
          '<button class="' + (state.theme === 'light' ? 'active' : '') + '" data-theme-set="light">Light</button>' +
          '<button class="' + (state.theme === 'dark' ? 'active' : '') + '" data-theme-set="dark">Dark</button>' +
        '</div>' +
      '</div>' +
      '<div class="card"><h3 class="card-title" style="margin-bottom:6px">Claude AI (OCR & Voice Parsing)</h3>' +
        '<div class="card-sub">' + (ai.claude_configured
          ? '✅ <strong>Claude API is connected.</strong> Usage today: ' + (ai.used || 0) + ' / ' + (ai.limit || 50)
          : '⚠️ Claude API key is not set yet. Add <code>ANTHROPIC_API_KEY</code> as a secret on Worker <code>bike-api</code> to enable auto OCR for meter/pump/slip/RC/PUC photos. Manual entry & smart voice parsing work right now.') + '</div>' +
      '</div>' +
      '<div class="card"><h3 class="card-title" style="margin-bottom:8px">Data & Security</h3>' +
        '<div class="list">' +
          '<a class="btn btn-soft btn-block" href="/api/backup/export" download>' + ICO.dl + ' Download Full JSON Backup</a>' +
          '<button class="btn btn-outline btn-block" id="btn-change-pin">Change PIN</button>' +
          '<button class="btn btn-danger btn-block" id="btn-logout">Log Out</button>' +
        '</div>' +
      '</div>';
  }

  // ---- Modals ----
  function openBikePickerModal() {
    const bikes = (state.dashboard && state.dashboard.bikes) || [];
    const body = '<div class="list">' + bikes.map((b) =>
      '<div class="list-row clickable" data-pick-bike="' + b.id + '"><div class="row-icon">' + ICO.bike + '</div>' +
        '<div class="row-main"><div class="row-title">' + esc(b.name) + '</div><div class="row-sub">' + esc(b.reg_number || 'No plate') + (b.tank_capacity_ml ? ' · Tank ' + (b.tank_capacity_ml/1000).toFixed(1) + ' L' : '') + '</div></div>' +
        (b.id === state.selectedBikeId ? '<span class="pill pill-primary">Active</span>' : '') +
      '</div>'
    ).join('') + '</div>';
    openModal('Garage · Select Bike', body, '<button class="btn btn-primary btn-block" id="mp-add-bike">' + ICO.plus + ' Add New Bike</button>');
    document.querySelectorAll('[data-pick-bike]').forEach((el) => {
      el.onclick = async () => {
        state.selectedBikeId = el.getAttribute('data-pick-bike');
        localStorage.setItem('majhi_bike_id', state.selectedBikeId);
        closeModal();
        await refreshCurrentTab();
      };
    });
    document.getElementById('mp-add-bike').onclick = () => openBikeFormModal(null);
  }

  function openBikeFormModal(existing) {
    const isEdit = !!existing;
    const body =
      '<div class="field"><label>Bike Name / Nickname *</label><input class="input" id="bk-name" placeholder="e.g. Honda SP 125" value="' + esc(existing ? existing.name : '') + '" /></div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Registration No. (optional)</label><input class="input" id="bk-reg" placeholder="MH05 XX 1234" value="' + esc(existing ? (existing.reg_number || '') : '') + '" /></div>' +
        '<div class="field"><label>Tank Size (Litres) *</label><input class="input num" type="number" step="0.1" id="bk-tank" placeholder="11.0" value="' + (existing && existing.tank_capacity_ml ? (existing.tank_capacity_ml/1000) : '') + '" /></div>' +
      '</div>' +
      (!isEdit ? '<div class="form-row">' +
        '<div class="field"><label>Opening Odometer (km) *</label><input class="input num" type="number" step="0.1" id="bk-odo" placeholder="8.0" value="0" /></div>' +
        '<div class="field"><label>Current Fuel Est. (L)</label><input class="input num" type="number" step="0.1" id="bk-initfuel" placeholder="Optional" /></div>' +
      '</div>' : '') +
      '<div class="form-row">' +
        '<div class="field"><label>Expected Mileage (km/L)</label><input class="input num" type="number" step="0.5" id="bk-exp" placeholder="e.g. 55" value="' + (existing && existing.expected_mileage_kmpl ? existing.expected_mileage_kmpl : '') + '" /></div>' +
        '<div class="field"><label>Purchase Date</label><input class="input" type="date" id="bk-date" value="' + esc(existing && existing.purchase_date ? existing.purchase_date : todayLocal()) + '" /></div>' +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Brand / Make</label><input class="input" id="bk-brand" placeholder="Honda / Hero / TVS" value="' + esc(existing ? (existing.brand || '') : '') + '" /></div>' +
        '<div class="field"><label>Showroom</label><input class="input" id="bk-showroom" value="' + esc(existing ? (existing.showroom || '') : '') + '" /></div>' +
      '</div>' +
      (!isEdit ? '<div class="form-row">' +
        '<div class="field"><label>First Service Date</label><input class="input" type="date" id="bk-svcd" /></div>' +
        '<div class="field"><label>First Service km</label><input class="input num" type="number" id="bk-svckm" placeholder="e.g. 750" /></div>' +
      '</div>' : '');

    openModal(isEdit ? 'Edit Bike Details' : 'Add New Bike', body,
      '<button class="btn btn-primary btn-block" id="bk-save">' + (isEdit ? 'Save Changes' : 'Save Bike') + '</button>');
    document.getElementById('bk-save').onclick = async () => {
      const btn = document.getElementById('bk-save');
      const name = document.getElementById('bk-name').value.trim();
      if (!name) { toast('Enter a bike name'); return; }
      btn.disabled = true;
      const payload = {
        name: name,
        reg_number: document.getElementById('bk-reg').value.trim(),
        tank_capacity_l: document.getElementById('bk-tank').value,
        expected_mileage_kmpl: document.getElementById('bk-exp').value,
        purchase_date: document.getElementById('bk-date').value,
        brand: document.getElementById('bk-brand').value.trim(),
        showroom: document.getElementById('bk-showroom').value.trim(),
      };
      if (!isEdit) {
        payload.initial_odo_km = document.getElementById('bk-odo').value || 0;
        payload.initial_fuel_l = document.getElementById('bk-initfuel').value;
        payload.first_service_date = document.getElementById('bk-svcd').value;
        payload.first_service_km = document.getElementById('bk-svckm').value;
      }
      const r = await api(isEdit ? ('/api/bikes/' + existing.id) : '/api/bikes', {
        method: isEdit ? 'PUT' : 'POST',
        headers: { 'X-Idempotency-Key': idemKey() },
        body: payload
      });
      if (r.ok) {
        if (!isEdit && r.data.id) { state.selectedBikeId = r.data.id; localStorage.setItem('majhi_bike_id', state.selectedBikeId); }
        closeModal();
        toast(isEdit ? 'Bike updated!' : 'Bike added!');
        await refreshCurrentTab();
      } else { btn.disabled = false; toast(r.data.error || 'Error saving bike'); }
    };
  }

  // ---- Start / Rollover / Close Ride Modal ----
  function openRideModal(action, prefill) {
    const d = state.dashboard || {};
    const bike = d.selected_bike;
    if (!bike) { openBikeFormModal(null); return; }
    const pf = prefill || {};
    const isClose = action === 'close';
    let photoKey = null, ocrRaw = null;

    const latestKm = (d.latest_odo_m / 1000).toFixed(1);
    const body =
      '<div class="photo-slot" id="rd-photo-slot" style="min-height:110px;margin-bottom:12px">' +
        ICO.cam + '<span>Capture Meter Photo (Auto OCR)</span>' +
        '<input type="file" accept="image/*" capture="environment" id="rd-file" hidden />' +
      '</div>' +
      '<div id="rd-ocr-msg"></div>' +
      '<div class="field"><label>Odometer (km) * <span style="font-weight:400">(Last: ' + latestKm + ' km)</span></label>' +
        '<input class="input big-num" type="number" inputmode="decimal" step="0.1" id="rd-odo" placeholder="' + latestKm + '" value="' + esc(pf.odo_km != null ? pf.odo_km : '') + '" /></div>' +
      '<div class="field"><label>' + (isClose ? 'End Location (optional)' : 'Start Location / Destination (optional)') + '</label>' +
        '<input class="input" id="rd-place" placeholder="e.g. Home, Office, Kalyan" value="' + esc(pf.place || '') + '" /></div>' +
      '<div class="field"><label>Note (optional)</label><input class="input" id="rd-note" value="' + esc(pf.note || '') + '" /></div>';

    openModal(isClose ? 'End Ride' : 'Start Ride', body,
      '<button class="btn btn-primary btn-block" id="rd-save">' + (isClose ? 'Confirm & End Ride' : 'Confirm & Start Ride') + '</button>');

    const slot = document.getElementById('rd-photo-slot');
    const fileInput = document.getElementById('rd-file');
    slot.onclick = () => fileInput.click();
    fileInput.onchange = async () => {
      const f = fileInput.files[0]; if (!f) return;
      document.getElementById('rd-ocr-msg').innerHTML = '<div class="ocr-box">Uploading photo & reading meter...</div>';
      try {
        const comp = await compressImageFile(f);
        slot.classList.add('has-img');
        slot.innerHTML = '<img src="' + comp.dataUrl + '" /><span class="slot-tag">Meter Photo</span><input type="file" accept="image/*" capture="environment" id="rd-file" hidden />';
        photoKey = await uploadMediaData(comp.dataUrl, comp.mime, 'meter');
        const ocr = await runOcr(comp.dataUrl, comp.mime, 'meter');
        if (ocr.ok && ocr.data && ocr.data.data) {
          const od = ocr.data.data;
          ocrRaw = od.raw_text || String(od.odo_km || '');
          if (od.odo_km !== null && od.odo_km !== undefined) {
            document.getElementById('rd-odo').value = od.odo_km;
          }
          document.getElementById('rd-ocr-msg').innerHTML = '<div class="ocr-box">' +
            (od.confidence === 'high' ? '✅ ' : '⚠️ ') + 'Detected reading: <strong>' + (od.odo_km ?? 'Not found') + ' km</strong> — please verify before saving.</div>';
        } else {
          document.getElementById('rd-ocr-msg').innerHTML = '<div class="ocr-box">ℹ️ Photo saved. ' + esc((ocr.data && ocr.data.error) || 'Enter reading manually.') + '</div>';
        }
      } catch (e) {
        document.getElementById('rd-ocr-msg').innerHTML = '<div class="ocr-box">⚠️ ' + esc(e.message) + '</div>';
      }
    };

    const submitRide = async (mode) => {
      const btn = document.getElementById('rd-save');
      const odoKm = document.getElementById('rd-odo').value;
      if (!odoKm) { toast('Enter odometer reading'); return; }
      btn.disabled = true;
      const payload = {
        bike_id: bike.id,
        odo_km: odoKm,
        place: document.getElementById('rd-place').value.trim(),
        note: document.getElementById('rd-note').value.trim(),
        photo_key: photoKey,
        ocr_raw_value: ocrRaw,
        source: ocrRaw ? 'ocr' : 'manual',
      };
      if (isClose) {
        const r = await api('/api/rides/' + d.open_ride.id + '/close', {
          method: 'POST', headers: { 'X-Idempotency-Key': idemKey() }, body: payload
        });
        if (r.ok) { closeModal(); toast('Ride ended! ' + fmtKm(r.data.distance_m) + ' km saved.'); await refreshCurrentTab(); }
        else { btn.disabled = false; toast(r.data.error || 'Error'); }
      } else {
        payload.mode = mode || 'auto';
        const r = await api('/api/rides/start', {
          method: 'POST', headers: { 'X-Idempotency-Key': idemKey() }, body: payload
        });
        if (r.status === 409 && r.data.needs_rollover_confirm) {
          openRolloverConfirmModal(r.data, payload);
        } else if (r.ok) {
          closeModal();
          toast(r.data.mode === 'rollover' ? 'Previous ride closed & new ride started!' : (r.data.mode === 'keep_open' ? 'Existing ride kept active!' : 'Ride started!'));
          await refreshCurrentTab();
        } else { btn.disabled = false; toast(r.data.error || 'Error'); }
      }
    };
    document.getElementById('rd-save').onclick = () => submitRide('auto');
  }

  // ---- Rollover Confirmation (Auto-close yesterday, open today) ----
  function openRolloverConfirmModal(info, payload) {
    const or = info.open_ride;
    const body =
      '<div class="alert-item alert-warning" style="margin-bottom:12px">' + ICO.warn +
        '<div class="alert-body"><div class="alert-title">Previous ride is still open</div>' +
        '<div class="alert-sub">' + fmtDate(or.business_date) + ' · Started at ' + fmtKm(or.start_odo_m) + ' km</div></div></div>' +
      '<div class="card card-tight" style="margin-bottom:12px">' +
        '<div style="display:flex;justify-content:space-between;margin-bottom:6px"><span>Shared Reading</span><strong class="num">' + fmtKm(info.proposed_odo_m) + ' km</strong></div>' +
        '<div style="display:flex;justify-content:space-between;margin-bottom:6px"><span>Assigned to ' + fmtDate(or.business_date) + '</span><strong class="num">' + fmtKm(info.prev_distance_m) + ' km</strong></div>' +
        '<div style="display:flex;justify-content:space-between"><span>New start on ' + fmtDate(info.proposed_date) + '</span><strong class="num">' + fmtKm(info.proposed_odo_m) + ' km</strong></div>' +
      '</div>' +
      '<div class="card-sub">No distance is double-counted. The previous ride is marked auto-closed with no exact end time.</div>';
    openModal('Close Previous & Start New?', body,
      '<div style="display:flex;flex-direction:column;gap:8px">' +
        '<button class="btn btn-primary btn-block" id="ro-yes">Close Previous & Start New Ride</button>' +
        '<button class="btn btn-outline btn-block" id="ro-keep">Same Ride Still Going (Overnight)</button>' +
      '</div>');
    document.getElementById('ro-yes').onclick = async () => {
      const r = await api('/api/rides/start', { method: 'POST', headers: { 'X-Idempotency-Key': idemKey() }, body: Object.assign({}, payload, { mode: 'rollover' }) });
      if (r.ok) { closeModal(); toast('Previous closed & new ride started!'); await refreshCurrentTab(); }
      else toast(r.data.error || 'Error');
    };
    document.getElementById('ro-keep').onclick = async () => {
      const r = await api('/api/rides/start', { method: 'POST', headers: { 'X-Idempotency-Key': idemKey() }, body: Object.assign({}, payload, { mode: 'keep_open' }) });
      if (r.ok) { closeModal(); toast('Kept same ride active!'); await refreshCurrentTab(); }
      else toast(r.data.error || 'Error');
    };
  }

  function openAddStopModal() {
    const open = state.dashboard && state.dashboard.open_ride;
    if (!open) return;
    openModal('Add Stop',
      '<div class="field"><label>Place Name *</label><input class="input" id="st-name" placeholder="e.g. Market, Station, Client Office" /></div>' +
      '<div class="field"><label>Note (optional)</label><input class="input" id="st-note" /></div>',
      '<button class="btn btn-primary btn-block" id="st-save">Save Stop</button>');
    document.getElementById('st-save').onclick = async () => {
      const name = document.getElementById('st-name').value.trim();
      if (!name) { toast('Enter place name'); return; }
      const r = await api('/api/rides/' + open.id + '/stop', { method: 'POST', body: { name: name, note: document.getElementById('st-note').value.trim() } });
      if (r.ok) { closeModal(); toast('Stop added!'); await refreshCurrentTab(); }
      else toast(r.data.error || 'Error');
    };
  }

  // ---- Fuel Refuel Modal (3 Photo Slots + Auto Qty*Rate) ----
  async function openFuelModal(prefill) {
    const d = state.dashboard || {};
    const bike = d.selected_bike;
    if (!bike) { openBikeFormModal(null); return; }
    const pf = prefill || {};
    const vr = await api('/api/vendors?type=pump');
    const pumps = (vr.ok && vr.data.vendors) || [];
    const photos = { meter: null, pump: null, receipt: null };
    const latestKm = (d.latest_odo_m / 1000).toFixed(1);

    const body =
      '<div class="photo-slots">' +
        '<div class="photo-slot" id="fl-slot-meter">' + ICO.cam + '<span>Meter Photo</span><input type="file" accept="image/*" capture="environment" id="fl-file-meter" hidden /></div>' +
        '<div class="photo-slot" id="fl-slot-pump">' + ICO.cam + '<span>Pump Photo</span><input type="file" accept="image/*" capture="environment" id="fl-file-pump" hidden /></div>' +
        '<div class="photo-slot" id="fl-slot-receipt">' + ICO.cam + '<span>Slip (optional)</span><input type="file" accept="image/*" capture="environment" id="fl-file-receipt" hidden /></div>' +
      '</div>' +
      '<div id="fl-ocr-msg"></div>' +
      '<div class="field"><label>Odometer Reading (km) *</label><input class="input big-num" type="number" inputmode="decimal" step="0.1" id="fl-odo" value="' + esc(pf.odo_km != null ? pf.odo_km : latestKm) + '" /></div>' +
      '<div class="form-row-3">' +
        '<div class="field"><label>Qty (L) *</label><input class="input num" type="number" inputmode="decimal" step="0.01" id="fl-qty" placeholder="2.50" value="' + esc(pf.qty_l != null ? pf.qty_l : '') + '" /></div>' +
        '<div class="field"><label>Rate (₹/L) *</label><input class="input num" type="number" inputmode="decimal" step="0.01" id="fl-rate" placeholder="105.40" value="' + esc(pf.rate != null ? pf.rate : '') + '" /></div>' +
        '<div class="field"><label>Amount (₹)</label><input class="input num" type="number" inputmode="decimal" step="0.01" id="fl-amt" placeholder="Auto" value="' + esc(pf.amount != null ? pf.amount : '') + '" /></div>' +
      '</div>' +
      '<label class="check-row"><input type="checkbox" id="fl-full" ' + (pf.is_full_tank ? 'checked' : '') + ' /><span><strong>Full Tank</strong><br/><span class="card-sub">Used for accurate full-to-full mileage & live tank fuel</span></span></label>' +
      '<div class="field"><label>Petrol Pump Name</label><input class="input" id="fl-pump" placeholder="e.g. HP / IndianOil / BPCL" value="' + esc(pf.place || '') + '" />' +
        (pumps.length ? '<div class="chips">' + pumps.slice(0, 5).map((p) => '<span class="chip" data-pick-pump="' + esc(p.name) + '">' + esc(p.name) + '</span>').join('') + '</div>' : '') +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Date</label><input class="input" type="date" id="fl-date" value="' + todayLocal() + '" /></div>' +
        '<div class="field"><label>Payment</label><select class="select" id="fl-pay"><option>UPI</option><option>Cash</option><option>Card</option></select></div>' +
      '</div>';

    openModal('Add Fuel', body, '<button class="btn btn-primary btn-block" id="fl-save">Confirm & Save Fuel</button>');

    const recalc = () => {
      const q = Number(document.getElementById('fl-qty').value);
      const r = Number(document.getElementById('fl-rate').value);
      if (q > 0 && r > 0) document.getElementById('fl-amt').value = (Math.round(q * r * 100) / 100).toFixed(2);
    };
    document.getElementById('fl-qty').oninput = recalc;
    document.getElementById('fl-rate').oninput = recalc;
    document.querySelectorAll('[data-pick-pump]').forEach((el) => { el.onclick = () => { document.getElementById('fl-pump').value = el.getAttribute('data-pick-pump'); }; });

    const wireSlot = (slotName, task, label) => {
      const slot = document.getElementById('fl-slot-' + slotName);
      const inp = document.getElementById('fl-file-' + slotName);
      slot.onclick = () => inp.click();
      inp.onchange = async () => {
        const f = inp.files[0]; if (!f) return;
        document.getElementById('fl-ocr-msg').innerHTML = '<div class="ocr-box">Uploading ' + label + '...</div>';
        try {
          const comp = await compressImageFile(f);
          slot.classList.add('has-img');
          slot.innerHTML = '<img src="' + comp.dataUrl + '" /><span class="slot-tag">' + label + '</span>';
          photos[slotName] = await uploadMediaData(comp.dataUrl, comp.mime, slotName);
          const ocr = await runOcr(comp.dataUrl, comp.mime, task);
          if (ocr.ok && ocr.data && ocr.data.data) {
            const od = ocr.data.data;
            if (task === 'meter' && od.odo_km != null) document.getElementById('fl-odo').value = od.odo_km;
            if ((task === 'pump' || task === 'receipt') && od.qty_l != null) document.getElementById('fl-qty').value = od.qty_l;
            if ((task === 'pump' || task === 'receipt') && od.rate != null) document.getElementById('fl-rate').value = od.rate;
            if ((task === 'pump' || task === 'receipt') && od.amount != null) document.getElementById('fl-amt').value = od.amount;
            if (task === 'receipt' && od.vendor_name) document.getElementById('fl-pump').value = od.vendor_name;
            document.getElementById('fl-ocr-msg').innerHTML = '<div class="ocr-box">✅ ' + label + ' scanned! Please verify values.</div>';
          } else {
            document.getElementById('fl-ocr-msg').innerHTML = '<div class="ocr-box">ℹ️ ' + label + ' saved. Enter values manually.</div>';
          }
        } catch (e) { document.getElementById('fl-ocr-msg').innerHTML = '<div class="ocr-box">⚠️ ' + esc(e.message) + '</div>'; }
      };
    };
    wireSlot('meter', 'meter', 'Meter');
    wireSlot('pump', 'pump', 'Pump');
    wireSlot('receipt', 'receipt', 'Slip');

    document.getElementById('fl-save').onclick = async () => {
      const btn = document.getElementById('fl-save');
      btn.disabled = true;
      const r = await api('/api/fuel', {
        method: 'POST', headers: { 'X-Idempotency-Key': idemKey() },
        body: {
          bike_id: bike.id,
          odo_km: document.getElementById('fl-odo').value,
          qty_l: document.getElementById('fl-qty').value,
          rate: document.getElementById('fl-rate').value,
          amount: document.getElementById('fl-amt').value,
          is_full_tank: document.getElementById('fl-full').checked,
          pump_name: document.getElementById('fl-pump').value.trim(),
          business_date: document.getElementById('fl-date').value,
          payment_mode: document.getElementById('fl-pay').value,
          meter_photo_key: photos.meter,
          pump_photo_key: photos.pump,
          receipt_photo_key: photos.receipt,
        }
      });
      if (r.ok) { closeModal(); toast(r.data.ride_kept_open ? 'Fuel saved! Active ride continues.' : 'Fuel entry saved!'); await refreshCurrentTab(); }
      else { btn.disabled = false; toast(r.data.error || 'Error saving fuel'); }
    };
  }

  // ---- Maintenance & Parts Modal (Auto Item & Vendor List!) ----
  async function openMaintModal(prefill) {
    const d = state.dashboard || {};
    const bike = d.selected_bike;
    if (!bike) { openBikeFormModal(null); return; }
    const pf = prefill || {};
    const [vr, ir, sr] = await Promise.all([api('/api/vendors'), api('/api/items'), api('/api/services?bike_id=' + encodeURIComponent(bike.id))]);
    const vendors = (vr.ok && vr.data.vendors) || [];
    const itemsMaster = (ir.ok && ir.data.items) || [];
    const activeSvcs = ((sr.ok && sr.data.services) || []).filter((s) => s.status !== 'completed');
    let lines = [{ item_name: pf.item_name || '', qty: 1, unit_rate: pf.amount || '', brand: '', warranty_months: '' }];
    let billPhotoKey = null;

    const renderLines = () => {
      let html = '';
      lines.forEach((ln, idx) => {
        html += '<div class="bill-line">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px"><strong style="font-size:12.5px">Part / Item #' + (idx+1) + '</strong>' +
          (lines.length > 1 ? '<button class="btn btn-danger btn-sm" style="min-height:28px;padding:2px 8px" data-rm-line="' + idx + '">' + ICO.trash + '</button>' : '') + '</div>' +
          '<input class="input" data-ln-name="' + idx + '" placeholder="e.g. Engine Oil, Headlight Bulb, Brake Pad" value="' + esc(ln.item_name) + '" style="margin-bottom:6px" />' +
          (itemsMaster.length ? '<div class="chips" style="margin-bottom:6px">' + itemsMaster.slice(0, 6).map((m) => '<span class="chip" data-pick-item="' + idx + '" data-iname="' + esc(m.name) + '" data-irate="' + (m.last_rate_paise ? (m.last_rate_paise/100) : '') + '">' + esc(m.name) + (m.last_rate_paise ? ' ₹' + (m.last_rate_paise/100) : '') + '</span>').join('') + '</div>' : '') +
          '<div class="form-row-3">' +
            '<input class="input num" type="number" step="0.5" data-ln-qty="' + idx + '" placeholder="Qty" value="' + esc(ln.qty) + '" />' +
            '<input class="input num" type="number" step="0.01" data-ln-rate="' + idx + '" placeholder="Rate (₹)" value="' + esc(ln.unit_rate) + '" />' +
            '<input class="input num" type="number" data-ln-war="' + idx + '" placeholder="Warranty (mo)" value="' + esc(ln.warranty_months) + '" />' +
          '</div></div>';
      });
      document.getElementById('mt-lines').innerHTML = html;
      document.querySelectorAll('[data-rm-line]').forEach((el) => { el.onclick = () => { lines.splice(Number(el.getAttribute('data-rm-line')), 1); renderLines(); updateTotal(); }; });
      document.querySelectorAll('[data-ln-name]').forEach((el) => { el.oninput = () => { lines[Number(el.getAttribute('data-ln-name'))].item_name = el.value; }; });
      document.querySelectorAll('[data-ln-qty]').forEach((el) => { el.oninput = () => { lines[Number(el.getAttribute('data-ln-qty'))].qty = el.value; updateTotal(); }; });
      document.querySelectorAll('[data-ln-rate]').forEach((el) => { el.oninput = () => { lines[Number(el.getAttribute('data-ln-rate'))].unit_rate = el.value; updateTotal(); }; });
      document.querySelectorAll('[data-ln-war]').forEach((el) => { el.oninput = () => { lines[Number(el.getAttribute('data-ln-war'))].warranty_months = el.value; }; });
      document.querySelectorAll('[data-pick-item]').forEach((el) => {
        el.onclick = () => {
          const i = Number(el.getAttribute('data-pick-item'));
          lines[i].item_name = el.getAttribute('data-iname');
          const r = el.getAttribute('data-irate');
          if (r) lines[i].unit_rate = r;
          renderLines(); updateTotal();
        };
      });
    };

    const updateTotal = () => {
      const pSum = lines.reduce((s, l) => s + (Number(l.qty)||0) * (Number(l.unit_rate)||0), 0);
      const lab = Number(document.getElementById('mt-labour').value) || 0;
      const disc = Number(document.getElementById('mt-disc').value) || 0;
      const tot = Math.max(0, pSum + lab - disc);
      document.getElementById('mt-tot-label').textContent = '₹' + tot.toFixed(2);
    };

    const body =
      '<div class="field"><label>Garage / Vendor Name</label><input class="input" id="mt-vendor" placeholder="e.g. Shree Auto Garage" value="' + esc(pf.vendor_name || '') + '" />' +
        (vendors.length ? '<div class="chips">' + vendors.slice(0, 6).map((v) => '<span class="chip" data-pick-vnd="' + esc(v.name) + '">' + esc(v.name) + '</span>').join('') + '</div>' : '') +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Date</label><input class="input" type="date" id="mt-date" value="' + todayLocal() + '" /></div>' +
        '<div class="field"><label>Odometer (km)</label><input class="input num" type="number" step="0.1" id="mt-odo" value="' + (d.latest_odo_m / 1000).toFixed(1) + '" /></div>' +
      '</div>' +
      '<div id="mt-lines"></div>' +
      '<button class="btn btn-outline btn-sm btn-block" style="margin-bottom:12px" id="mt-add-line">' + ICO.plus + ' Add Another Part</button>' +
      '<div class="form-row">' +
        '<div class="field"><label>Labour (₹)</label><input class="input num" type="number" step="0.01" id="mt-labour" value="0" /></div>' +
        '<div class="field"><label>Discount (₹)</label><input class="input num" type="number" step="0.01" id="mt-disc" value="0" /></div>' +
      '</div>' +
      (activeSvcs.length ? '<div class="field"><label>Mark Scheduled Service Complete? (optional)</label><select class="select" id="mt-svc"><option value="">Parts / repair only</option>' +
        activeSvcs.map((s) => '<option value="' + s.id + '">' + esc(s.title) + '</option>').join('') + '</select></div>' : '') +
      '<div class="photo-slot" id="mt-bill-slot" style="min-height:70px;margin-bottom:12px">' + ICO.cam + '<span>Attach Bill Photo / PDF (optional)</span><input type="file" accept="image/*,application/pdf" id="mt-bill-file" hidden /></div>' +
      '<div style="display:flex;justify-content:space-between;font-size:17px;font-weight:700"><span>Total Bill</span><span class="num" id="mt-tot-label">₹0.00</span></div>';

    openModal('Add Part / Maintenance', body, '<button class="btn btn-primary btn-block" id="mt-save">Save Bill</button>');
    renderLines(); updateTotal();
    document.getElementById('mt-add-line').onclick = () => { lines.push({ item_name: '', qty: 1, unit_rate: '', brand: '', warranty_months: '' }); renderLines(); };
    document.getElementById('mt-labour').oninput = updateTotal;
    document.getElementById('mt-disc').oninput = updateTotal;
    document.querySelectorAll('[data-pick-vnd]').forEach((el) => { el.onclick = () => { document.getElementById('mt-vendor').value = el.getAttribute('data-pick-vnd'); }; });
    const bslot = document.getElementById('mt-bill-slot');
    const bfile = document.getElementById('mt-bill-file');
    bslot.onclick = () => bfile.click();
    bfile.onchange = async () => {
      const f = bfile.files[0]; if (!f) return;
      const comp = await compressImageFile(f);
      billPhotoKey = await uploadMediaData(comp.dataUrl, comp.mime, 'bill');
      bslot.classList.add('has-img');
      bslot.innerHTML = comp.mime === 'application/pdf' ? '<span>✅ PDF attached</span>' : '<img src="' + comp.dataUrl + '" /><span class="slot-tag">Bill Photo</span>';
    };
    document.getElementById('mt-save').onclick = async () => {
      const btn = document.getElementById('mt-save');
      btn.disabled = true;
      const svcId = document.getElementById('mt-svc') ? document.getElementById('mt-svc').value : '';
      const r = await api('/api/maintenance', {
        method: 'POST', headers: { 'X-Idempotency-Key': idemKey() },
        body: {
          bike_id: bike.id,
          vendor_name: document.getElementById('mt-vendor').value.trim(),
          business_date: document.getElementById('mt-date').value,
          odo_km: document.getElementById('mt-odo').value,
          labour: document.getElementById('mt-labour').value,
          discount: document.getElementById('mt-disc').value,
          bill_photo_key: billPhotoKey,
          is_service: !!svcId,
          service_schedule_id: svcId || null,
          items: lines,
        }
      });
      if (r.ok) { closeModal(); toast('Bill saved! Item & vendor lists updated.'); await refreshCurrentTab(); }
      else { btn.disabled = false; toast(r.data.error || 'Error saving bill'); }
    };
  }

  // ---- Government Document Modal (Auto-Fetch Expiry!) ----
  function openDocModal(renewFrom) {
    const bike = state.dashboard && state.dashboard.selected_bike;
    if (!bike) return;
    let fileKey = null, fileMime = null;
    const body =
      '<div class="photo-slot" id="dc-slot" style="min-height:110px;margin-bottom:12px">' +
        ICO.cam + '<span>Upload RC / PUC / Insurance Photo or PDF</span>' +
        '<input type="file" accept="image/*,application/pdf" id="dc-file" hidden />' +
      '</div>' +
      '<div id="dc-ocr-msg"></div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Type</label><select class="select" id="dc-type">' +
          '<option value="RC">RC Book</option><option value="PUC">PUC</option><option value="INSURANCE">Insurance</option>' +
          '<option value="LICENSE">License</option><option value="INVOICE">Purchase Invoice</option><option value="WARRANTY">Warranty</option><option value="OTHER">Other</option>' +
        '</select></div>' +
        '<div class="field"><label>Cost (₹)</label><input class="input num" type="number" id="dc-cost" value="0" /></div>' +
      '</div>' +
      '<div class="field"><label>Document Title *</label><input class="input" id="dc-title" value="' + esc(renewFrom ? renewFrom.title : '') + '" placeholder="e.g. PUC Certificate" /></div>' +
      '<div class="field"><label>Document Number (masked by default)</label><input class="input" id="dc-num" value="' + esc(renewFrom ? (renewFrom.doc_number || '') : '') + '" /></div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Issue Date</label><input class="input" type="date" id="dc-issue" value="' + todayLocal() + '" /></div>' +
        '<div class="field"><label>Expiry Date</label><input class="input" type="date" id="dc-expiry" /></div>' +
      '</div>' +
      '<div class="field"><label>Expiry Status</label><select class="select" id="dc-expstat"><option value="known">Known expiry date</option><option value="check_date">Verify date manually</option><option value="not_applicable">Not applicable (e.g. invoice)</option></select></div>';

    openModal(renewFrom ? 'Renew Document' : 'Add Document', body, '<button class="btn btn-primary btn-block" id="dc-save">Save Document</button>');
    if (renewFrom) document.getElementById('dc-type').value = renewFrom.doc_type;

    const slot = document.getElementById('dc-slot');
    const file = document.getElementById('dc-file');
    slot.onclick = () => file.click();
    file.onchange = async () => {
      const f = file.files[0]; if (!f) return;
      document.getElementById('dc-ocr-msg').innerHTML = '<div class="ocr-box">Uploading & scanning expiry date...</div>';
      try {
        const comp = await compressImageFile(f);
        fileMime = comp.mime;
        fileKey = await uploadMediaData(comp.dataUrl, comp.mime, 'doc');
        slot.classList.add('has-img');
        slot.innerHTML = comp.mime === 'application/pdf' ? '<span>✅ PDF attached</span>' : '<img src="' + comp.dataUrl + '" /><span class="slot-tag">Document</span>';
        const ocr = await runOcr(comp.dataUrl, comp.mime, 'document');
        if (ocr.ok && ocr.data && ocr.data.data) {
          const od = ocr.data.data;
          if (od.doc_type) document.getElementById('dc-type').value = od.doc_type;
          if (od.title) document.getElementById('dc-title').value = od.title;
          if (od.doc_number) document.getElementById('dc-num').value = od.doc_number;
          if (od.issue_date) document.getElementById('dc-issue').value = od.issue_date;
          if (od.expiry_date) document.getElementById('dc-expiry').value = od.expiry_date;
          if (od.cost) document.getElementById('dc-cost').value = od.cost;
          document.getElementById('dc-ocr-msg').innerHTML = '<div class="ocr-box">✅ Auto-fetched details! Please verify the expiry date.</div>';
        } else {
          document.getElementById('dc-ocr-msg').innerHTML = '<div class="ocr-box">ℹ️ File saved. ' + esc((ocr.data && ocr.data.error) || 'Enter expiry date manually.') + '</div>';
        }
      } catch (e) { document.getElementById('dc-ocr-msg').innerHTML = '<div class="ocr-box">⚠️ ' + esc(e.message) + '</div>'; }
    };

    document.getElementById('dc-save').onclick = async () => {
      const btn = document.getElementById('dc-save');
      btn.disabled = true;
      const r = await api('/api/documents', {
        method: 'POST',
        body: {
          bike_id: bike.id,
          doc_type: document.getElementById('dc-type').value,
          title: document.getElementById('dc-title').value.trim() || document.getElementById('dc-type').value,
          doc_number: document.getElementById('dc-num').value.trim(),
          issue_date: document.getElementById('dc-issue').value || null,
          expiry_date: document.getElementById('dc-expiry').value || null,
          expiry_status: document.getElementById('dc-expstat').value,
          cost: document.getElementById('dc-cost').value,
          file_key: fileKey,
          file_mime: fileMime,
          renew_from_id: renewFrom ? renewFrom.id : null,
        }
      });
      if (r.ok) { closeModal(); toast('Document saved!'); await refreshCurrentTab(); }
      else { btn.disabled = false; toast(r.data.error || 'Error'); }
    };
  }

  // ---- Service Schedule Modal ----
  function openSvcModal() {
    const bike = state.dashboard && state.dashboard.selected_bike;
    if (!bike) return;
    const body =
      '<div class="field"><label>Service Name *</label><input class="input" id="sv-title" placeholder="e.g. First Service / Oil Change" /></div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Due Date</label><input class="input" type="date" id="sv-date" /></div>' +
        '<div class="field"><label>Due Odometer (km)</label><input class="input num" type="number" id="sv-km" placeholder="e.g. 1000" /></div>' +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Repeat Every (days)</label><input class="input num" type="number" id="sv-idays" placeholder="e.g. 90" /></div>' +
        '<div class="field"><label>Repeat Every (km)</label><input class="input num" type="number" id="sv-ikm" placeholder="e.g. 3000" /></div>' +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Alert Days Before</label><input class="input num" type="number" id="sv-wd" value="7" /></div>' +
        '<div class="field"><label>Alert km Before</label><input class="input num" type="number" id="sv-wk" value="100" /></div>' +
      '</div>';
    openModal('New Service Reminder', body, '<button class="btn btn-primary btn-block" id="sv-save">Save Reminder</button>');
    document.getElementById('sv-save').onclick = async () => {
      const title = document.getElementById('sv-title').value.trim();
      if (!title) { toast('Enter service name'); return; }
      const r = await api('/api/services', {
        method: 'POST',
        body: {
          bike_id: bike.id, title: title,
          due_date: document.getElementById('sv-date').value || null,
          due_odo_km: document.getElementById('sv-km').value || null,
          interval_days: document.getElementById('sv-idays').value || null,
          interval_km: document.getElementById('sv-ikm').value || null,
          warn_days_before: document.getElementById('sv-wd').value || 7,
          warn_km_before: document.getElementById('sv-wk').value || 100,
        }
      });
      if (r.ok) { closeModal(); toast('Service reminder added!'); await refreshCurrentTab(); }
      else toast(r.data.error || 'Error');
    };
  }

  // ---- Alerts Modal ----
  function openAlertsModal() {
    const alerts = (state.dashboard && state.dashboard.alerts) || [];
    const body = alerts.length === 0
      ? '<div class="empty"><h3>All clear!</h3><p>No upcoming or overdue alerts right now.</p></div>'
      : '<div class="list">' + alerts.map((a) =>
          '<div class="alert-item alert-' + a.severity + '" data-al-go="' + esc(a.section || a.tab) + '" data-al-bike="' + esc(a.bike_id) + '">' +
            ICO.warn +
            '<div class="alert-body"><div class="alert-title">' + esc(a.title) + ' · <small>' + esc(a.bike_name) + '</small></div>' +
            '<div class="alert-sub">' + esc(a.subtitle) + '</div></div>' +
          '</div>'
        ).join('') + '</div>';
    openModal('Alerts (' + alerts.length + ')', body, '');
    document.querySelectorAll('[data-al-go]').forEach((el) => {
      el.onclick = async () => {
        state.selectedBikeId = el.getAttribute('data-al-bike');
        const dest = el.getAttribute('data-al-go');
        closeModal();
        if (dest === 'documents' || dest === 'services') { state.tab = 'more'; state.moreSection = dest; }
        else state.tab = 'home';
        await refreshCurrentTab();
      };
    });
  }

  // ---- Ride Correction Modal ----
  function openEditRideModal(ride) {
    const isRoll = ride.close_method === 'rollover';
    const body =
      '<div class="form-row">' +
        '<div class="field"><label>Start (km)</label><input class="input num" type="number" step="0.1" id="er-start" value="' + (ride.start_odo_m/1000) + '" /></div>' +
        '<div class="field"><label>End (km)</label><input class="input num" type="number" step="0.1" id="er-end" value="' + (ride.end_odo_m !== null ? (ride.end_odo_m/1000) : '') + '" /></div>' +
      '</div>' +
      '<div class="form-row">' +
        '<div class="field"><label>Start Place</label><input class="input" id="er-sp" value="' + esc(ride.start_place || '') + '" /></div>' +
        '<div class="field"><label>End Place</label><input class="input" id="er-ep" value="' + esc(ride.end_place || '') + '" /></div>' +
      '</div>' +
      (isRoll ? '<div class="field"><label>Correction Mode</label><select class="select" id="er-mode"><option value="linked">Update both linked rides (shared reading was wrong)</option><option value="single">Update only this ride (leaves a gap)</option></select></div>' : '') +
      '<div class="field"><label>Reason</label><input class="input" id="er-reason" placeholder="e.g. Meter typo fix" /></div>';
    openModal('Edit Ride', body, '<button class="btn btn-primary btn-block" id="er-save">Save Correction</button>');
    document.getElementById('er-save').onclick = async () => {
      const r = await api('/api/rides/' + ride.id + '/correct', {
        method: 'PUT',
        body: {
          start_odo_km: document.getElementById('er-start').value,
          end_odo_km: document.getElementById('er-end').value !== '' ? document.getElementById('er-end').value : undefined,
          start_place: document.getElementById('er-sp').value.trim(),
          end_place: document.getElementById('er-ep').value.trim(),
          correction_mode: document.getElementById('er-mode') ? document.getElementById('er-mode').value : 'single',
          reason: document.getElementById('er-reason').value.trim() || 'Manual edit',
        }
      });
      if (r.ok) { closeModal(); toast('Ride updated!'); await refreshCurrentTab(); }
      else toast(r.data.error || 'Error');
    };
  }

  // ---- Voice Typing (supports English / Marathi / Hindi speech!) ----
  function startVoiceInput() {
    const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) {
      openVoiceTextFallback();
      return;
    }
    const rec = new SR();
    rec.lang = 'en-IN';
    rec.interimResults = false;
    rec.maxAlternatives = 1;
    state.listening = true;
    render();
    toast('Listening... speak now (e.g. "2.5 L petrol at 105.40")', 3500);
    rec.onresult = async (ev) => {
      state.listening = false; render();
      const transcript = ev.results[0][0].transcript;
      await handleVoiceTranscript(transcript);
    };
    rec.onerror = () => { state.listening = false; render(); toast('Could not hear clearly. Try typing instead.'); };
    rec.onend = () => { state.listening = false; render(); };
    rec.start();
  }

  function openVoiceTextFallback() {
    openModal('Voice / Quick Entry',
      '<div class="field"><label>Speak or type what you want to log</label>' +
      '<textarea class="textarea" id="vt-txt" placeholder="e.g. Filled 2.5 L petrol at HP pump Kalyan rate 105.40"></textarea></div>',
      '<button class="btn btn-primary btn-block" id="vt-go">Parse & Open Form</button>');
    document.getElementById('vt-go').onclick = async () => {
      const t = document.getElementById('vt-txt').value.trim();
      if (!t) return;
      await handleVoiceTranscript(t);
    };
  }

  async function handleVoiceTranscript(transcript) {
    toast('Parsing: ' + transcript, 2000);
    const r = await api('/api/ai/parse-voice', { method: 'POST', body: { transcript: transcript } });
    if (!r.ok) { toast(r.data.error || 'Error'); return; }
    const p = r.data.data || {};
    if (p.intent === 'refuel') openFuelModal(p);
    else if (p.intent === 'maintenance') openMaintModal(p);
    else if (p.intent === 'ride_close' && state.dashboard && state.dashboard.open_ride) openRideModal('close', p);
    else openRideModal('start', p);
  }

  // ---- Excel (.xlsx) Export ----
  function exportReportExcel() {
    const rep = state.report;
    if (!rep) return;
    const bikeName = (state.dashboard && state.dashboard.selected_bike) ? state.dashboard.selected_bike.name : 'Bike';
    if (window.XLSX) {
      const wb = XLSX.utils.book_new();
      const s = rep.summary;
      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet([
        { Field: 'Bike', Value: bikeName },
        { Field: 'Period', Value: rep.from + ' to ' + rep.to },
        { Field: 'Total Rides', Value: s.total_rides },
        { Field: 'Total Distance (km)', Value: Number((s.total_distance_m / 1000).toFixed(1)) },
        { Field: 'Unrecorded Gap (km)', Value: Number((s.unrecorded_gap_m / 1000).toFixed(1)) },
        { Field: 'Total Fuel (L)', Value: Number((s.total_fuel_ml / 1000).toFixed(2)) },
        { Field: 'Fuel Spend (INR)', Value: Number((s.total_fuel_paise / 100).toFixed(2)) },
        { Field: 'Maintenance Spend (INR)', Value: Number((s.total_maint_paise / 100).toFixed(2)) },
        { Field: 'Total Spend (INR)', Value: Number((s.total_spend_paise / 100).toFixed(2)) },
        { Field: 'Cost per km (INR)', Value: s.cost_per_km_rs ?? '' },
      ]), 'Summary');

      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rep.daily.map((d) => ({
        Date: d.date, Rides: d.rides, Distance_km: Number((d.distance_m / 1000).toFixed(1)),
        Places: d.places.join(' -> '), Fuel_L: Number((d.fuel_ml / 1000).toFixed(2)),
        Fuel_INR: Number((d.fuel_paise / 100).toFixed(2)), Maint_INR: Number((d.maint_paise / 100).toFixed(2)),
      }))), 'Daily');

      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rep.rides.map((r) => ({
        Date: r.business_date, Start_km: r.start_odo_m / 1000, End_km: r.end_odo_m !== null ? r.end_odo_m / 1000 : '',
        Distance_km: r.distance_m !== null ? r.distance_m / 1000 : '', Start_Place: r.start_place || '',
        End_Place: r.end_place || '', Status: r.status, Close_Method: r.close_method || '',
      }))), 'Rides');

      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rep.fuel_logs.map((f) => ({
        Date: f.business_date, Odo_km: f.odo_m / 1000, Qty_L: f.qty_ml / 1000,
        Rate_INR: f.rate_paise / 100, Amount_INR: f.amount_paise / 100, Full_Tank: f.is_full_tank ? 'Yes' : 'No', Pump: f.pump_name || '',
      }))), 'Fuel');

      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rep.maintenance_items.map((m) => ({
        Date: m.business_date, Part: m.item_name, Qty: m.qty,
        Rate_INR: m.unit_rate_paise / 100, Total_INR: m.line_total_paise / 100, Warranty_End: m.warranty_end_date || '',
      }))), 'Parts');

      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rep.documents.map((d) => ({
        Type: d.doc_type, Title: d.title, Expiry: d.expiry_date || '', Status: d.computed ? d.computed.label : '',
      }))), 'Documents');

      XLSX.writeFile(wb, 'my-bike-report-' + rep.from + '-to-' + rep.to + '.xlsx');
      toast('Excel file downloaded!');
    } else {
      let csv = '\uFEFFDate,Rides,Distance_km,Places,Fuel_L,Fuel_INR,Maint_INR\n';
      for (const d of rep.daily) csv += [d.date, d.rides, (d.distance_m/1000).toFixed(1), '"' + d.places.join(' -> ') + '"', (d.fuel_ml/1000).toFixed(2), (d.fuel_paise/100).toFixed(2), (d.maint_paise/100).toFixed(2)].join(',') + '\n';
      const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
      const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'my-bike-' + rep.from + '.csv'; a.click();
      toast('CSV downloaded!');
    }
  }

  // ---- Main Render & Event Wiring ----
  function render() {
    if (!state.auth.checked) return;
    if (!state.auth.authenticated) { renderPinScreen(); return; }

    let content = '';
    if (state.tab === 'home') content = renderHomeTab();
    else if (state.tab === 'history') content = renderHistoryTab();
    else if (state.tab === 'expense') content = renderExpenseTab();
    else if (state.tab === 'report') content = renderReportTab();
    else if (state.tab === 'more') content = renderMoreTab();

    document.getElementById('app').innerHTML = renderTopBar() + '<main class="content">' + content + '</main>' + renderBottomNav();

    const bp = document.getElementById('btn-bike-picker'); if (bp) bp.onclick = openBikePickerModal;
    const bv = document.getElementById('btn-voice'); if (bv) bv.onclick = startVoiceInput;
    const ba = document.getElementById('btn-alerts'); if (ba) ba.onclick = openAlertsModal;

    document.querySelectorAll('.nav-btn').forEach((btn) => {
      btn.onclick = async () => {
        state.tab = btn.getAttribute('data-tab');
        if (state.tab === 'more') state.moreSection = null;
        await refreshCurrentTab();
      };
    });

    document.querySelectorAll('[data-preview]').forEach((el) => {
      el.onclick = () => openImagePreview(el.getAttribute('data-preview'), 'Photo / Copy');
    });

    const b1 = document.getElementById('btn-add-first-bike'); if (b1) b1.onclick = () => openBikeFormModal(null);
    const bSr = document.getElementById('btn-start-ride'); if (bSr) bSr.onclick = () => openRideModal('start');
    const bCr = document.getElementById('btn-close-ride'); if (bCr) bCr.onclick = () => openRideModal('close');
    const bAf = document.getElementById('btn-add-fuel'); if (bAf) bAf.onclick = () => openFuelModal();
    const bSt = document.getElementById('btn-add-stop'); if (bSt) bSt.onclick = openAddStopModal;
    const bGm = document.getElementById('btn-go-maint'); if (bGm) bGm.onclick = () => openMaintModal();
    document.querySelectorAll('[data-alert-nav]').forEach((el) => {
      el.onclick = async () => {
        const dest = el.getAttribute('data-alert-nav');
        if (dest === 'documents' || dest === 'services') { state.tab = 'more'; state.moreSection = dest; await refreshCurrentTab(); }
        else openAlertsModal();
      };
    });

    const hm = document.getElementById('hist-month');
    if (hm) hm.onchange = async () => { state.historyMonth = hm.value; await loadHistory(); render(); };
    document.querySelectorAll('[data-edit-ride]').forEach((el) => {
      el.onclick = () => {
        const id = el.getAttribute('data-edit-ride');
        for (const g of state.history) for (const it of g.items) if (it.kind === 'ride' && it.id === id) { openEditRideModal(it); return; }
      };
    });

    document.querySelectorAll('[data-expsub]').forEach((el) => { el.onclick = () => { state.expenseSub = el.getAttribute('data-expsub'); render(); }; });
    const eaf = document.getElementById('btn-exp-add-fuel'); if (eaf) eaf.onclick = () => openFuelModal();
    const eam = document.getElementById('btn-exp-add-maint'); if (eam) eam.onclick = () => openMaintModal();
    document.querySelectorAll('[data-del-fuel]').forEach((el) => {
      el.onclick = async () => {
        if (!confirm('Delete this fuel entry?')) return;
        const r = await api('/api/fuel/' + el.getAttribute('data-del-fuel'), { method: 'DELETE' });
        if (r.ok) { toast('Deleted'); await refreshCurrentTab(); }
      };
    });
    document.querySelectorAll('[data-del-bill]').forEach((el) => {
      el.onclick = async () => {
        if (!confirm('Delete this maintenance bill?')) return;
        const r = await api('/api/maintenance/' + el.getAttribute('data-del-bill'), { method: 'DELETE' });
        if (r.ok) { toast('Bill deleted'); await refreshCurrentTab(); }
      };
    });

    document.querySelectorAll('[data-repper]').forEach((el) => {
      el.onclick = async () => { state.reportPeriod = el.getAttribute('data-repper'); await loadReport(); render(); };
    });
    const rd = document.getElementById('rep-date'); if (rd) rd.onchange = async () => { state.reportDate = rd.value; await loadReport(); render(); };
    const rm = document.getElementById('rep-month'); if (rm) rm.onchange = async () => { state.reportMonth = rm.value; await loadReport(); render(); };
    const rf = document.getElementById('rep-from'); if (rf) rf.onchange = async () => { state.reportFrom = rf.value; await loadReport(); render(); };
    const rt = document.getElementById('rep-to'); if (rt) rt.onchange = async () => { state.reportTo = rt.value; await loadReport(); render(); };
    const exBtn = document.getElementById('btn-export-xlsx'); if (exBtn) exBtn.onclick = exportReportExcel;
    const prBtn = document.getElementById('btn-print-rep'); if (prBtn) prBtn.onclick = () => window.print();

    document.querySelectorAll('[data-more]').forEach((el) => { el.onclick = async () => { state.moreSection = el.getAttribute('data-more'); await loadMoreData(); render(); }; });
    const mb = document.getElementById('btn-more-back'); if (mb) mb.onclick = () => { state.moreSection = null; render(); };
    const sb = document.getElementById('btn-sec-add-bike'); if (sb) sb.onclick = () => openBikeFormModal(null);
    document.querySelectorAll('[data-edit-bike]').forEach((el) => {
      el.onclick = () => {
        const b = (state.dashboard.bikes || []).find((x) => x.id === el.getAttribute('data-edit-bike'));
        if (b) openBikeFormModal(b);
      };
    });
    const ad = document.getElementById('btn-add-doc'); if (ad) ad.onclick = () => openDocModal(null);
    document.querySelectorAll('[data-reveal-doc]').forEach((el) => {
      el.onclick = () => { const id = el.getAttribute('data-reveal-doc'); state.revealedDocs[id] = !state.revealedDocs[id]; render(); };
    });
    document.querySelectorAll('[data-renew-doc]').forEach((el) => {
      el.onclick = () => {
        const doc = state.documents.find((x) => x.id === el.getAttribute('data-renew-doc'));
        if (doc) openDocModal(doc);
      };
    });
    document.querySelectorAll('[data-del-doc]').forEach((el) => {
      el.onclick = async () => {
        if (!confirm('Delete this document?')) return;
        const r = await api('/api/documents/' + el.getAttribute('data-del-doc'), { method: 'DELETE' });
        if (r.ok) { toast('Deleted'); await refreshCurrentTab(); }
      };
    });
    const asvc = document.getElementById('btn-add-svc'); if (asvc) asvc.onclick = openSvcModal;
    document.querySelectorAll('[data-done-svc]').forEach((el) => {
      el.onclick = async () => {
        const odo = (state.dashboard.latest_odo_m / 1000).toFixed(1);
        const r = await api('/api/services/' + el.getAttribute('data-done-svc') + '/complete', { method: 'POST', body: { completed_date: todayLocal(), completed_odo_km: odo } });
        if (r.ok) { toast('Service marked complete!'); await refreshCurrentTab(); }
      };
    });
    document.querySelectorAll('[data-snooze-svc]').forEach((el) => {
      el.onclick = async () => {
        const r = await api('/api/services/' + el.getAttribute('data-snooze-svc') + '/snooze', { method: 'POST', body: { days: 3 } });
        if (r.ok) { toast('Snoozed for 3 days'); await refreshCurrentTab(); }
      };
    });
    document.querySelectorAll('[data-theme-set]').forEach((el) => {
      el.onclick = () => { applyTheme(el.getAttribute('data-theme-set')); render(); };
    });
    const lo = document.getElementById('btn-logout'); if (lo) lo.onclick = async () => { await api('/api/auth/logout', { method: 'POST' }); state.auth.authenticated = false; render(); };
    const cp = document.getElementById('btn-change-pin'); if (cp) cp.onclick = () => {
      openModal('Change PIN',
        '<div class="field"><label>Current PIN</label><input class="input big-num" type="password" inputmode="numeric" id="cp-old" maxlength="8" /></div>' +
        '<div class="field"><label>New PIN (4–8 digits)</label><input class="input big-num" type="password" inputmode="numeric" id="cp-new" maxlength="8" /></div>',
        '<button class="btn btn-primary btn-block" id="cp-save">Update PIN</button>');
      document.getElementById('cp-save').onclick = async () => {
        const r = await api('/api/auth/change-pin', { method: 'POST', body: { old_pin: document.getElementById('cp-old').value, new_pin: document.getElementById('cp-new').value } });
        if (r.ok) { closeModal(); toast('PIN updated!'); } else toast(r.data.error || 'Error');
      };
    };
  }

  // ---- Boot ----
  async function boot() {
    const r = await api('/api/auth/status');
    state.auth.checked = true;
    if (r.ok) {
      state.auth.pin_set = !!r.data.pin_set;
      state.auth.authenticated = !!r.data.authenticated;
    }
    if (state.auth.authenticated) await refreshCurrentTab();
    else render();
  }
  boot();
})();
`;
