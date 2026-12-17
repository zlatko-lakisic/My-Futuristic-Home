/**
 * CrowdSec banned IPs card - searchable modal (last 50 by default).
 * Data: /local/edge-security/decisions.json
 */
const CARD_VERSION = "1.0.2";
const DEFAULT_LIMIT = 50;
const SEARCH_LIMIT = 200;

class CrowdsecBansCard extends HTMLElement {
  static getStubConfig() {
    return { type: "custom:crowdsec-bans-card" };
  }

  constructor() {
    super();
    this._config = {};
    this._hass = null;
    this._data = null;
    this._query = "";
    this._root = null;
  }

  setConfig(config) {
    this._config = config || {};
    if (!this._root) {
      this._root = this.attachShadow({ mode: "open" });
      this._renderShell();
    }
    this._updateBadge();
  }

  set hass(hass) {
    this._hass = hass;
    this._updateBadge();
  }

  getCardSize() {
    return 2;
  }

  getLayoutOptions() {
    return { grid_columns: 6, grid_rows: 1 };
  }

  _el(id) {
    return this._root ? this._root.getElementById(id) : null;
  }

  _renderShell() {
    this._root.innerHTML = `
      <style>
        :host { display: block; }
        ha-card {
          border-radius: 16px;
          background: #1e293b;
          border: 1px solid rgba(255,255,255,0.08);
          overflow: hidden;
          cursor: pointer;
        }
        .row {
          display: flex;
          align-items: center;
          gap: 12px;
          padding: 14px 16px;
          user-select: none;
        }
        .row:hover { background: rgba(56, 189, 248, 0.08); }
        .icon {
          width: 40px; height: 40px; border-radius: 12px;
          display: grid; place-items: center;
          background: #0f172a; color: #38bdf8;
          font-size: 13px; font-weight: 800;
        }
        .text { flex: 1; min-width: 0; }
        .title { font-weight: 800; font-size: 14px; color: #e2e8f0; }
        .sub { font-size: 12px; color: #94a3b8; margin-top: 2px; }
        .chev { color: #64748b; font-size: 20px; }

        dialog {
          border: none;
          border-radius: 16px;
          padding: 0;
          width: min(720px, calc(100vw - 24px));
          max-height: min(80vh, 720px);
          background: #0f172a;
          color: #e2e8f0;
          box-shadow: 0 24px 64px rgba(0,0,0,0.55);
        }
        dialog::backdrop { background: rgba(2, 6, 23, 0.72); }
        .dlg-head {
          display: flex; align-items: center; gap: 10px;
          padding: 14px 16px; border-bottom: 1px solid rgba(255,255,255,0.08);
        }
        .dlg-head h2 { margin: 0; font-size: 16px; font-weight: 800; flex: 1; }
        .dlg-close, .dlg-refresh {
          border: 1px solid rgba(255,255,255,0.12);
          background: #1e293b; color: #e2e8f0;
          border-radius: 10px; padding: 6px 10px; cursor: pointer; font-weight: 700;
        }
        .dlg-body { padding: 12px 16px 16px; display: flex; flex-direction: column; gap: 10px; min-height: 240px; }
        .search {
          width: 100%; box-sizing: border-box;
          border-radius: 12px; border: 1px solid rgba(255,255,255,0.12);
          background: #1e293b; color: #f8fafc; padding: 10px 12px; font-size: 14px;
        }
        .meta { font-size: 12px; color: #94a3b8; }
        .err { color: #fca5a5; font-size: 13px; }
        .list {
          overflow: auto; max-height: min(56vh, 520px);
          border: 1px solid rgba(255,255,255,0.08);
          border-radius: 12px; background: #111827;
        }
        table { width: 100%; border-collapse: collapse; font-size: 12px; }
        th, td { text-align: left; padding: 8px 10px; border-bottom: 1px solid rgba(255,255,255,0.06); vertical-align: top; }
        th { position: sticky; top: 0; background: #1e293b; color: #94a3b8; font-weight: 700; }
        td.ip { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; color: #7dd3fc; white-space: nowrap; }
        .empty { padding: 24px; text-align: center; color: #64748b; }
      </style>
      <ha-card>
        <div class="row" id="open" role="button" tabindex="0">
          <div class="icon">IP</div>
          <div class="text">
            <div class="title">Banned IPs</div>
            <div class="sub" id="badge">Open list</div>
          </div>
          <div class="chev">></div>
        </div>
      </ha-card>
      <dialog id="dlg">
        <div class="dlg-head">
          <h2>CrowdSec banned IPs</h2>
          <button type="button" class="dlg-refresh" id="refresh">Refresh</button>
          <button type="button" class="dlg-close" id="close">Close</button>
        </div>
        <div class="dlg-body">
          <input class="search" id="search" type="search" placeholder="Search IP, reason, or origin" autocomplete="off" />
          <div class="meta" id="meta"></div>
          <div class="err" id="err" hidden></div>
          <div class="list" id="list"></div>
        </div>
      </dialog>
    `;

    this._el("open").addEventListener("click", () => this._open());
    this._el("open").addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        this._open();
      }
    });
    this._el("close").addEventListener("click", () => this._close());
    this._el("refresh").addEventListener("click", () => this._refresh(true));
    this._el("search").addEventListener("input", (e) => {
      this._query = (e.target.value || "").trim();
      this._renderList();
    });
    const dlg = this._el("dlg");
    dlg.addEventListener("click", (e) => {
      if (e.target === dlg) this._close();
    });
  }

  _updateBadge() {
    const el = this._el("badge");
    if (!el || !this._hass) return;
    const bans = this._hass.states["sensor.crowdsec_active_bans"]?.state;
    const exportTotal = this._hass.states["sensor.crowdsec_decisions_export_total"]?.state;
    const n = exportTotal && exportTotal !== "unknown" && exportTotal !== "unavailable"
      ? exportTotal
      : bans;
    el.textContent = n && n !== "unknown" && n !== "unavailable"
      ? `${n} active - tap to browse`
      : "Tap to browse bans";
  }

  async _open() {
    const dlg = this._el("dlg");
    if (!dlg.open) dlg.showModal();
    this._el("search").value = this._query;
    await this._load();
  }

  _close() {
    const dlg = this._el("dlg");
    if (dlg && dlg.open) dlg.close();
  }

  async _refresh(forceService) {
    if (forceService && this._hass) {
      try {
        await this._hass.callService("shell_command", "crowdsec_refresh_decisions", {});
        await new Promise((r) => setTimeout(r, 900));
      } catch (_) {
        /* still try cached file */
      }
    }
    await this._load();
  }

  async _load() {
    this._setErr("");
    this._setMeta("Loading...");
    try {
      const res = await fetch(`/local/edge-security/decisions.json?t=${Date.now()}`, { cache: "no-store" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (!data || !Array.isArray(data.decisions)) throw new Error("Bad decisions payload");
      this._data = data;
      this._renderList();
    } catch (err) {
      this._setErr(String(err && err.message ? err.message : err) + " - try Refresh.");
      this._setMeta("");
      const list = this._el("list");
      if (list) list.innerHTML = `<div class="empty">No data yet</div>`;
    }
  }

  _setMeta(text) {
    const el = this._el("meta");
    if (el) el.textContent = text;
  }

  _setErr(text) {
    const el = this._el("err");
    if (!el) return;
    if (!text) {
      el.hidden = true;
      el.textContent = "";
      return;
    }
    el.hidden = false;
    el.textContent = text;
  }

  _renderList() {
    if (!this._data) return;
    const all = this._data.decisions || [];
    const q = this._query.toLowerCase();
    let rows;
    let mode;
    if (!q) {
      rows = all.slice(0, DEFAULT_LIMIT);
      mode = `Showing last ${rows.length} of ${all.length}`;
    } else {
      const matched = all.filter((d) => {
        const hay = `${d.ip || ""} ${d.reason || ""} ${d.origin || ""} ${d.type || ""}`.toLowerCase();
        return hay.includes(q);
      });
      rows = matched.slice(0, SEARCH_LIMIT);
      mode = `Search "${this._query}": ${matched.length} match${matched.length === 1 ? "" : "es"}`
        + (matched.length > SEARCH_LIMIT ? ` (showing ${SEARCH_LIMIT})` : "");
    }
    const gen = this._data.generated_utc ? ` - updated ${this._data.generated_utc}` : "";
    this._setMeta(`${mode}${gen}`);

    const list = this._el("list");
    if (!list) return;
    if (!rows.length) {
      list.innerHTML = `<div class="empty">${q ? "No matches" : "No bans"}</div>`;
      return;
    }
    list.innerHTML = `
      <table>
        <thead>
          <tr><th>IP</th><th>Type</th><th>Origin</th><th>Reason</th><th>Until</th></tr>
        </thead>
        <tbody>
          ${rows.map((d) => `
            <tr>
              <td class="ip">${escapeHtml(d.ip || "")}</td>
              <td>${escapeHtml(d.type || "")}</td>
              <td>${escapeHtml(d.origin || "")}</td>
              <td>${escapeHtml(d.reason || "")}</td>
              <td>${escapeHtml(d.until || d.duration || "")}</td>
            </tr>
          `).join("")}
        </tbody>
      </table>
    `;
  }
}

function escapeHtml(s) {
  return String(s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

if (!customElements.get("crowdsec-bans-card")) {
  customElements.define("crowdsec-bans-card", CrowdsecBansCard);
}

window.customCards = window.customCards || [];
if (!window.customCards.some((c) => c.type === "crowdsec-bans-card")) {
  window.customCards.push({
    type: "crowdsec-bans-card",
    name: "CrowdSec Banned IPs",
    description: "Searchable modal of CrowdSec decisions",
    preview: false,
  });
}

// Nudge Lovelace if this module loaded after the dashboard rendered.
window.dispatchEvent(new Event("ll-rebuild", { bubbles: true, composed: true }));
console.info(`%c CrowdSec bans card %c ${CARD_VERSION} `, "color:#38bdf8;font-weight:700", "color:#94a3b8");
