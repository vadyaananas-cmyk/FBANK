/* FBANK · админ-панель. Без внешних библиотек; весь пользовательский текст вставляется через textContent (защита от XSS). */
'use strict';

const API = '/v1';
const state = { token: sessionStorage.getItem('fbank_token') || '', me: null, status: null, pending: 0 };
const avatarCache = new Map(); // "id:версия" -> blob URL | null

// ---------------------------------------------------------------- помощники
function h(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k === 'for') e.htmlFor = v;
    else if (k.startsWith('on') && typeof v === 'function') e.addEventListener(k.slice(2).toLowerCase(), v);
    else if (k === 'value' || k === 'checked' || k === 'disabled' || k === 'selected') e[k] = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  const add = (k) => {
    if (k === null || k === undefined || k === false) return;
    if (Array.isArray(k)) return k.forEach(add);
    e.append(k instanceof Node ? k : document.createTextNode(String(k)));
  };
  kids.forEach(add);
  return e;
}
const $ = (sel, root = document) => root.querySelector(sel);
const money = (minor) => ((minor || 0) / 100).toLocaleString('ru-RU', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' FB';
const parseMoney = (text) => { const n = parseFloat(String(text).trim().replace(/\s/g, '').replace(',', '.')); return Number.isFinite(n) ? Math.round(n * 100) : NaN; };
const when = (iso) => iso ? new Date(iso).toLocaleString('ru-RU', { dateStyle: 'short', timeStyle: 'short' }) : '—';
const ago = (iso) => {
  if (!iso) return 'никогда';
  const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
  if (s < 90) return 'только что';
  if (s < 3600) return Math.round(s / 60) + ' мин назад';
  if (s < 86400) return Math.round(s / 3600) + ' ч назад';
  if (s < 86400 * 30) return Math.round(s / 86400) + ' дн назад';
  return when(iso);
};
const uptime = (sec) => { const d = Math.floor(sec / 86400), hh = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60); return (d ? d + ' д ' : '') + (hh ? hh + ' ч ' : '') + m + ' мин'; };
const ROLE = { owner: 'Владелец', administrator: 'Администратор', user: 'Участник' };
const ACTION = {
  user_created: 'Создан пользователь', user_registered: 'Регистрация по коду', user_updated: 'Изменён пользователь',
  password_reset: 'Сброс пароля', password_changed: 'Пароль изменён пользователем', balance_adjusted: 'Изменён баланс',
  avatar_removed: 'Удалена аватарка', invites_created: 'Созданы приглашения', invite_revoked: 'Приглашение отозвано',
  registration_requested: 'Заявка на регистрацию', registration_approved: 'Заявка одобрена', registration_rejected: 'Заявка отклонена',
  settings_changed: 'Изменены настройки', backup_downloaded: 'Скачана резервная копия',
  user_activated: 'Пользователь включён', user_deactivated: 'Пользователь отключён', invitation_created: 'Создано приглашение',
};
const ERRORS = {
  'Invalid credentials': 'Неверный логин или пароль.', 'Username is already taken': 'Этот логин уже занят.',
  'Username is reserved': 'Этот логин зарезервирован.', 'Permission denied': 'Недостаточно прав.',
  'Permission denied for this user': 'Недостаточно прав для этого пользователя.', 'Only the owner can change roles': 'Роли меняет только владелец.',
  'Only the owner can create administrators': 'Администраторов создаёт только владелец.', 'Insufficient balance': 'Недостаточно F-Bucks на счёте.',
  'Too many attempts. Try again later.': 'Слишком много попыток. Подождите несколько минут.', 'Account is disabled': 'Аккаунт отключён.',
  'You cannot change your own role': 'Нельзя менять собственную роль.', 'Cannot deactivate your own account': 'Нельзя отключить самого себя.',
  'Owner only': 'Только для владельца.', 'Account unavailable': 'Сессия недействительна. Войдите снова.',
  'Invalid or expired session': 'Сессия истекла. Войдите снова.', 'Pending request not found': 'Заявка не найдена или уже обработана.',
  'Backup download works for SQLite only. Use pg_dump for PostgreSQL.': 'Скачивание копии работает только с SQLite. Для PostgreSQL используйте pg_dump.',
};
class ApiError extends Error { constructor(msg, status) { super(msg); this.status = status; } }
function errText(data, status) {
  let d = data && data.detail;
  if (Array.isArray(d)) d = d.map((x) => (x.loc ? x.loc.slice(1).join('.') + ': ' : '') + x.msg).join('; ');
  if (typeof d === 'string') return ERRORS[d] || d;
  return status ? 'Ошибка сервера (' + status + ')' : 'Нет связи с сервером';
}

