// Website chat assistant: a floating bubble that answers visitors and passes their query to the team
(function () {
  const STORE = 'tva-chat';
  const GREETING = "Hi! I'm the Thinkvalley assistant. Ask me about our services, products or your software idea.";
  const SUGGESTIONS = ['What services do you offer?', 'How much does an app cost?', 'Show me your products'];
  const MAX_HISTORY = 12;

  function load() {
    try { return JSON.parse(sessionStorage.getItem(STORE)) || {}; } catch (e) { return {}; }
  }
  function save() {
    try { sessionStorage.setItem(STORE, JSON.stringify(state)); } catch (e) { /* private mode */ }
  }

  const state = load();
  state.messages = Array.isArray(state.messages) ? state.messages : [];

  function el(tag, cls, text) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text) node.textContent = text;
    return node;
  }

  const icon = '<svg viewBox="0 0 24 24" width="26" height="26" aria-hidden="true"><path fill="currentColor" d="M12 3C6.5 3 2 6.6 2 11c0 2.4 1.3 4.5 3.4 6L4.6 21l4.4-2.3c.9.2 1.9.3 3 .3 5.5 0 10-3.6 10-8s-4.5-8-10-8zm-4 9.3a1.3 1.3 0 110-2.6 1.3 1.3 0 010 2.6zm4 0a1.3 1.3 0 110-2.6 1.3 1.3 0 010 2.6zm4 0a1.3 1.3 0 110-2.6 1.3 1.3 0 010 2.6z"/></svg>';

  // Markup
  const root = el('div', 'tchat');
  const launcher = el('button', 'tchat-launcher');
  launcher.type = 'button';
  launcher.setAttribute('aria-label', 'Chat with Thinkvalley');
  launcher.setAttribute('aria-expanded', 'false');
  launcher.innerHTML = icon;

  const teaser = el('div', 'tchat-teaser');
  const teaserText = el('button', 'tchat-teaser-text', 'Hi! 👋 Have a question about your project? Chat with us.');
  teaserText.type = 'button';
  const teaserClose = el('button', 'tchat-teaser-close', '×');
  teaserClose.type = 'button';
  teaserClose.setAttribute('aria-label', 'Dismiss');
  teaser.append(teaserText, teaserClose);

  const panel = el('section', 'tchat-panel');
  panel.setAttribute('role', 'dialog');
  panel.setAttribute('aria-label', 'Thinkvalley chat');
  panel.hidden = true;

  const head = el('header', 'tchat-head');
  const title = el('div', 'tchat-title');
  title.append(el('strong', '', 'Thinkvalley Assistant'), el('span', '', 'Usually replies in seconds'));
  const closeBtn = el('button', 'tchat-close', '×');
  closeBtn.type = 'button';
  closeBtn.setAttribute('aria-label', 'Close chat');
  head.append(title, closeBtn);

  const log = el('div', 'tchat-log');
  log.setAttribute('aria-live', 'polite');

  const chips = el('div', 'tchat-chips');
  SUGGESTIONS.forEach(s => {
    const b = el('button', 'tchat-chip', s);
    b.type = 'button';
    b.addEventListener('click', () => send(s));
    chips.append(b);
  });
  const teamChip = el('button', 'tchat-chip tchat-chip-team', 'Talk to our team');
  teamChip.type = 'button';
  teamChip.addEventListener('click', () => showTeamForm());
  chips.append(teamChip);

  const form = el('form', 'tchat-form');
  const input = el('textarea', 'tchat-input');
  input.rows = 1;
  input.maxLength = 1000;
  input.placeholder = 'Type your question…';
  input.setAttribute('aria-label', 'Your message');
  const sendBtn = el('button', 'tchat-send', 'Send');
  sendBtn.type = 'submit';
  form.append(input, sendBtn);

  const note = el('p', 'tchat-note');
  note.innerHTML = 'AI replies may be imperfect. Please don\'t share passwords or payment details. <a href="/privacy.html">Privacy</a>';

  panel.append(head, log, chips, form, note);
  root.append(teaser, panel, launcher);
  document.body.append(root);

  // Show plain text, turning our own links and email into clickable links
  function richText(container, text) {
    const pattern = /(https:\/\/(?:[a-z0-9-]+\.)?thinkvalleysoftwares\.in[^\s)]*|thinkvalleysoftwares@gmail\.com)/gi;
    let last = 0;
    text.replace(pattern, (match, _g, offset) => {
      container.append(text.slice(last, offset));
      const url = match.replace(/[.,!?]+$/, '');
      const a = el('a', '', url);
      a.href = url.includes('@') ? 'mailto:' + url : url;
      if (!url.includes('@')) { a.target = '_blank'; a.rel = 'noopener'; }
      container.append(a);
      last = offset + url.length;
      return match;
    });
    container.append(text.slice(last));
  }

  function bubble(role, text) {
    const b = el('div', 'tchat-msg tchat-' + role);
    richText(b, text);
    log.append(b);
    log.scrollTop = log.scrollHeight;
    return b;
  }

  function render() {
    log.replaceChildren();
    bubble('bot', GREETING);
    state.messages.forEach(m => bubble(m.role, m.text));
    chips.hidden = state.messages.length > 0;
  }

  let busy = false;
  async function send(text) {
    text = text.trim();
    if (!text || busy) return;
    busy = true;
    sendBtn.disabled = true;
    chips.hidden = true;
    state.messages.push({ role: 'user', text });
    save();
    bubble('user', text);
    input.value = '';
    autoSize();

    const typing = el('div', 'tchat-msg tchat-bot tchat-typing');
    typing.append(el('span'), el('span'), el('span'));
    typing.setAttribute('aria-label', 'Assistant is typing');
    log.append(typing);
    log.scrollTop = log.scrollHeight;

    let reply;
    try {
      const res = await fetch('/api/public/chat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ messages: state.messages.slice(-MAX_HISTORY) })
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.reply) {
        reply = data.reply.slice(0, 1000);
        state.messages.push({ role: 'bot', text: reply });
        save();
      } else {
        reply = data.error || 'Sorry, I could not answer just now.';
      }
    } catch (e) {
      reply = 'Sorry, I could not connect. Please try again, or email thinkvalleysoftwares@gmail.com.';
    }
    typing.remove();
    const b = bubble('bot', reply);
    if (!state.messages.length || state.messages[state.messages.length - 1].text !== reply) {
      b.classList.add('tchat-error');
    }
    offerTeam();
    busy = false;
    sendBtn.disabled = false;
    input.focus();
  }

  // After a couple of questions, offer a person
  function offerTeam() {
    const asked = state.messages.filter(m => m.role === 'user').length;
    if (asked < 2 || log.querySelector('.tchat-offer')) return;
    const offer = el('button', 'tchat-offer', 'Talk to our team →');
    offer.type = 'button';
    offer.addEventListener('click', () => showTeamForm());
    log.append(offer);
    log.scrollTop = log.scrollHeight;
  }

  function showTeamForm() {
    if (log.querySelector('.tchat-team')) {
      log.querySelector('.tchat-team input').focus();
      return;
    }
    chips.hidden = true;
    const card = el('form', 'tchat-team');
    card.append(el('p', 'tchat-team-title', 'Leave your details and our team will reply within 24 hours.'));
    const name = el('input');
    name.name = 'name'; name.placeholder = 'Your name'; name.required = true; name.maxLength = 200;
    name.autocomplete = 'name';
    const email = el('input');
    email.name = 'email'; email.type = 'email'; email.placeholder = 'Email address'; email.required = true;
    email.maxLength = 255; email.autocomplete = 'email';
    const msg = el('textarea');
    msg.name = 'message'; msg.rows = 3; msg.required = true; msg.maxLength = 5000;
    msg.placeholder = 'What would you like help with?';
    const asked = state.messages.filter(m => m.role === 'user').map(m => '- ' + m.text);
    if (asked.length) msg.value = ('From the website chat:\n' + asked.join('\n')).slice(0, 5000);
    const submit = el('button', 'tchat-send', 'Send to team');
    submit.type = 'submit';
    const status = el('p', 'tchat-team-status');
    card.append(name, email, msg, submit, status);

    card.addEventListener('submit', async (e) => {
      e.preventDefault();
      submit.disabled = true;
      status.textContent = 'Sending…';
      try {
        const res = await fetch('/send', {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body: new URLSearchParams(new FormData(card))
        });
        if (!res.ok) throw new Error(await res.text());
        card.replaceChildren(el('p', 'tchat-team-done', '✅ Thanks, ' + name.value.trim() + '! Our team will email you within 24 hours.'));
      } catch (err) {
        status.textContent = (err.message && err.message.length < 120) ? err.message : 'Could not send. Please try again.';
        submit.disabled = false;
      }
      log.scrollTop = log.scrollHeight;
    });

    log.append(card);
    log.scrollTop = log.scrollHeight;
    name.focus();
  }

  function autoSize() {
    input.style.height = 'auto';
    input.style.height = Math.min(input.scrollHeight, 110) + 'px';
  }

  function open() {
    teaser.classList.remove('show');
    state.opened = true;
    save();
    panel.hidden = false;
    root.classList.add('open');
    launcher.setAttribute('aria-expanded', 'true');
    launcher.setAttribute('aria-label', 'Close chat');
    if (!log.childElementCount) render();
    log.scrollTop = log.scrollHeight;
    input.focus();
  }

  function close() {
    panel.hidden = true;
    root.classList.remove('open');
    launcher.setAttribute('aria-expanded', 'false');
    launcher.setAttribute('aria-label', 'Chat with Thinkvalley');
    launcher.focus();
  }

  launcher.addEventListener('click', () => (panel.hidden ? open() : close()));
  closeBtn.addEventListener('click', close);
  teaserText.addEventListener('click', open);
  teaserClose.addEventListener('click', () => {
    teaser.classList.remove('show');
    state.opened = true;
    save();
  });
  panel.addEventListener('keydown', (e) => { if (e.key === 'Escape') close(); });
  input.addEventListener('input', autoSize);
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); send(input.value); }
  });
  form.addEventListener('submit', (e) => { e.preventDefault(); send(input.value); });

  // Greet new visitors once per visit, a few seconds after they arrive
  if (!state.opened) setTimeout(() => { if (panel.hidden) teaser.classList.add('show'); }, 4000);
})();
