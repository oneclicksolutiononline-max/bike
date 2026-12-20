// माझी बाईक — Premium Design System CSS (Light & Dark, Marathi-first, Tabular Numerals)
export const STYLES_CSS = `
:root {
  --bg: #F5F7FA;
  --surface: #FFFFFF;
  --surface-2: #EEF2F7;
  --text: #132237;
  --muted: #485B70;
  --outline: #69798D;
  --sep: #DEE5ED;
  --primary: #1748C9;
  --primary-hover: #123AA6;
  --on-primary: #FFFFFF;
  --primary-soft: #EAF0FF;
  --success: #116343;
  --success-soft: #E3F6ED;
  --warning: #854500;
  --warning-soft: #FFF2E0;
  --error: #AF2636;
  --error-soft: #FDECEF;
  --shadow: 0 2px 10px rgba(19,34,55,0.06);
  --shadow-lg: 0 12px 32px rgba(19,34,55,0.16);
  --r-sm: 10px;
  --r-md: 14px;
  --r-lg: 20px;
  --font-ui: 'Inter', system-ui, -apple-system, sans-serif;
  --font-num: 'Inter', system-ui, sans-serif;
}

@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    --bg: #0D1421;
    --surface: #192436;
    --surface-2: #223047;
    --text: #F2F6FF;
    --muted: #BAC9DD;
    --outline: #5E738E;
    --sep: #2B3B52;
    --primary: #A9C4FF;
    --primary-hover: #C0D4FF;
    --on-primary: #102454;
    --primary-soft: #1E325C;
    --success: #85E0B8;
    --success-soft: #143628;
    --warning: #FFD08C;
    --warning-soft: #3B2810;
    --error: #FFB2B8;
    --error-soft: #411A20;
    --shadow: 0 2px 12px rgba(0,0,0,0.32);
    --shadow-lg: 0 12px 36px rgba(0,0,0,0.55);
  }
}

:root[data-theme="dark"] {
  --bg: #0D1421;
  --surface: #192436;
  --surface-2: #223047;
  --text: #F2F6FF;
  --muted: #BAC9DD;
  --outline: #5E738E;
  --sep: #2B3B52;
  --primary: #A9C4FF;
  --primary-hover: #C0D4FF;
  --on-primary: #102454;
  --primary-soft: #1E325C;
  --success: #85E0B8;
  --success-soft: #143628;
  --warning: #FFD08C;
  --warning-soft: #3B2810;
  --error: #FFB2B8;
  --error-soft: #411A20;
  --shadow: 0 2px 12px rgba(0,0,0,0.32);
  --shadow-lg: 0 12px 36px rgba(0,0,0,0.55);
}

* { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
html, body {
  margin: 0; padding: 0;
  background: var(--bg); color: var(--text);
  font-family: var(--font-ui);
  font-size: 15px; line-height: 1.5;
  overscroll-behavior-y: none;
}

.num { font-family: var(--font-num); font-variant-numeric: tabular-nums; }

.app-shell {
  max-width: 520px;
  min-height: 100dvh;
  margin: 0 auto;
  background: var(--bg);
  position: relative;
  display: flex;
  flex-direction: column;
}

.boot-screen {
  min-height: 100dvh;
  display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 12px;
}
.boot-title { font-size: 22px; font-weight: 700; }
.boot-sub { font-size: 14px; color: var(--muted); }

/* Top Bar */
.topbar {
  position: sticky; top: 0; z-index: 30;
  display: flex; align-items: center; justify-content: space-between; gap: 10px;
  padding: calc(10px + env(safe-area-inset-top)) 16px 10px;
  background: var(--surface);
  border-bottom: 1px solid var(--sep);
}
.bike-picker {
  display: flex; align-items: center; gap: 10px;
  background: transparent; border: none; color: var(--text);
  padding: 6px 10px 6px 4px; border-radius: var(--r-md);
  cursor: pointer; text-align: left; max-width: 72%;
}
.bike-picker:active { background: var(--surface-2); }
.bike-avatar {
  width: 38px; height: 38px; border-radius: 12px;
  background: var(--primary-soft); color: var(--primary);
  display: grid; place-items: center; flex-shrink: 0;
}
.bike-picker-name { font-size: 16px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 195px; }
.bike-picker-sub { font-size: 12px; color: var(--muted); display: flex; align-items: center; gap: 4px; }

.icon-btn {
  width: 44px; height: 44px; border-radius: 50%;
  border: none; background: var(--surface-2); color: var(--text);
  display: grid; place-items: center; cursor: pointer; position: relative; flex-shrink: 0;
}
.icon-btn:active { transform: scale(0.96); }
.badge-dot {
  position: absolute; top: 4px; right: 4px;
  min-width: 18px; height: 18px; padding: 0 5px;
  border-radius: 99px; background: var(--error); color: #fff;
  font-size: 11px; font-weight: 700; display: grid; place-items: center;
  font-family: var(--font-num);
}

.topbar-actions { display: flex; align-items: center; gap: 8px; }
.mic-fab { background: var(--primary-soft); color: var(--primary); }
.mic-fab.listening { background: var(--error); color: #fff; animation: pulse 1.2s infinite; }
@keyframes pulse { 0%,100% { box-shadow: 0 0 0 0 rgba(175,38,54,0.45); } 50% { box-shadow: 0 0 0 10px rgba(175,38,54,0); } }

/* Content area */
.content {
  flex: 1;
  padding: 14px 16px calc(92px + env(safe-area-inset-bottom));
  display: flex; flex-direction: column; gap: 14px;
}

/* Cards */
.card {
  background: var(--surface);
  border: 1px solid var(--sep);
  border-radius: var(--r-lg);
  padding: 16px;
  box-shadow: var(--shadow);
}
.card-tight { padding: 12px 14px; border-radius: var(--r-md); }
.card-head {
  display: flex; align-items: center; justify-content: space-between; gap: 8px;
  margin-bottom: 10px;
}
.card-title { font-size: 15px; font-weight: 700; margin: 0; }
.card-sub { font-size: 12.5px; color: var(--muted); }

/* Hero Meter Panel */
.meter-hero {
  background: linear-gradient(145deg, var(--surface) 0%, var(--primary-soft) 140%);
  border: 1px solid var(--sep);
  border-radius: var(--r-lg);
  padding: 18px 16px 16px;
  box-shadow: var(--shadow);
}
.meter-top-row { display: flex; justify-content: space-between; align-items: flex-start; gap: 8px; }
.meter-label { font-size: 12.5px; color: var(--muted); font-weight: 500; }
.meter-value {
  font-family: var(--font-num); font-variant-numeric: tabular-nums;
  font-size: 38px; font-weight: 800; line-height: 1.1; letter-spacing: -0.02em;
  margin: 4px 0;
}
.meter-unit { font-size: 16px; font-weight: 600; color: var(--muted); margin-left: 4px; }
.meter-meta { font-size: 12.5px; color: var(--muted); }

/* Status Pills */
.pill {
  display: inline-flex; align-items: center; gap: 5px;
  padding: 4px 10px; border-radius: 99px;
  font-size: 12px; font-weight: 600; white-space: nowrap;
}
.pill-success { background: var(--success-soft); color: var(--success); }
.pill-warning { background: var(--warning-soft); color: var(--warning); }
.pill-error { background: var(--error-soft); color: var(--error); }
.pill-primary { background: var(--primary-soft); color: var(--primary); }
.pill-neutral { background: var(--surface-2); color: var(--muted); }

/* Fuel Gauge */
.fuel-gauge-wrap { margin-top: 12px; }
.fuel-bar-track {
  position: relative; height: 12px; border-radius: 99px;
  background: var(--surface-2); overflow: hidden; border: 1px solid var(--sep);
}
.fuel-bar-fill {
  height: 100%; border-radius: 99px;
  background: linear-gradient(90deg, var(--primary), #3D73F5);
  transition: width 0.35s ease;
}
.fuel-bar-fill.low { background: linear-gradient(90deg, var(--error), #E04F5F); }
.fuel-bar-fill.mid { background: linear-gradient(90deg, var(--warning), #E08B20); }
.fuel-ticks {
  display: flex; justify-content: space-between; font-size: 11px; color: var(--muted); margin-top: 4px;
  font-family: var(--font-num);
}

/* Primary Buttons */
.btn-row { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.btn-row-3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 8px; }
.btn {
  display: inline-flex; align-items: center; justify-content: center; gap: 8px;
  min-height: 50px; padding: 10px 16px;
  border-radius: var(--r-md); border: none;
  font-family: var(--font-ui); font-size: 15.5px; font-weight: 600;
  cursor: pointer; transition: transform 0.08s ease, background 0.15s ease;
  text-decoration: none;
}
.btn:active { transform: scale(0.98); }
.btn:disabled { opacity: 0.55; cursor: not-allowed; }
.btn-primary { background: var(--primary); color: var(--on-primary); }
.btn-primary:hover { background: var(--primary-hover); }
.btn-soft { background: var(--primary-soft); color: var(--primary); }
.btn-outline { background: var(--surface); color: var(--text); border: 1.5px solid var(--sep); }
.btn-danger { background: var(--error-soft); color: var(--error); }
.btn-success { background: var(--success); color: #fff; }
.btn-sm { min-height: 38px; padding: 6px 12px; font-size: 13.5px; border-radius: var(--r-sm); }
.btn-block { width: 100%; }

/* Stats Grid */
.stats-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.stat-box {
  background: var(--surface); border: 1px solid var(--sep);
  border-radius: var(--r-md); padding: 12px 14px;
}
.stat-label { font-size: 12px; color: var(--muted); font-weight: 500; }
.stat-val { font-family: var(--font-num); font-variant-numeric: tabular-nums; font-size: 20px; font-weight: 700; margin-top: 2px; }
.stat-sub { font-size: 11.5px; color: var(--muted); margin-top: 2px; }

/* Alert Banner */
.alert-item {
  display: flex; align-items: flex-start; gap: 10px;
  padding: 12px; border-radius: var(--r-md);
  border: 1px solid transparent; cursor: pointer;
}
.alert-error { background: var(--error-soft); color: var(--error); border-color: rgba(175,38,54,0.2); }
.alert-warning { background: var(--warning-soft); color: var(--warning); border-color: rgba(133,69,0,0.2); }
.alert-info { background: var(--primary-soft); color: var(--primary); border-color: rgba(23,72,201,0.18); }
.alert-body { flex: 1; min-width: 0; }
.alert-title { font-size: 14px; font-weight: 700; }
.alert-sub { font-size: 12.5px; opacity: 0.9; margin-top: 1px; }

/* List Rows */
.list { display: flex; flex-direction: column; gap: 8px; }
.list-row {
  display: flex; align-items: center; gap: 12px;
  padding: 12px; background: var(--surface);
  border: 1px solid var(--sep); border-radius: var(--r-md);
}
.list-row.clickable { cursor: pointer; }
.list-row.clickable:active { background: var(--surface-2); }
.row-icon {
  width: 40px; height: 40px; border-radius: 12px;
  background: var(--surface-2); color: var(--primary);
  display: grid; place-items: center; flex-shrink: 0;
}
.row-main { flex: 1; min-width: 0; }
.row-title { font-size: 14.5px; font-weight: 600; }
.row-sub { font-size: 12.5px; color: var(--muted); margin-top: 2px; }
.row-right { text-align: right; flex-shrink: 0; }
.row-val { font-family: var(--font-num); font-weight: 700; font-size: 14.5px; }

/* Segmented Tabs */
.seg {
  display: flex; gap: 4px; padding: 4px;
  background: var(--surface-2); border-radius: var(--r-md);
}
.seg button {
  flex: 1; min-height: 38px; border: none; border-radius: 10px;
  background: transparent; color: var(--muted);
  font-family: var(--font-ui); font-size: 13.5px; font-weight: 600;
  cursor: pointer;
}
.seg button.active { background: var(--surface); color: var(--text); box-shadow: var(--shadow); }

/* Bottom Navigation */
.bottom-nav {
  position: fixed; bottom: 0; left: 50%; transform: translateX(-50%);
  width: 100%; max-width: 520px; z-index: 40;
  background: var(--surface);
  border-top: 1px solid var(--sep);
  padding: 6px 6px calc(6px + env(safe-area-inset-bottom));
  display: grid; grid-template-columns: repeat(5, 1fr);
}
.nav-btn {
  display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px;
  border: none; background: transparent; color: var(--muted);
  padding: 6px 2px; border-radius: 12px;
  font-family: var(--font-ui); font-size: 11.5px; font-weight: 600;
  cursor: pointer; min-height: 52px;
}
.nav-btn.active { color: var(--primary); }
.nav-btn.active svg { stroke-width: 2.4; }
.nav-btn .nav-pill {
  width: 44px; height: 26px; border-radius: 99px;
  display: grid; place-items: center;
}
.nav-btn.active .nav-pill { background: var(--primary-soft); }

/* Forms */
.field { display: flex; flex-direction: column; gap: 5px; margin-bottom: 12px; }
.field label { font-size: 13px; font-weight: 600; color: var(--muted); }
.input, .select, .textarea {
  width: 100%; min-height: 46px; padding: 10px 12px;
  border: 1.5px solid var(--sep); border-radius: var(--r-sm);
  background: var(--surface); color: var(--text);
  font-family: var(--font-ui); font-size: 15.5px;
  outline: none;
}
.input:focus, .select:focus, .textarea:focus { border-color: var(--primary); }
.input.big-num { font-family: var(--font-num); font-size: 26px; font-weight: 700; text-align: center; letter-spacing: 0.02em; }
.textarea { min-height: 70px; resize: vertical; }
.form-row { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.form-row-3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 8px; }
.check-row {
  display: flex; align-items: center; gap: 10px;
  padding: 12px; border: 1.5px solid var(--sep); border-radius: var(--r-sm);
  cursor: pointer; user-select: none; margin-bottom: 12px;
}
.check-row input { width: 20px; height: 20px; accent-color: var(--primary); }

/* Photo Slots */
.photo-slots { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; margin-bottom: 12px; }
.photo-slot {
  border: 1.5px dashed var(--outline); border-radius: var(--r-md);
  min-height: 92px; padding: 8px;
  display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px;
  text-align: center; font-size: 12px; color: var(--muted); font-weight: 600;
  cursor: pointer; position: relative; overflow: hidden; background: var(--surface-2);
}
.photo-slot.has-img { border-style: solid; border-color: var(--success); padding: 0; }
.photo-slot img { width: 100%; height: 92px; object-fit: cover; display: block; }
.photo-slot .slot-tag {
  position: absolute; bottom: 0; left: 0; right: 0;
  background: rgba(13,20,33,0.72); color: #fff;
  font-size: 10.5px; padding: 2px 4px;
}
.ocr-box {
  display: flex; align-items: center; gap: 8px;
  background: var(--primary-soft); color: var(--primary);
  padding: 10px 12px; border-radius: var(--r-sm);
  font-size: 13px; margin-bottom: 12px;
}

/* Autocomplete chips */
.chips { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 6px; }
.chip {
  padding: 5px 10px; border-radius: 99px; font-size: 12.5px; font-weight: 500;
  background: var(--surface-2); color: var(--text);
  border: 1px solid var(--sep); cursor: pointer;
}
.chip:active { background: var(--primary-soft); color: var(--primary); }

/* Modal / Bottom Sheet */
.modal-backdrop {
  position: fixed; inset: 0; z-index: 60;
  background: rgba(13,20,33,0.58);
  display: flex; align-items: flex-end; justify-content: center;
  backdrop-filter: blur(2px);
}
.modal-sheet {
  width: 100%; max-width: 520px; max-height: 92dvh;
  background: var(--surface); color: var(--text);
  border-radius: 24px 24px 0 0;
  display: flex; flex-direction: column;
  box-shadow: var(--shadow-lg);
  overflow: hidden;
}
.modal-handle { width: 42px; height: 4px; border-radius: 99px; background: var(--sep); margin: 10px auto 2px; flex-shrink: 0; }
.modal-head {
  display: flex; align-items: center; justify-content: space-between;
  padding: 10px 16px 12px; border-bottom: 1px solid var(--sep); flex-shrink: 0;
}
.modal-title { font-size: 17px; font-weight: 700; margin: 0; }
.modal-body { padding: 14px 16px 16px; overflow-y: auto; flex: 1; }
.modal-foot {
  padding: 12px 16px calc(12px + env(safe-area-inset-bottom));
  border-top: 1px solid var(--sep); background: var(--surface); flex-shrink: 0;
}

/* Auth / PIN Screen */
.pin-screen {
  min-height: 100dvh; display: flex; flex-direction: column;
  justify-content: center; padding: 24px 20px; gap: 18px;
}
.pin-hero { text-align: center; }
.pin-hero img { border-radius: 18px; box-shadow: var(--shadow); }
.pin-hero h1 { margin: 12px 0 4px; font-size: 24px; }
.pin-hero p { margin: 0; color: var(--muted); font-size: 14px; }
.pin-dots { display: flex; justify-content: center; gap: 12px; margin: 8px 0; }
.pin-dot { width: 14px; height: 14px; border-radius: 50%; border: 2px solid var(--outline); }
.pin-dot.filled { background: var(--primary); border-color: var(--primary); }
.keypad { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; max-width: 290px; margin: 0 auto; }
.key-btn {
  height: 58px; border-radius: 16px; border: 1px solid var(--sep);
  background: var(--surface); color: var(--text);
  font-family: var(--font-num); font-size: 22px; font-weight: 700; cursor: pointer;
}
.key-btn:active { background: var(--primary-soft); color: var(--primary); }

/* Date Group Header */
.date-hdr {
  display: flex; justify-content: space-between; align-items: center;
  padding: 6px 4px 2px; font-size: 13px; font-weight: 700; color: var(--muted);
}

/* Toast */
.toast {
  position: fixed; left: 50%; bottom: calc(78px + env(safe-area-inset-bottom));
  transform: translateX(-50%) translateY(20px);
  background: #132237; color: #fff;
  padding: 10px 18px; border-radius: 99px;
  font-size: 13.5px; font-weight: 600;
  opacity: 0; pointer-events: none; transition: all 0.22s ease;
  z-index: 90; max-width: 90vw; text-align: center; box-shadow: var(--shadow-lg);
}
.toast.show { opacity: 1; transform: translateX(-50%) translateY(0); }

/* Line item editor */
.bill-line {
  background: var(--surface-2); border: 1px solid var(--sep);
  border-radius: var(--r-sm); padding: 10px; margin-bottom: 8px;
}

/* Thumb strip */
.thumbs { display: flex; gap: 6px; margin-top: 8px; flex-wrap: wrap; }
.thumb {
  width: 50px; height: 50px; border-radius: 8px; object-fit: cover;
  border: 1px solid var(--sep); cursor: pointer;
}

/* Table for Reports */
.rep-table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
.rep-table th, .rep-table td { padding: 7px 6px; border-bottom: 1px solid var(--sep); text-align: left; }
.rep-table th { color: var(--muted); font-weight: 600; background: var(--surface-2); }
.rep-table td.num, .rep-table th.num { text-align: right; }

/* Empty state */
.empty { text-align: center; padding: 28px 16px; color: var(--muted); }
.empty h3 { margin: 10px 0 4px; color: var(--text); font-size: 17px; }
.empty p { margin: 0 0 14px; font-size: 13.5px; }

/* Print Styles (A4) */
@media print {
  body { background: #fff !important; color: #000 !important; }
  .topbar, .bottom-nav, .no-print, .modal-backdrop, .toast { display: none !important; }
  .app-shell { max-width: 100% !important; background: #fff !important; }
  .content { padding: 0 !important; }
  .card { box-shadow: none !important; border: 1px solid #ccc !important; break-inside: avoid; }
  .print-only { display: block !important; }
}
.print-only { display: none; }
`;