async function api(path, opts = {}) {
  const headers = {};
  if (opts.body !== undefined) headers['Content-Type'] = 'application/json';
  if (state.token) headers.Authorization = 'Bearer ' + state.token;
  let res;
  try {
    res = await fetch(API + path, { method: opts.method || 'GET', headers, body: opts.body !== undefined ? JSON.stringify(opts.body) : undefined });
  } catch (e) { throw new ApiError('Нет связи с сервером', 0); }
  if (opts.raw) return res;
  let data = null;
  try { data = await res.json(); } catch (_) { /* пустой ответ */ }
  if (res.status === 401 && state.token && !opts.noLogout) { signOut(); throw new ApiError(errText(data, 401), 401); }
  if (!res.ok) throw new ApiError(errText(data, res.status), res.status);
  return data;
}

function toast(text, isErr) {
  const t = h('div', { class: 'toast' + (isErr ? ' err' : '') }, text);
  $('#toasts').append(t);
  setTimeout(() => t.remove(), isErr ? 6000 : 3500);
}
async function guard(fn) { try { return await fn(); } catch (e) { toast(e.message || String(e), true); } }
async function copy(text) {
  try { await navigator.clipboard.writeText(text); toast('Скопировано'); }
  catch (_) {
    const ta = h('textarea', { value: text }); document.body.append(ta); ta.select();
    try { document.execCommand('copy'); toast('Скопировано'); } catch (e) { toast('Не удалось скопировать — выделите вручную', true); }
    ta.remove();
  }
}
function genPassword() {
  const abc = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const a = new Uint32Array(14); crypto.getRandomValues(a);
  return Array.from(a, (n) => abc[n % abc.length]).join('');
}

// ---------------------------------------------------------------- аватарки
function hue(str) { let x = 0; for (const c of str) x = (x * 31 + c.charCodeAt(0)) >>> 0; return x % 360; }
function avatar(user, size = 40) {
  const name = user.display_name || user.username || '?';
  const box = h('span', { class: 'avatar', style: `width:${size}px;height:${size}px;font-size:${Math.round(size * .4)}px;background:hsl(${hue(user.id || name)} 45% 42%)` },
    (name.trim()[0] || '?').toUpperCase());
  if (user.avatar_version > 0 && user.id) {
    const key = user.id + ':' + user.avatar_version;
    const show = (url) => { if (url) box.replaceChildren(h('img', { src: url, alt: '' })); };
    if (avatarCache.has(key)) show(avatarCache.get(key));
    else api('/users/' + user.id + '/avatar', { raw: true, noLogout: true }).then(async (r) => {
      const url = r.ok ? URL.createObjectURL(await r.blob()) : null;
      avatarCache.set(key, url); show(url);
    }).catch(() => {});
  }
  return box;
}
const userCell = (u) => h('div', { class: 'userline' }, avatar(u), h('div', null, h('b', null, u.display_name), h('span', { class: 'muted' }, '@' + u.username)));

// ---------------------------------------------------------------- окна
function modal(title, body, opts = {}) {
  const close = () => ov.remove();
  const ov = h('div', { class: 'overlay', onmousedown: (e) => { if (e.target === ov) close(); } },
    h('div', { class: 'modal', style: opts.width ? 'width:min(' + opts.width + 'px,100%)' : null },
      h('div', { class: 'modal-head' }, opts.head || null, h('h2', null, title), h('button', { class: 'x', 'aria-label': 'Закрыть', onclick: close }, '✕')),
      body));
  document.body.append(ov);
  return { close, el: ov };
}
const field = (label, input, hint) => h('div', { class: 'field' }, h('label', null, label), input, hint ? h('div', { class: 'hint' }, hint) : null);
const secretBox = (text) => h('div', { class: 'secret' }, h('code', { class: 'mono' }, text), h('button', { class: 'btn small', onclick: () => copy(text) }, 'Копировать'));

