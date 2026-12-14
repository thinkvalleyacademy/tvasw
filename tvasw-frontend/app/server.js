require('dotenv').config();
const express = require('express');
const path = require('path');
const fs = require('fs');
const http = require('http');
const crypto = require('crypto');

const app = express(); // ✅ define FIRST

// Set TRUST_PROXY=loopback when running behind a local reverse proxy
if (process.env.TRUST_PROXY) app.set('trust proxy', process.env.TRUST_PROXY);

// HTTPS only for public visitors (local requests have no X-Forwarded-Proto)
app.use((req, res, next) => {
  if (req.get('X-Forwarded-Proto') && !req.secure) {
    const host = req.get('Host') || '';
    if (!/^(www\.)?thinkvalleysoftwares\.in$/i.test(host)) return res.status(403).send('HTTPS required');
    return res.redirect(308, `https://thinkvalleysoftwares.in${req.originalUrl}`);
  }
  // One address per page for search engines: no www, no /index.html
  if (req.secure && /^www\./i.test(req.get('Host') || '')) {
    return res.redirect(301, `https://thinkvalleysoftwares.in${req.originalUrl}`);
  }
  if (req.path === '/index.html') return res.redirect(301, '/');
  if (/^\/(admin|api)(\/|$)/.test(req.path)) res.set('X-Robots-Tag', 'noindex, nofollow');
  if (req.secure) res.set('Strict-Transport-Security', 'max-age=2592000');
  res.set({
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'strict-origin-when-cross-origin',
    'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
    'Content-Security-Policy': "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
  });
  next();
});

// Console (console.thinkvalleysoftwares.in): only its own page, assets and API
const CONSOLE_HOSTS = (process.env.CONSOLE_HOSTS || 'console.thinkvalleysoftwares.in')
  .split(',').map(h => h.trim().toLowerCase()).filter(Boolean);
const CONSOLE_FILES = {
  '/': 'console.html',
  '/console.js': 'console.js',
  '/console.css': 'console.css',
  '/favicon.ico': 'favicon.ico',
  '/apple-touch-icon.png': 'apple-touch-icon.png',
  '/img/logo-128.png': 'img/logo-128.png'
};
app.use((req, res, next) => {
  if (!CONSOLE_HOSTS.includes((req.get('Host') || '').toLowerCase())) return next();
  res.set({
    'X-Robots-Tag': 'noindex, nofollow',
    // Google sign-in opens a popup and loads its button from accounts.google.com
    'Cross-Origin-Opener-Policy': 'same-origin-allow-popups',
    'Content-Security-Policy': "default-src 'self'; script-src 'self' https://accounts.google.com/gsi/client; style-src 'self' 'unsafe-inline' https://accounts.google.com/gsi/style https://fonts.googleapis.com; font-src https://fonts.gstatic.com; img-src 'self' data: https://*.googleusercontent.com; frame-src https://accounts.google.com/gsi/; connect-src 'self' https://accounts.google.com/gsi/; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
  });
  if (req.path.startsWith('/api/console/')) return next(); // proxied to the backend below
  const file = CONSOLE_FILES[req.path];
  if (!file || !['GET', 'HEAD'].includes(req.method)) return res.status(404).send('Not found');
  if (file.endsWith('.html')) res.set('Cache-Control', 'no-cache');
  else if (req.query.v) res.set('Cache-Control', 'public, max-age=31536000, immutable');
  res.sendFile(path.join(__dirname, '../public', file));
});

// Simple per-IP limiter (in memory, reset on restart)
function rateLimit(limit, periodMs, failuresOnly = false) {
  const hits = new Map();
  setInterval(() => {
    const now = Date.now();
    hits.forEach((h, ip) => { if (h.expiresAt <= now) hits.delete(ip); });
  }, periodMs).unref();

  return (req, res, next) => {
    const now = Date.now();
    let hit = hits.get(req.ip);
    if (!hit || hit.expiresAt <= now) {
      hit = { count: 0, expiresAt: now + periodMs };
      hits.set(req.ip, hit);
    }
    if (++hit.count > limit) {
      if (failuresOnly) hit.count--;
      return res.status(429).send('Too many requests. Please try again later.');
    }
    if (failuresOnly) res.on('finish', () => { if (res.statusCode !== 401) hit.count--; });
    next();
  };
}

// Proxy API to the backend (must run before body parsers)
const BACKEND_HOST = process.env.BACKEND_HOST || '127.0.0.1';
const BACKEND_PORT = process.env.BACKEND_PORT || 8080;

