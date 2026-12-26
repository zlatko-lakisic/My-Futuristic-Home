const WINDOW_MS = 30 * 60 * 1000;
const DOWN = "#ffa726";
const UP = "#ab47bc";

function formatMbps(bps) {
  const mb = (Number(bps) || 0) / 8 / 1e6;
  return mb >= 10 ? mb.toFixed(1) : mb.toFixed(2);
}

function formatUptime(text) {
  const raw = String(text || "").trim();
  if (!raw) return "Unknown";
  const parts = [];
  const re = /(\d+)([wdhms])/g;
  let match;
  while ((match = re.exec(raw))) parts.push(match[1] + match[2]);
  return parts.length ? parts.join(" ") : raw;
}

function formatClock(ms) {
  return new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
}

function geoFor(ip, hass) {
  const points = hass?.states?.["sensor.mikrotik_home_wan_geo"]?.attributes?.points;
  if (!ip || !Array.isArray(points)) return "";
  const hit = points.find((p) => p && p.ip === ip);
  if (!hit) return "";
  return [hit.city, hit.country].filter(Boolean).join(", ");
}

function samplesOf(client) {
  const rows = Array.isArray(client.history) ? client.history : [];
  const cutoff = Date.now() - WINDOW_MS;
  return rows
    .map((row) => ({
      t: Number(row[0]) * 1000,
      up: Number(row[1]) || 0,
      down: Number(row[2]) || 0,
    }))
    .filter((row) => row.t >= cutoff)
    .sort((a, b) => a.t - b.t);
}

function trendOf(samples, key) {
  if (samples.length < 2) return "flat";
  const prev = samples[samples.length - 2][key];
  const now = samples[samples.length - 1][key];
  if (now > prev * 1.08 && now - prev > 800) return "up";
  if (now < prev * 0.92 && prev - now > 800) return "down";
  return "flat";
}

function trendMark(kind) {
  if (kind === "up") return "▲";
  if (kind === "down") return "▼";
  return "—";
}

function drawChart(canvas, samples) {
  const dpr = window.devicePixelRatio || 1;
  const width = canvas.clientWidth || 260;
  const height = canvas.clientHeight || 112;
  canvas.width = Math.round(width * dpr);
  canvas.height = Math.round(height * dpr);
  const ctx = canvas.getContext("2d");
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, width, height);

  const axis = 18;
  const plotH = height - axis;
  const now = Date.now();
  const windowStart = now - WINDOW_MS;
  const first = samples.length ? samples[0].t : windowStart;
  const start = samples.length && now - first < WINDOW_MS ? first : windowStart;
  const span = Math.max(1000, now - start);
  ctx.fillStyle = "#9e9e9e";
  ctx.font = "11px system-ui, sans-serif";
  ctx.textBaseline = "top";
  ctx.fillText(formatClock(start), 0, plotH + 4);
  const endLabel = formatClock(now);
  ctx.fillText(endLabel, width - ctx.measureText(endLabel).width, plotH + 4);

  if (!samples.length) return;
  let peak = 1;
  for (const row of samples) peak = Math.max(peak, row.up, row.down);
  const xOf = (t) => Math.max(0, Math.min(width, ((t - start) / span) * width));
  const yOf = (v) => plotH - 2 - (v / peak) * (plotH - 8);

  const paint = (key, color) => {
    ctx.beginPath();
    samples.forEach((row, i) => {
      const x = xOf(row.t);
      const y = yOf(row[key]);
      if (i === 0) ctx.moveTo(x, y);
      else ctx.lineTo(x, y);
    });
    const last = samples[samples.length - 1];
    const firstSample = samples[0];
    ctx.lineTo(xOf(last.t), plotH);
    ctx.lineTo(xOf(firstSample.t), plotH);
    ctx.closePath();
    ctx.fillStyle = color + "55";
    ctx.fill();

    ctx.beginPath();
    samples.forEach((row, i) => {
      const x = xOf(row.t);
      const y = yOf(row[key]);
      if (i === 0) ctx.moveTo(x, y);
      else ctx.lineTo(x, y);
    });
    ctx.strokeStyle = color;
    ctx.lineWidth = 2;
    ctx.stroke();
  };
  paint("up", UP);
  paint("down", DOWN);
}

class VpnClientsCard extends HTMLElement {
  setConfig() {
    this._config = {};
  }

  set hass(hass) {
    this._hass = hass;
    this._render();
  }