// ---------------------------------------------------------------- вход / каркас
function renderLogin(message) {
  const user = h('input', { type: 'text', autocomplete: 'username', placeholder: 'Логин', autofocus: true });
  const pass = h('input', { type: 'password', autocomplete: 'current-password', placeholder: 'Пароль' });
  const err = h('div', { class: 'notice warn' + (message ? '' : ' hidden') }, message || '');
  const btn = h('button', { class: 'btn primary', style: 'width:100%' }, 'Войти');
  const submit = async () => {
    btn.disabled = true; err.classList.add('hidden');
    try {
      const r = await api('/auth/login', { method: 'POST', body: { username: user.value.trim(), password: pass.value }, noLogout: true });
      if (!['owner', 'administrator'].includes(r.user.role)) throw new ApiError('Этот аккаунт не администратор.', 403);
      state.token = r.access_token; sessionStorage.setItem('fbank_token', state.token);
      await boot();
    } catch (e) { err.textContent = e.message; err.classList.remove('hidden'); btn.disabled = false; pass.value = ''; pass.focus(); }
  };
  btn.onclick = submit;
  pass.addEventListener('keydown', (e) => { if (e.key === 'Enter') submit(); });
  user.addEventListener('keydown', (e) => { if (e.key === 'Enter') pass.focus(); });
  $('#app').replaceChildren(h('div', { class: 'login' }, h('div', { class: 'box' },
    h('div', { class: 'badge-logo' }, h('img', { src: 'vinc_logo.png', alt: 'VINC' })),
    h('h1', null, 'FBANK · Админ-панель'), h('p', { class: 'muted', style: 'text-align:center;margin-top:0' }, 'Войдите логином владельца или администратора'),
    err, field('Логин', user), field('Пароль', pass), btn)));
}

function signOut(message) {
  state.token = ''; state.me = null; sessionStorage.removeItem('fbank_token');
  renderLogin(message || '');
}

const NAV = [
  ['overview', '📊', 'Обзор'], ['users', '👥', 'Пользователи'], ['requests', '📨', 'Заявки'],
  ['invites', '🎟️', 'Приглашения'], ['transactions', '💸', 'Операции'], ['audit', '📜', 'Журнал'], ['settings', '⚙️', 'Настройки'],
];
function renderShell() {
  const nav = h('nav', { class: 'nav' }, NAV.map(([id, icon, label]) =>
    h('a', { href: '#/' + id, 'data-id': id }, h('span', null, icon), h('span', null, label),
      id === 'requests' ? h('span', { class: 'count' + (state.pending ? '' : ' hidden'), id: 'pending-count' }, state.pending) : null)));
  $('#app').replaceChildren(h('div', { class: 'shell' },
    h('aside', { class: 'sidebar' },
      h('img', { class: 'logo', src: 'vinc_logo.png', alt: 'VINC' }), h('div', { class: 'sub' }, 'FBANK · админ-панель'), nav, h('div', { class: 'spacer' }),
      h('div', { class: 'me' }, avatar(state.me, 38), h('div', { class: 'who' }, h('b', null, state.me.display_name), h('span', null, ROLE[state.me.role] || state.me.role))),
      h('button', { class: 'btn small', onclick: () => signOut() }, 'Выйти')),
    h('main', { id: 'main' })));
}
function setPending(n) {
  state.pending = n;
  const c = $('#pending-count'); if (c) { c.textContent = n; c.classList.toggle('hidden', !n); }
}