app.use('/api', (req, res) => {
  const headers = { ...req.headers };
  headers['x-forwarded-for'] = req.ip; // never pass on a client-supplied value
  delete headers['x-admin-token'];
  delete headers.origin; // same-origin for the browser, so skip backend CORS

  const proxyReq = http.request({
    host: BACKEND_HOST,
    port: BACKEND_PORT,
    path: req.originalUrl,
    method: req.method,
    headers
  }, (proxyRes) => {
    res.writeHead(proxyRes.statusCode, proxyRes.headers);
    proxyRes.pipe(res);
  });

  proxyReq.on('error', (err) => {
    console.error(err.message);
    if (res.headersSent) return res.destroy();
    res.status(502).json({ error: 'Backend unavailable' });
  });
  res.on('close', () => proxyReq.destroy());
  req.pipe(proxyReq);
});

app.disable('x-powered-by');

// Middleware
app.use(express.urlencoded({ extended: true }));
app.use(express.json());

// ✅ Serve frontend (CORRECT PATH)
app.use(express.static(path.join(__dirname, '../public'), {
  setHeaders: (res, file) => {
    // Script and style links carry a version, so they can be cached for a year
    if (res.req.query.v) res.set('Cache-Control', 'public, max-age=31536000, immutable');
    else if (/\.(png|svg|ico)$/.test(file)) res.set('Cache-Control', 'public, max-age=604800');
  }
}));

// Root route
app.get('/', (req, res) => {
  res.sendFile(path.join(__dirname, '../public/index.html'));
});

// Storage path
const DATA_DIR = process.env.DATA_DIR || './data';
const DATA_FILE = path.join(DATA_DIR, 'queries.json');

// Ensure directory & file exist
if (!fs.existsSync(DATA_DIR)) {
  fs.mkdirSync(DATA_DIR, { recursive: true });
}
// Write to a temporary file first, so a crash mid-write can't corrupt the saved queries
function saveQueries(data) {
  const tmp = `${DATA_FILE}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, DATA_FILE);
}

if (!fs.existsSync(DATA_FILE)) {
  saveQueries([]);
}

// Save query
app.post('/send', rateLimit(5, 10 * 60 * 1000), (req, res) => {
  const { name, email, message } = req.body;

  if (!name || !email || !message) {
    return res.status(400).send('Missing fields');
  }
  if (![name, email, message].every(v => typeof v === 'string') || name.length > 200 || email.length > 255 || message.length > 5000) {
    return res.status(400).send('Invalid or too long fields');
  }

  const newEntry = {
    name,
    email,
    message,
    timestamp: new Date().toISOString()
  };

  try {
    const data = JSON.parse(fs.readFileSync(DATA_FILE));
    data.push(newEntry);
    saveQueries(data);
    res.send('Query submitted successfully!');
  } catch (err) {
    console.error(err);
    res.status(500).send('Error saving query');
  }
});

// Admin route - serve page
app.get('/admin', (req, res) => {
  res.sendFile(path.join(__dirname, '../public/admin.html'));
});

function isAdminPassword(password) {
  if (!process.env.ADMIN_PASSWORD || !password) return false;
  const hash = (s) => crypto.createHash('sha256').update(s).digest();
  return crypto.timingSafeEqual(hash(password), hash(process.env.ADMIN_PASSWORD));
}

// Admin API - password protected, at most 10 wrong passwords per 15 minutes
app.use('/admin/api', rateLimit(10, 15 * 60 * 1000, true), (req, res, next) => {
  if (!isAdminPassword(req.get('X-Admin-Password'))) {
    return res.status(401).json({ error: 'Unauthorized' });
  }
  next();
});

app.get('/admin/api', (req, res) => {
  try {
    const data = JSON.parse(fs.readFileSync(DATA_FILE));
    res.json(data);
  } catch (err) {
    res.status(500).send('Error reading queries');
  }
});

// Client projects, served by the backend
async function adminBackend(res, path, options = {}) {
  try {
    const resp = await fetch(`http://${BACKEND_HOST}:${BACKEND_PORT}/api/internal/projects${path}`, {
      ...options,
      headers: { 'Content-Type': 'application/json', 'X-Admin-Token': process.env.ADMIN_API_TOKEN || '' },
      signal: AbortSignal.timeout(15000)
    });
    // 401 here would mean a token mismatch, not a wrong admin password
    const status = resp.status === 401 ? 502 : resp.status;
    res.status(status).type('json').send(await resp.text());
  } catch (err) {
    console.error(err.message);
    res.status(502).json({ error: 'Backend unavailable' });
  }
}

app.get('/admin/api/projects', (req, res) => adminBackend(res, ''));

app.get('/admin/api/projects/:id', (req, res) => adminBackend(res, `/${encodeURIComponent(req.params.id)}`));

app.post('/admin/api/projects/:id/status', (req, res) => {
  const body = JSON.stringify({ status: req.body?.status });
  return adminBackend(res, `/${encodeURIComponent(req.params.id)}/status`, { method: 'POST', body });
});

// Start server
const PORT = process.env.PORT || 4080;

const HOST = process.env.HOST || '0.0.0.0';

app.listen(PORT, HOST, () => {
  console.log(`Server running on port ${PORT}`);
});