  getCardSize() {
    return 5;
  }

  getGridOptions() {
    return { columns: 12, rows: 5 };
  }

  connectedCallback() {
    this._timer = window.setInterval(() => this._render(), 2000);
  }

  disconnectedCallback() {
    if (this._timer) window.clearInterval(this._timer);
  }

  _render() {
    if (!this._hass) return;
    if (!this.shadowRoot) this.attachShadow({ mode: "open" });
    const sensor = this._hass.states["sensor.vpn_clients"];
    const clients = Array.isArray(sensor?.attributes?.clients) ? sensor.attributes.clients : [];
    const stamp = sensor?.attributes?.collected_utc || "";
    const empty = !sensor
      ? "VPN client sensor is not available yet."
      : "No VPN clients connected" + (stamp ? " · updated " + stamp : "");

    this.shadowRoot.innerHTML = `
      <style>
        :host { display: block; }
        .grid {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(250px, 280px));
          gap: 12px;
        }
        ha-card {
          padding: 12px 12px 8px;
          color: var(--primary-text-color, #f5f5f5);
          font-family: var(--ha-font-family, system-ui, sans-serif);
        }
        .name { font-weight: 700; font-size: 15px; }
        .facts { color: var(--secondary-text-color, #9e9e9e); font-size: 12px; line-height: 1.35; margin-top: 3px; }
        .series {
          display: grid;
          grid-template-columns: 12px 1fr auto 14px;
          align-items: center;
          gap: 6px;
          font-size: 13px;
          margin-top: 4px;
        }
        .dot { width: 8px; height: 8px; border-radius: 50%; }
        .unit { color: var(--secondary-text-color, #9e9e9e); margin-left: 4px; font-size: 12px; }
        .trend { font-size: 11px; text-align: center; }
        .trend.up { color: #66bb6a; }
        .trend.down { color: #ef5350; }
        .trend.flat { color: #757575; }
        canvas { width: 100%; height: 112px; display: block; margin-top: 6px; }
        .empty { color: var(--secondary-text-color, #9e9e9e); font-size: 14px; padding: 8px 2px; }
      </style>
      <div class="grid"></div>
    `;
    const grid = this.shadowRoot.querySelector(".grid");
    if (!clients.length) {
      grid.innerHTML = '<div class="empty"></div>';
      grid.querySelector(".empty").textContent = empty;
      return;
    }
    for (const client of clients) {
      const samples = samplesOf(client);
      const geo = geoFor(client.ip, this._hass) || "Unknown location";
      const card = document.createElement("ha-card");
      const downTrend = trendOf(samples, "down");
      const upTrend = trendOf(samples, "up");
      card.innerHTML =
        '<div class="name"></div>' +
        '<div class="facts line1"></div>' +
        '<div class="facts line2"></div>' +
        '<div class="series"><span class="dot" style="background:' + DOWN + '"></span><span>Downlink</span><span class="value"></span><span class="trend ' + downTrend + '">' + trendMark(downTrend) + "</span></div>" +
        '<div class="series"><span class="dot" style="background:' + UP + '"></span><span>Uplink</span><span class="value"></span><span class="trend ' + upTrend + '">' + trendMark(upTrend) + "</span></div>" +
        "<canvas></canvas>";
      card.querySelector(".name").textContent = client.name || "VPN client";
      card.querySelector(".line1").textContent = [client.device_type || client.service || "VPN client", client.ip || "Unknown IP"].join(" · ");
      card.querySelector(".line2").textContent = [
        client.address ? "tunnel " + client.address : "",
        geo,
        "connected " + formatUptime(client.uptime),
      ].filter(Boolean).join(" · ");
      const values = card.querySelectorAll(".value");
      values[0].innerHTML = formatMbps(client.downlink_bps) + '<span class="unit">MB/s</span>';
      values[1].innerHTML = formatMbps(client.uplink_bps) + '<span class="unit">MB/s</span>';
      grid.appendChild(card);
      const canvas = card.querySelector("canvas");
      requestAnimationFrame(() => drawChart(canvas, samples));
    }
  }
}

if (!customElements.get("vpn-clients-card")) {
  customElements.define("vpn-clients-card", VpnClientsCard);
}

window.customCards = window.customCards || [];
window.customCards.push({
  type: "vpn-clients-card",
  name: "VPN clients",
  description: "Connected VPN clients with a live uplink and downlink graph",
});