const PAGES = {};
async function route() {
  if (!state.me) return;
  const id = (location.hash.replace(/^#\//, '') || 'overview').split('?')[0];
  const page = PAGES[id] ? id : 'overview';
  document.querySelectorAll('.nav a').forEach((a) => a.classList.toggle('active', a.dataset.id === page));
  const main = $('#main');
  main.replaceChildren(h('div', { class: 'empty' }, 'Загрузка…'));
  try { await PAGES[page](main); } catch (e) { if (e.status !== 401) main.replaceChildren(h('div', { class: 'notice warn' }, e.message || String(e))); }
}
const head = (title, sub, ...actions) => h('div', { class: 'page-head' }, h('div', { class: 'grow' }, h('h1', null, title), sub ? h('div', { class: 'muted' }, sub) : null), h('div', { class: 'row' }, actions));

// ---------------------------------------------------------------- обзор
PAGES.overview = async (main) => {
  const [o, status] = await Promise.all([api('/admin/overview'), api('/system/status')]);
  setPending(o.pending_requests);
  const stat = (k, v, s) => h('div', { class: 'card stat' }, h('div', { class: 'k' }, k), h('div', { class: 'v' }, v), s ? h('div', { class: 's' }, s) : null);
  const MODE = { invite: 'по приглашениям', approval: 'по одобрению', closed: 'закрыта' };
  main.replaceChildren(
    head('Обзор', 'Состояние сервера и сообщества', h('a', { class: 'btn primary', href: '#/users' }, '＋ Новый пользователь')),
    o.pending_requests ? h('div', { class: 'notice warn' }, 'Заявок на регистрацию ждёт решения: ' + o.pending_requests + '. ', h('a', { href: '#/requests' }, 'Открыть')) : null,
    h('div', { class: 'grid stats' },
      stat('Пользователей', o.users.total, 'активных: ' + o.users.active + ' · за 7 дней +' + o.users.new_7d),
      stat('F-Bucks в обороте', money(o.points.in_circulation_minor), 'всего выпущено: ' + money(o.points.issued_minor)),
      stat('Операций за 24 часа', o.transactions.last_24h, 'объём: ' + money(o.transactions.volume_24h_minor)),
      stat('Операций всего', o.transactions.total),
      stat('Активных приглашений', o.active_invites, 'с аватаркой: ' + o.users.with_avatar + ' чел.'),
      stat('Администраторов', o.users.admins)),
    h('div', { class: 'card', style: 'margin-top:14px' }, h('h2', null, 'Сервер'),
      h('dl', { class: 'kv' },
        h('dt', null, 'Статус'), h('dd', null, h('span', { class: 'badge ok' }, '● ' + status.status)),
        h('dt', null, 'Версия API'), h('dd', null, o.server.version),
        h('dt', null, 'База данных'), h('dd', null, o.server.database === 'sqlite' ? 'SQLite (файл data/fbank.db)' : o.server.database),
        h('dt', null, 'Работает уже'), h('dd', null, uptime(o.server.uptime_seconds)),
        h('dt', null, 'Время сервера'), h('dd', null, when(o.server.time)),
        h('dt', null, 'Регистрация'), h('dd', null, MODE[o.server.registration_mode] || o.server.registration_mode, ' ', h('a', { href: '#/settings' }, 'изменить')))));
};

// ---------------------------------------------------------------- пользователи
PAGES.users = async (main) => {
  let q = '', status = 'all', timer;
  const tbody = h('tbody');
  const wrap = h('div', { class: 'table-wrap' }, h('table', null,
    h('thead', null, h('tr', null, h('th', null, 'Пользователь'), h('th', null, 'Роль'), h('th', null, 'Статус'), h('th', { class: 'num' }, 'Баланс'), h('th', null, 'Последний вход'), h('th', null, 'Создан'))), tbody));
  const load = async () => {
    const rows = await api('/admin/users?limit=500&status=' + status + '&q=' + encodeURIComponent(q));
    tbody.replaceChildren(...rows.map((u) => h('tr', { class: 'click', onclick: () => userModal(u.id, load) },
      h('td', null, userCell(u)), h('td', null, h('span', { class: 'badge ' + (u.role === 'user' ? '' : 'info') }, ROLE[u.role] || u.role)),
      h('td', null, u.is_active ? h('span', { class: 'badge ok' }, 'Активен') : h('span', { class: 'badge bad' }, 'Отключён')),
      h('td', { class: 'num' }, money(u.balance_minor)), h('td', null, ago(u.last_login_at)), h('td', null, when(u.created_at)))));
    if (!rows.length) tbody.replaceChildren(h('tr', null, h('td', { colspan: 6, class: 'empty' }, 'Никого не найдено')));
  };
  const search = h('input', { type: 'search', placeholder: 'Поиск по имени или логину…', style: 'max-width:300px', oninput: (e) => { q = e.target.value; clearTimeout(timer); timer = setTimeout(() => guard(load), 250); } });
  const filter = h('select', { style: 'width:auto', onchange: (e) => { status = e.target.value; guard(load); } },
    h('option', { value: 'all' }, 'Все'), h('option', { value: 'active' }, 'Только активные'), h('option', { value: 'disabled' }, 'Только отключённые'));
  main.replaceChildren(head('Пользователи', 'Нажмите на строку, чтобы открыть профиль и управление', h('button', { class: 'btn primary', onclick: () => createUserModal(load) }, '＋ Создать пользователя')),
    h('div', { class: 'row', style: 'margin-bottom:12px' }, search, filter), wrap);
  await load();
};

function createUserModal(done) {
  const username = h('input', { type: 'text', placeholder: 'например, ivan', autocomplete: 'off' });
  const dname = h('input', { type: 'text', placeholder: 'Иван' });
  const pass = h('input', { type: 'text', value: genPassword(), autocomplete: 'off', class: 'mono' });
  const bal = h('input', { type: 'text', value: '0', inputmode: 'decimal' });
  const role = h('select', null, h('option', { value: 'user' }, 'Участник'), h('option', { value: 'administrator' }, 'Администратор'));
  const out = h('div');
  const create = h('button', { class: 'btn primary' }, 'Создать');
  const m = modal('Новый пользователь', h('div', null,
    h('div', { class: 'two' }, field('Логин', username, 'латиница, цифры, _ . -'), field('Имя для показа', dname)),
    field('Временный пароль', h('div', { class: 'row', style: 'flex-wrap:nowrap' }, pass, h('button', { class: 'btn small', onclick: () => { pass.value = genPassword(); } }, 'Новый'))),
    h('div', { class: 'two' }, field('Стартовые F-Bucks', bal), state.me.role === 'owner' ? field('Роль', role) : null),
    out, h('div', { class: 'row end' }, create)));
  create.onclick = () => guard(async () => {
    const initial = parseMoney(bal.value);
    if (Number.isNaN(initial) || initial < 0) throw new Error('Введите корректную сумму.');
    const u = await api('/admin/users', { method: 'POST', body: { username: username.value.trim(), display_name: dname.value.trim(), password: pass.value, role: role.value, initial_balance_minor: initial } });
    create.remove();
    const creds = 'Логин: ' + u.username + '\nПароль: ' + pass.value;
    out.replaceChildren(h('div', { class: 'notice' }, 'Готово! Передайте человеку эти данные для входа в приложение:'),
      h('div', { class: 'secret' }, h('code', { class: 'mono', style: 'white-space:pre' }, creds), h('button', { class: 'btn small', onclick: () => copy(creds) }, 'Копировать')),
      h('div', { class: 'muted' }, 'Пароль больше нигде не показывается. Пользователь может сменить его в профиле приложения.'));
    done && done();
  });
  username.focus();
}

async function userModal(id, done) {
  const u = await guard(() => api('/admin/users/' + id));
  if (!u) return;
  const mine = u.id === state.me.id;
  const canManage = state.me.role === 'owner' || (u.role === 'user');
  const body = h('div');
  const m = modal(u.display_name, body, { head: avatar(u, 54), width: 680 });
  const refresh = async () => { m.close(); await userModal(id, done); done && done(); };

  body.append(h('dl', { class: 'kv' },
    h('dt', null, 'Логин'), h('dd', null, '@' + u.username), h('dt', null, 'Роль'), h('dd', null, ROLE[u.role] || u.role),
    h('dt', null, 'Статус'), h('dd', null, u.is_active ? 'Активен' : 'Отключён'),
    h('dt', null, 'Баланс'), h('dd', null, money(u.balance_minor)), h('dt', null, 'Номер счёта'), h('dd', { class: 'mono' }, u.account_number || '—'),
    h('dt', null, 'Создан'), h('dd', null, when(u.created_at)), h('dt', null, 'Последний вход'), h('dd', null, when(u.last_login_at))));
  if (!canManage && !mine) { body.append(h('div', { class: 'notice warn', style: 'margin-top:14px' }, 'Этим пользователем может управлять только владелец.')); return; }

  // имя
  const nameIn = h('input', { type: 'text', value: u.display_name });
  body.append(h('div', { class: 'sect' }, h('h3', null, 'Имя для показа'), h('div', { class: 'row', style: 'flex-wrap:nowrap' }, nameIn,
    h('button', { class: 'btn', onclick: () => guard(async () => { await api('/admin/users/' + id, { method: 'PATCH', body: { display_name: nameIn.value.trim() } }); toast('Сохранено'); await refresh(); }) }, 'Сохранить'))));

  // роль
  if (state.me.role === 'owner' && !mine) {
    const sel = h('select', null, ['user', 'administrator', 'owner'].map((r) => h('option', { value: r, selected: r === u.role }, ROLE[r])));
    body.append(h('div', { class: 'sect' }, h('h3', null, 'Роль'), h('div', { class: 'row', style: 'flex-wrap:nowrap' }, sel,
      h('button', { class: 'btn', onclick: () => guard(async () => { if (sel.value === 'owner' && !confirm('Сделать этого человека ВЛАДЕЛЬЦЕМ? Он получит полный доступ ко всему.')) return; await api('/admin/users/' + id, { method: 'PATCH', body: { role: sel.value } }); toast('Роль изменена'); await refresh(); }) }, 'Применить'))));
  }

  // баланс
  const amt = h('input', { type: 'text', placeholder: '+50 или -20', inputmode: 'decimal' });
  const why = h('input', { type: 'text', placeholder: 'Причина (попадёт в историю)' });
  if (!mine) body.append(h('div', { class: 'sect' }, h('h3', null, 'Начислить или списать F-Bucks'), h('div', { class: 'two' }, amt, why),
    h('div', { class: 'row end', style: 'margin-top:10px' }, h('button', { class: 'btn', onclick: () => guard(async () => {
      const v = parseMoney(amt.value); if (!v) throw new Error('Введите сумму, например 50 или -20.'); if (!why.value.trim()) throw new Error('Укажите причину.');
      const r = await api('/admin/users/' + id + '/balance', { method: 'POST', body: { amount_minor: v, reason: why.value.trim() } });
      toast('Новый баланс: ' + money(r.balance_minor)); await refresh(); }) }, 'Применить'))));

  // пароль
  if (!mine) {
    const pw = h('input', { type: 'text', value: genPassword(), class: 'mono' });
    const res = h('div');
    body.append(h('div', { class: 'sect' }, h('h3', null, 'Сбросить пароль'), h('div', { class: 'row', style: 'flex-wrap:nowrap' }, pw,
      h('button', { class: 'btn', onclick: () => guard(async () => { await api('/admin/users/' + id + '/password', { method: 'POST', body: { new_password: pw.value } });
        res.replaceChildren(h('div', { class: 'notice' }, 'Пароль изменён, все входы этого человека закрыты. Передайте ему новый пароль: ', h('b', { class: 'mono' }, pw.value))); }) }, 'Сбросить')), res));
  }

  // действия
  const actions = h('div', { class: 'row' });
  if (u.avatar_version > 0 && !mine) actions.append(h('button', { class: 'btn', onclick: () => guard(async () => { await api('/admin/users/' + id + '/avatar', { method: 'DELETE' }); toast('Аватарка удалена'); await refresh(); }) }, 'Убрать аватарку'));
  if (!mine) actions.append(u.is_active
    ? h('button', { class: 'btn danger', onclick: () => guard(async () => { if (!confirm('Отключить ' + u.display_name + '? Он не сможет войти в приложение.')) return; await api('/admin/users/' + id, { method: 'PATCH', body: { is_active: false } }); toast('Отключён'); await refresh(); }) }, 'Отключить доступ')
    : h('button', { class: 'btn ok', onclick: () => guard(async () => { await api('/admin/users/' + id, { method: 'PATCH', body: { is_active: true } }); toast('Включён'); await refresh(); }) }, 'Вернуть доступ'));
  if (actions.children.length) body.append(h('div', { class: 'sect' }, actions));

  // последние операции
  const tx = await api('/admin/transactions?limit=8&user_id=' + id).catch(() => []);
  body.append(h('div', { class: 'sect' }, h('h3', null, 'Последние операции'), tx.length
    ? h('div', { class: 'table-wrap' }, h('table', { style: 'min-width:0' }, h('tbody', null, tx.map((t) => {
      const out = t.sender.id === id;
      return h('tr', null, h('td', null, when(t.created_at)), h('td', null, out ? '→ ' + t.recipient.name : '← ' + t.sender.name), h('td', { class: 'muted' }, t.comment),
        h('td', { class: 'num ' + (out ? 'neg' : 'pos') }, (out ? '−' : '+') + money(t.amount_minor)));
    }))))
    : h('div', { class: 'muted' }, 'Операций пока нет')));
}

// ---------------------------------------------------------------- заявки
PAGES.requests = async (main) => {
  let tab = 'pending';
  const list = h('div');
  const rowFor = (r, load) => {
    const buttons = tab === 'pending'
      ? [h('button', { class: 'btn small ok', onclick: () => guard(async () => { await api('/admin/requests/' + r.id + '/approve', { method: 'POST', body: {} }); toast('Одобрено — аккаунт создан'); await load(); }) }, 'Одобрить'),
         h('button', { class: 'btn small danger', onclick: () => guard(async () => { await api('/admin/requests/' + r.id + '/reject', { method: 'POST' }); toast('Отклонено'); await load(); }) }, 'Отклонить')]
      : [h('span', { class: 'badge ' + (r.status === 'approved' ? 'ok' : 'bad') }, r.status === 'approved' ? 'Одобрена' : 'Отклонена')];
    return h('tr', null,
      h('td', null, h('b', null, r.display_name), h('div', { class: 'muted' }, '@' + r.username)),
      h('td', null, r.message || h('span', { class: 'muted' }, '—')),
      h('td', null, when(r.created_at)),
      h('td', null, h('div', { class: 'row end' }, buttons)));
  };
  const load = async () => {
    const rows = await api('/admin/requests?status=' + tab);
    if (tab === 'pending') setPending(rows.length);
    if (!rows.length) { list.replaceChildren(h('div', { class: 'card empty' }, tab === 'pending' ? 'Новых заявок нет 🎉' : 'Пусто')); return; }
    list.replaceChildren(h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, h('th', null, 'Кто'), h('th', null, 'Сообщение'), h('th', null, 'Подана'), h('th', null, ''))),
      h('tbody', null, rows.map((r) => rowFor(r, load))))));
  };
  const tabs = h('div', { class: 'tabs' }, [['pending', 'Ожидают'], ['approved', 'Одобренные'], ['rejected', 'Отклонённые']].map(([id, label]) =>
    h('button', { class: id === tab ? 'on' : '', onclick: (e) => { tab = id; tabs.querySelectorAll('button').forEach((b) => b.classList.remove('on')); e.target.classList.add('on'); guard(load); } }, label)));
  main.replaceChildren(head('Заявки на регистрацию', 'Появляются, когда включён режим «по одобрению»'), tabs, list);
  await load();
};

