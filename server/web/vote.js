// "Quale dei due?": the page a friend opens from a link. No account and nothing of the closet but the
// two outfits of the link, whose token is after the # (so it is never in the server's logs).

const IT = (navigator.language || 'it').toLowerCase().startsWith('it');
const EN = {
  'Quale dei due?': 'Which of the two?',
  'Tocca quello che preferisci.': 'Tap the one you like best.',
  'Scelgo questo': 'I pick this one', 'Hai scelto questo': 'You picked this one', 'Scelgo questo, invece': 'I pick this one instead',
  'Outfit': 'Outfit', 'Grazie, il tuo voto è arrivato.': 'Thanks, your vote is in.',
  '1 voto': '1 vote', 'voti': 'votes', 'Si può votare fino al': 'Voting is open until',
  'Questo link non è più valido.': 'This link is no longer valid.',
  'Chi te lo ha mandato può fartene uno nuovo.': 'Whoever sent it can make you a new one.',
  'Il server non risponde: riprova tra poco.': 'The server is not answering: try again in a while.',
  'Riprova': 'Try again', 'Troppe richieste: riprova tra un minuto.': 'Too many requests: try again in a minute.',
  'Questo sondaggio ha già tutti i voti che può avere.': 'This poll already has all the votes it can take.',
};
const t = (text) => (IT ? text : EN[text] ?? text);

function h(tag, attrs = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const child of children.flat(Infinity)) {
    if (child === null || child === undefined || child === false) continue;
    el.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return el;
}

const root = document.getElementById('vote');
const token = location.hash.slice(1);
const state = { poll: null, busy: false, error: '' };

/** Who votes: a name made up for this browser, so that a second tap changes the vote and does not add one. */
function voter() {
  let id = null;
  try { id = localStorage.getItem('sw-voter'); } catch { /* private window */ }
  if (!id || !/^[A-Za-z0-9-]{8,64}$/.test(id)) {
    id = [...crypto.getRandomValues(new Uint8Array(16))].map((n) => n.toString(16).padStart(2, '0')).join('');
    try { localStorage.setItem('sw-voter', id); } catch { /* for this page only */ }
  }
  return id;
}
const me = voter();

async function ask(method, body) {
  const res = await fetch(`/api/vote/${encodeURIComponent(token)}${method === 'GET' ? `?voter=${me}` : ''}`, {
    method,
    headers: body ? { 'content-type': 'application/json' } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = (res.headers.get('content-type') ?? '').includes('json') ? await res.json() : null;
  if (!res.ok) {
    const error = new Error(res.status === 429 ? t('Troppe richieste: riprova tra un minuto.') : t(data?.error ?? 'Il server non risponde: riprova tra poco.'));
    error.status = res.status;
    throw error;
  }
  return data;
}

function gone(title, text, retry) {
  document.title = 'ShadowWear';
  root.replaceChildren(
    h('div', { class: 'vote-head' }, h('img', { src: 'icon.png', alt: '' }), 'ShadowWear'),
    h('div', { class: 'empty' }, h('h2', {}, title), h('p', {}, text),
      retry ? h('button', { class: 'btn', onclick: start }, t('Riprova')) : null));
}

async function vote(choice) {
  if (state.busy || state.poll.voted === choice) return;
  state.busy = true;
  state.error = '';
  draw();
  try {
    state.poll = await ask('POST', { choice, voter: me });
  } catch (error) {
    if (error.status === 404) return gone(t('Questo link non è più valido.'), t('Chi te lo ha mandato può fartene uno nuovo.'));
    state.error = error.message;
  }
  state.busy = false;
  draw();
}

function side(key, letter) {
  const poll = state.poll;
  const data = poll[key];
  const mine = poll.voted === key;
  const pieces = data.pieces ?? [];
  const stage = h('div', { class: `vote-stage ${pieces.length > 2 ? 'many' : ''}` }, pieces.map((piece) => (piece.photo
    ? h('img', { src: `/api/vote/${encodeURIComponent(token)}/photo/${piece.photo}`, alt: piece.name || '', class: piece.cutout ? 'cut' : 'whole', loading: 'lazy' })
    : h('div', { class: 'word' }, piece.name || '·'))));
  return h('div', { class: `vote-side ${mine ? 'mine' : ''}` },
    h('div', { class: 'letter' }, letter),
    stage,
    h('div', { class: 'name' }, data.name || `${t('Outfit')} ${letter}`),
    h('button', { class: `btn ${mine || poll.voted ? '' : 'primary'}`, disabled: state.busy || mine, onclick: () => vote(key) },
      t(mine ? 'Hai scelto questo' : poll.voted ? 'Scelgo questo, invece' : 'Scelgo questo')));
}

function draw() {
  const poll = state.poll;
  const question = poll.question || t('Quale dei due?');
  document.title = `${question} · ShadowWear`;
  const votes = poll.votes;
  const total = votes ? votes.a + votes.b : 0;
  const share = total ? Math.round((votes.a / total) * 100) : 50;
  const bar = h('i', {});
  bar.style.width = `${share}%`;
  const until = new Date(poll.expires).toLocaleDateString(IT ? 'it-IT' : 'en-GB', { day: 'numeric', month: 'long' });
  root.replaceChildren(...[
    h('div', { class: 'vote-head' }, h('img', { src: 'icon.png', alt: '' }), 'ShadowWear'),
    h('h1', {}, question),
    h('p', { class: 'lead' }, t(poll.voted ? 'Grazie, il tuo voto è arrivato.' : 'Tocca quello che preferisci.')),
    h('div', { class: 'vote-sides' }, side('a', 'A'), side('b', 'B')),
    state.error ? h('div', { class: 'error', role: 'alert' }, state.error) : null,
    votes ? h('div', { class: 'vote-result' },
      h('div', { class: 'row' }, h('span', {}, 'A ', h('strong', {}, `${share}%`)), h('span', { class: 'sub small' }, total === 1 ? t('1 voto') : `${total} ${t('voti')}`), h('span', {}, h('strong', {}, `${100 - share}%`), ' B')),
      h('div', { class: 'votebar' }, bar)) : null,
    h('p', { class: 'vote-foot' }, `${t('Si può votare fino al')} ${until}.`),
  ].filter(Boolean));
}

async function start() {
  if (!/^[A-Za-z0-9_-]{22}$/.test(token)) return gone(t('Questo link non è più valido.'), t('Chi te lo ha mandato può fartene uno nuovo.'));
  try {
    state.poll = await ask('GET');
    draw();
  } catch (error) {
    if (error.status === 404) gone(t('Questo link non è più valido.'), t('Chi te lo ha mandato può fartene uno nuovo.'));
    else gone(error.message, '', true);
  }
}

window.addEventListener('hashchange', () => location.reload());
start();
