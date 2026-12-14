// Thinkvalley Console: Google sign-in, the user's servers, and admin tools.
// Everything from the API is inserted with textContent, never as HTML.
(() => {
  const TOKEN_KEY = 'tvconsole.token';
  const $ = (id) => document.getElementById(id);
  let token = localStorage.getItem(TOKEN_KEY);
  let me = null;
  let editingServerId = null;

  // ---------- Helpers ----------

  function el(tag, props = {}, ...children) {
    const node = document.createElement(tag);
    for (const [k, v] of Object.entries(props)) {
      if (k === 'class') node.className = v;
      else if (k.startsWith('on')) node.addEventListener(k.slice(2), v);
      else if (v !== undefined && v !== null && v !== false) node.setAttribute(k, v === true ? '' : v);
    }
    for (const c of children.flat()) {
      if (c !== null && c !== undefined && c !== false) node.append(c instanceof Node ? c : String(c));
    }
    return node;
  }

  // Form fields by name (f.name would clash with the form's own name property)
  function field(form, name) {
    return form.elements.namedItem(name);
  }

  function toast(message) {
    const t = $('toast');
    t.textContent = message;
    t.hidden = false;
    clearTimeout(toast.timer);
    toast.timer = setTimeout(() => { t.hidden = true; }, 2500);
  }

  function showError(id, message) {
    const box = $(id);
    box.textContent = message || '';
    box.hidden = !message;
  }

  function when(iso) {
    return iso ? new Date(iso).toLocaleString() : 'Never';
  }

  async function api(path, options = {}) {
    const headers = { ...(options.body ? { 'Content-Type': 'application/json' } : {}) };
    if (token) headers.Authorization = `Bearer ${token}`;
    const res = await fetch(`/api/console${path}`, {
      ...options,
      headers,
      body: options.body ? JSON.stringify(options.body) : undefined
    });
    if (res.status === 401 && token) {
      signOut('Your session has ended. Please sign in again.');
      throw new Error('signed out');
    }
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch { data = null; }
    if (!res.ok) throw new Error(data?.error || `Request failed (${res.status})`);
    return data;
  }

  function copyButton(value) {
    return el('button', {
      type: 'button', class: 'copy', title: 'Copy',
      onclick: async () => {
        try { await navigator.clipboard.writeText(value); toast('Copied'); }
        catch { toast('Copy failed'); }
      }
    }, 'Copy');
  }

  // ---------- Sign in ----------

  function loadGoogleScript() {
    return new Promise((resolve, reject) => {
      if (window.google?.accounts?.id) return resolve();
      const s = document.createElement('script');
      s.src = 'https://accounts.google.com/gsi/client';
      s.async = true;
      s.onload = resolve;
      s.onerror = () => reject(new Error('Could not load Google sign-in. Check your connection and reload.'));
      document.head.append(s);
    });
  }

  async function showSignin(message) {
    $('app').hidden = true;
    $('signin').hidden = false;
    showError('signin-error', message);
    try {
      const config = await api('/auth/config');
      if (!config.configured) {
        showError('signin-error', 'Sign-in is not set up yet. Please try again later.');
        return;
      }
      await loadGoogleScript();
      google.accounts.id.initialize({
        client_id: config.googleClientId,
        callback: onGoogleCredential,
        ux_mode: 'popup',
        auto_select: false,
        cancel_on_tap_outside: true
      });
      const target = $('google-button');
      target.replaceChildren();
      google.accounts.id.renderButton(target, {
        theme: 'filled_blue', size: 'large', shape: 'pill', text: 'signin_with', width: 280
      });
    } catch (err) {
      showError('signin-error', err.message);
    }
  }

  async function onGoogleCredential(response) {
    showError('signin-error', '');
    try {
      const data = await api('/auth/google', { method: 'POST', body: { credential: response.credential } });
      token = data.token;
      localStorage.setItem(TOKEN_KEY, token);
      await loadMe();
    } catch (err) {
      showError('signin-error', err.message);
    }
  }

  function signOut(message) {
    token = null;
    me = null;
    localStorage.removeItem(TOKEN_KEY);
    window.google?.accounts?.id?.disableAutoSelect();
    showSignin(message);
  }

  // ---------- My servers ----------

  async function loadMe() {
    me = await api('/me');
    $('signin').hidden = true;
    $('app').hidden = false;
    $('user-name').textContent = me.user.name || me.user.email;
    $('user-name').title = me.user.email;
    const pic = $('user-picture');
    if (me.user.picture) { pic.src = me.user.picture; pic.hidden = false; } else { pic.hidden = true; }
    $('tabs').hidden = !me.user.admin;
    renderServers(me.servers);
    if (location.hash === '#admin' && $('tab-admin').hidden) openTab('admin');
  }

  function renderServers(servers) {
    $('servers-empty').hidden = servers.length > 0;
    $('servers').replaceChildren(...servers.map((s) => el('article', { class: 'card' },
      el('div', { class: 'card-head' },
        el('h3', {}, s.name),
        el('span', { class: `status ${s.online ? 'online' : 'offline'}` }, s.online ? 'Online' : 'Offline')),
      s.description ? el('p', { class: 'desc' }, s.description) : null,
      el('dl', { class: 'facts' },
        el('dt', {}, 'Username'), el('dd', {}, el('code', {}, s.linuxUser)),
        el('dt', {}, 'Address'), el('dd', {}, el('code', {}, s.tailscaleIp), copyButton(s.tailscaleIp)),
        el('dt', {}, 'SSH'), el('dd', {}, el('code', {}, s.sshCommand), copyButton(s.sshCommand))),
      el('div', { class: 'card-actions' },
        el('a', { class: 'btn btn-primary', href: s.panelUrl, target: '_blank', rel: 'noopener noreferrer' }, 'Open panel')))));
  }

  // ---------- Admin ----------

  // Tagged devices on Tailscale, to pick instead of typing
  let tsDevices = [];
  async function loadDevices() {
    const select = $('ts-devices');
    try {
      tsDevices = await api('/admin/tailscale-devices');
      const open = tsDevices.filter((d) => !d.added).length;
      select.replaceChildren(
        el('option', { value: '' }, tsDevices.length
          ? (open ? `Choose a server (${open} not added yet)` : 'All Tailscale servers are already added')
          : 'No tagged servers found on Tailscale'),
        ...tsDevices.map((d, i) => el('option', { value: String(i), disabled: d.added },
          `${d.name} — ${d.ip} · ${d.online ? 'online' : 'offline'}${d.added ? ' · already added' : ''}`)));
      $('ts-hint').textContent = 'Fills in the details below. You can still type them by hand.';
    } catch (err) {
      select.replaceChildren(el('option', { value: '' }, 'Tailscale list unavailable'));
      $('ts-hint').textContent = err.message;
    }
  }

  $('ts-devices').addEventListener('change', (e) => {
    const d = tsDevices[Number(e.target.value)];
    if (!e.target.value || !d) return;
    const f = $('server-form');
    field(f, 'name').value = d.name;
    field(f, 'tailscaleIp').value = d.ip;
    if (!field(f, 'description').value) {
      field(f, 'description').value = [d.os, ...d.tags.map((t) => t.replace(/^tag:/, ''))].filter(Boolean).join(' · ');
    }
    field(f, 'name').focus();
  });

  async function loadAdmin() {
    loadDevices();
    const [servers, users] = await Promise.all([api('/admin/servers'), api('/admin/users')]);
    renderAdminServers(servers);
    if (!users.length) {
      $('admin-users').replaceChildren(el('tr', {}, el('td', { colspan: 4, class: 'muted' }, 'Nobody has signed in yet.')));
      return;
    }
    $('admin-users').replaceChildren(...users.map((u) => el('tr', {},
      el('td', {}, u.name, u.admin ? ' (admin)' : ''),
      el('td', {}, u.email),
      el('td', {}, String(u.servers)),
      el('td', {}, when(u.lastLoginAt)))));
  }

  function renderAdminServers(servers) {
    if (!servers.length) {
      $('admin-servers').replaceChildren(el('p', { class: 'empty' }, 'No servers yet. Add one above.'));
      return;
    }
    $('admin-servers').replaceChildren(...servers.map((s) => {
      const email = el('input', { type: 'email', placeholder: 'client@gmail.com', required: true, maxlength: 255 });
      const linuxUser = el('input', { placeholder: 'Linux username', required: true, pattern: '[a-z_][a-z0-9_-]{0,31}', maxlength: 32 });
      const error = el('p', { class: 'alert', role: 'alert', hidden: true });

      const rows = s.access.map((a) => el('tr', {},
        el('td', {}, a.name || '—'),
        el('td', {}, a.email),
        el('td', {}, el('code', {}, a.linuxUser)),
        el('td', {}, when(a.lastLoginAt)),
        el('td', {}, el('button', {
          type: 'button', class: 'btn btn-danger btn-small',
          onclick: async () => {
            if (!confirm(`Remove ${a.email}'s access to ${s.name}?`)) return;
            try { await api(`/admin/servers/${s.id}/access/${a.id}`, { method: 'DELETE' }); toast('Access removed'); loadAdmin(); }
            catch (err) { toast(err.message); }
          }
        }, 'Remove'))));

      return el('div', { class: 'panel admin-server' },
        el('div', { class: 'card-head' },
          el('h3', {}, s.name),
          el('span', { class: `status ${s.online ? 'online' : 'offline'}` }, s.online ? 'Online' : 'Offline')),
        el('p', { class: 'meta' }, `${s.tailscaleIp} · panel port ${s.panelPort}`, s.description ? ` · ${s.description}` : ''),
        el('div', { class: 'card-actions' },
          el('a', { class: 'btn btn-ghost btn-small', href: s.panelUrl, target: '_blank', rel: 'noopener noreferrer' }, 'Open panel'),
          el('button', { type: 'button', class: 'btn btn-ghost btn-small', onclick: () => editServer(s) }, 'Edit'),
          el('button', {
            type: 'button', class: 'btn btn-danger btn-small',
            onclick: async () => {
              if (!confirm(`Delete ${s.name}? Everyone loses access to it in the console.`)) return;
              try { await api(`/admin/servers/${s.id}`, { method: 'DELETE' }); toast('Server deleted'); loadAdmin(); }
              catch (err) { toast(err.message); }
            }
          }, 'Delete')),
        s.access.length
          ? el('div', { class: 'table-wrap' }, el('table', {},
              el('thead', {}, el('tr', {}, el('th', {}, 'Name'), el('th', {}, 'Email'), el('th', {}, 'Linux user'),
                el('th', {}, 'Last sign-in'), el('th', {}, ''))),
              el('tbody', {}, rows)))
          : el('p', { class: 'muted' }, 'Nobody has access yet.'),
        el('form', {
          class: 'access-form',
          onsubmit: async (e) => {
            e.preventDefault();
            error.hidden = true;
            try {
              await api(`/admin/servers/${s.id}/access`, { method: 'POST', body: { email: email.value.trim(), linuxUser: linuxUser.value.trim() } });
              toast('Access given');
              loadAdmin();
            } catch (err) {
              error.textContent = err.message;
              error.hidden = false;
            }
          }
        }, email, linuxUser, el('button', { type: 'submit', class: 'btn btn-primary btn-small' }, 'Give access')),
        error);
    }));
  }

  function editServer(s) {
    const f = $('server-form');
    editingServerId = s.id;
    field(f, 'name').value = s.name;
    field(f, 'tailscaleIp').value = s.tailscaleIp;
    field(f, 'panelPort').value = s.panelPort;
    field(f, 'description').value = s.description || '';
    $('server-form-title').textContent = `Edit ${s.name}`;
    $('server-submit').textContent = 'Save';
    $('server-cancel').hidden = false;
    $('ts-pick').hidden = true;
    f.scrollIntoView({ behavior: 'smooth' });
  }

  function resetServerForm() {
    editingServerId = null;
    $('server-form').reset();
    $('server-form-title').textContent = 'Add a server';
    $('server-submit').textContent = 'Add server';
    $('server-cancel').hidden = true;
    $('ts-pick').hidden = false;
    $('ts-devices').value = '';
    showError('server-error', '');
  }

  $('server-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const f = e.target;
    const body = {
      name: field(f, 'name').value.trim(),
      tailscaleIp: field(f, 'tailscaleIp').value.trim(),
      panelPort: field(f, 'panelPort').value ? Number(field(f, 'panelPort').value) : null,
      description: field(f, 'description').value.trim() || null
    };
    try {
      if (editingServerId) await api(`/admin/servers/${editingServerId}`, { method: 'PUT', body });
      else await api('/admin/servers', { method: 'POST', body });
      toast(editingServerId ? 'Server saved' : 'Server added');
      resetServerForm();
      loadAdmin();
    } catch (err) {
      showError('server-error', err.message);
    }
  });
  $('server-cancel').addEventListener('click', resetServerForm);

  // ---------- Page wiring ----------

  function openTab(name) {
    const admin = name === 'admin' && me?.user.admin;
    document.querySelectorAll('.tab').forEach((t) => t.classList.toggle('active', t.dataset.tab === (admin ? 'admin' : 'servers')));
    $('tab-servers').hidden = admin;
    $('tab-admin').hidden = !admin;
    history.replaceState(null, '', admin ? '#admin' : location.pathname);
    if (admin) loadAdmin().catch((err) => toast(err.message));
  }

  document.querySelectorAll('.tab').forEach((tab) => tab.addEventListener('click', () => openTab(tab.dataset.tab)));

  $('signout').addEventListener('click', () => signOut());
  $('refresh').addEventListener('click', () => loadMe().then(() => toast('Updated')).catch((err) => toast(err.message)));

  if (token) loadMe().catch((err) => { if (err.message !== 'signed out') showSignin(err.message); });
  else showSignin();
})();