// ---------------------------------------------------------------- приглашения
PAGES.invites = async (main) => {
  const count = h('input', { type: 'number', min: 1, max: 50, value: 1 });
  const uses = h('input', { type: 'number', min: 1, max: 1000, value: 1 });
  const days = h('input', { type: 'number', min: 1, max: 365, value: 7 });
  const bal = h('input', { type: 'text', value: '0', inputmode: 'decimal' });
  const note = h('input', { type: 'text', placeholder: 'Для кого (необязательно)' });
  const fresh = h('div'), table = h('div');
  const load = async () => {
    const rows = await api('/admin/invites');
    const STATE = { active: ['ok', 'Действует'], used: ['', 'Использован'], expired: ['warn', 'Истёк'], revoked: ['bad', 'Отозван'] };
    table.replaceChildren(rows.length ? h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Код', 'Заметка', 'Использован', 'Бонус', 'Действует до', 'Статус', ''].map((t) => h('th', null, t)))),
      h('tbody', null, rows.map((i) => h('tr', null, h('td', { class: 'mono' }, i.code), h('td', null, i.note || h('span', { class: 'muted' }, '—')),
        h('td', null, i.uses + ' / ' + i.max_uses), h('td', null, i.initial_balance_minor ? money(i.initial_balance_minor) : '—'), h('td', null, when(i.expires_at)),
        h('td', null, h('span', { class: 'badge ' + STATE[i.state][0] }, STATE[i.state][1])),
        h('td', { class: 'row end' }, i.state === 'active' ? [h('button', { class: 'btn small', onclick: () => copy(i.code) }, 'Копировать'),
          h('button', { class: 'btn small danger', onclick: () => guard(async () => { await api('/admin/invites/' + i.id + '/revoke', { method: 'POST' }); await load(); }) }, 'Отозвать')] : null))))))
      : h('div', { class: 'card empty' }, 'Приглашений ещё нет'));
  };
  const create = h('button', { class: 'btn primary', onclick: () => guard(async () => {
    const initial = parseMoney(bal.value); if (Number.isNaN(initial) || initial < 0) throw new Error('Введите корректную сумму бонуса.');
    const made = await api('/admin/invites', { method: 'POST', body: { count: +count.value, max_uses: +uses.value, expires_in_days: +days.value, initial_balance_minor: initial, note: note.value.trim() } });
    fresh.replaceChildren(h('div', { class: 'notice' }, 'Новые коды (отправьте человеку — в приложении: «У меня есть приглашение»):'),
      ...made.map((i) => secretBox(i.code)),
      made.length > 1 ? h('button', { class: 'btn small', onclick: () => copy(made.map((i) => i.code).join('\n')) }, 'Копировать все') : null);
    await load(); }) }, 'Создать');
  main.replaceChildren(head('Приглашения', 'Код вида VINC-XXXX-XXXX-XXXX. Человек вводит его при регистрации в приложении'),
    h('div', { class: 'card', style: 'margin-bottom:16px' },
      h('div', { class: 'two' }, field('Сколько кодов создать', count), field('Сколько раз можно использовать каждый', uses, '1 = одноразовый; больше — общий код для компании')),
      h('div', { class: 'two' }, field('Действует дней', days), field('Бонус F-Bucks при регистрации', bal, 'Если 0 — берётся общий бонус из настроек')),
      field('Заметка', note), h('div', { class: 'row end' }, create), fresh), table);
  await load();
};

// ---------------------------------------------------------------- операции и журнал
PAGES.transactions = async (main) => {
  const rows = await api('/admin/transactions?limit=300');
  main.replaceChildren(head('Операции', 'Последние 300 переводов и начислений'), rows.length
    ? h('div', { class: 'table-wrap' }, h('table', null, h('thead', null, h('tr', null, h('th', null, 'Когда'), h('th', null, 'От'), h('th', null, 'Кому'), h('th', null, 'Комментарий'), h('th', { class: 'num' }, 'Сумма'))),
      h('tbody', null, rows.map((t) => h('tr', null, h('td', null, when(t.created_at)), h('td', null, t.sender.name), h('td', null, t.recipient.name), h('td', { class: 'muted' }, t.comment), h('td', { class: 'num' }, money(t.amount_minor)))))))
    : h('div', { class: 'card empty' }, 'Операций пока нет'));
};
PAGES.audit = async (main) => {
  const rows = await api('/admin/audit?limit=300');
  main.replaceChildren(head('Журнал действий', 'Кто и что менял на сервере'), h('div', { class: 'table-wrap' }, h('table', null,
    h('thead', null, h('tr', null, ['Когда', 'Кто', 'Действие', 'Подробности'].map((t) => h('th', null, t)))),
    h('tbody', null, rows.map((a) => h('tr', null, h('td', null, when(a.created_at)), h('td', null, '@' + a.actor), h('td', null, ACTION[a.action] || a.action), h('td', { class: 'muted mono', style: 'font-size:12px;word-break:break-all' }, a.details)))))));
};

// ---------------------------------------------------------------- настройки
PAGES.settings = async (main) => {
  const [s, o] = await Promise.all([api('/admin/settings'), api('/admin/overview')]);
  let mode = s.registration_mode;
  const MODES = [
    ['invite', 'По приглашениям', 'Зарегистрироваться можно только с кодом приглашения. Самый безопасный вариант.'],
    ['approval', 'По одобрению', 'Любой может подать заявку; вы подтверждаете её на вкладке «Заявки». Код приглашения даёт мгновенный доступ.'],
    ['closed', 'Закрыта', 'Самостоятельная регистрация выключена. Пользователей создаёте только вы.'],
  ];
  const box = h('div');
  const draw = () => box.replaceChildren(...MODES.map(([id, title, desc]) => h('label', { class: 'choice' + (mode === id ? ' sel' : ''), onclick: () => { mode = id; draw(); } },
    h('input', { type: 'radio', name: 'mode', checked: mode === id }), h('div', null, h('b', null, title), h('div', { class: 'muted' }, desc)))));
  draw();
  const bonus = h('input', { type: 'text', value: String(s.registration_bonus_minor / 100), inputmode: 'decimal', style: 'max-width:200px' });
  const backup = h('div', { class: 'card', style: 'margin-top:14px' }, h('h2', null, 'Резервная копия'),
    h('p', { class: 'muted', style: 'margin-top:0' }, 'Вся база (пользователи, балансы, аватарки) — один файл. Делайте копию регулярно и храните не только на сервере.'),
    state.me.role === 'owner' && o.server.database === 'sqlite'
      ? h('button', { class: 'btn', onclick: () => guard(async () => {
        const r = await api('/admin/backup', { raw: true });
        if (!r.ok) throw new Error(errText(await r.json().catch(() => null), r.status));
        const url = URL.createObjectURL(await r.blob()); const a = h('a', { href: url, download: 'fbank-backup-' + new Date().toISOString().slice(0, 10) + '.db' });
        document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 5000); toast('Копия скачана'); }) }, '⬇ Скачать копию базы')
      : h('div', { class: 'muted' }, o.server.database === 'sqlite' ? 'Скачать копию может только владелец.' : 'Для PostgreSQL используйте pg_dump.'));
  main.replaceChildren(head('Настройки', 'Правила регистрации и обслуживание'),
    h('div', { class: 'card' }, h('h2', null, 'Как люди регистрируются'), box,
      field('Общий бонус новичкам (F-Bucks)', bonus, 'Начисляется при регистрации и одобрении заявки, если у приглашения не задан свой бонус'),
      h('div', { class: 'row end' }, h('button', { class: 'btn primary', onclick: () => guard(async () => {
        const b = parseMoney(bonus.value); if (Number.isNaN(b) || b < 0) throw new Error('Введите корректную сумму.');
        await api('/admin/settings', { method: 'PUT', body: { registration_mode: mode, registration_bonus_minor: b } }); toast('Настройки сохранены'); }) }, 'Сохранить'))),
    backup);
};

// ---------------------------------------------------------------- запуск
async function boot() {
  try {
    state.me = await api('/users/me');
    if (!['owner', 'administrator'].includes(state.me.role)) throw new ApiError('Нужны права администратора.', 403);
  } catch (e) { if (e.status !== 401) signOut(e.message); return; }
  renderShell();
  api('/admin/requests?status=pending').then((r) => setPending(r.length)).catch(() => {});
  route();
}
window.addEventListener('hashchange', route);
if (state.token) boot(); else renderLogin();
