// "Quale dei due?": two outfits and a link for a friend to say which one. The friend has no account:
// whoever has the link (its token) sees the two outfits as they were when the link was made, and
// votes once. Kept in polls.json, apart from the closet; a poll lasts a week.

import { randomBytes, randomUUID } from 'node:crypto';
import { promises as fs } from 'node:fs';
import path from 'node:path';
import { isID, isPhotoName, isoNow } from './store.js';

export const POLL_DAYS = 7;
export const MAX_POLLS = 30;
export const MAX_PIECES = 12;
export const MAX_VOTERS = 300;
const TOKEN = /^[A-Za-z0-9_-]{22}$/;
const VOTER = /^[A-Za-z0-9-]{8,64}$/;

export class PollError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

const text = (value, limit) => (typeof value === 'string' ? value.trim().slice(0, limit) : '');

export class Polls {
  constructor(dir) {
    this.file = path.join(dir, 'polls.json');
    this.polls = [];
    this.writing = Promise.resolve();
  }

  async open() {
    try {
      const raw = JSON.parse(await fs.readFile(this.file, 'utf8'));
      if (Array.isArray(raw)) this.polls = raw.filter((p) => p && typeof p.token === 'string' && p.a && p.b);
    } catch {
      // No polls yet, or a file that does not read: start with none.
    }
    return this;
  }

  save() {
    this.writing = this.writing.then(async () => {
      const tmp = `${this.file}.tmp`;
      await fs.writeFile(tmp, JSON.stringify(this.polls, null, 1));
      await fs.rename(tmp, this.file);
    });
    return this.writing;
  }

  /** Drops the polls that are over. Returns whether any was dropped. */
  prune(now = Date.now()) {
    const before = this.polls.length;
    this.polls = this.polls.filter((p) => Date.parse(p.expires) > now);
    return this.polls.length !== before;
  }

  /** One side as it is now in the closet: its name, the ids, and each piece with its name and cover photo. */
  side(input, store) {
    const ids = Array.isArray(input?.items) ? input.items.filter(isID).slice(0, MAX_PIECES) : [];
    const pieces = [];
    const items = [];
    for (const id of ids) {
      const item = store.get('items', id);
      if (!item) continue;
      const cover = (item.photos ?? [])[0];
      const cutout = cover && cover.hasCutout && cover.showCutout !== false;
      items.push(item.id);
      pieces.push({
        name: text(item.name, 80),
        category: typeof item.category === 'string' ? item.category.slice(0, 20) : 'other',
        photo: cover && isID(cover.id) ? `${String(cover.id).toUpperCase()}.${cutout ? 'png' : 'jpg'}` : null,
        cutout: Boolean(cutout),
      });
    }
    if (!pieces.length) throw new PollError(400, 'Scegli due outfit con almeno un capo ciascuno.');
    return { name: text(input?.name, 80), items, pieces };
  }

  make(input, store, now = Date.now()) {
    this.prune(now);
    if (this.polls.length >= MAX_POLLS) throw new PollError(409, 'Hai troppi «Quale dei due?» aperti: eliminane uno.');
    const poll = {
      id: randomUUID().toUpperCase(),
      token: randomBytes(16).toString('base64url'),
      question: text(input?.question, 140),
      a: this.side(input?.a, store),
      b: this.side(input?.b, store),
      votes: { a: 0, b: 0 },
      voters: {},
      created: isoNow(now),
      expires: isoNow(now + POLL_DAYS * 86_400_000),
    };
    this.polls.push(poll);
    return poll;
  }

  /** The poll of a link, when it is still open. */
  find(token, now = Date.now()) {
    if (typeof token !== 'string' || !TOKEN.test(token)) return null;
    const poll = this.polls.find((p) => p.token === token);
    return poll && Date.parse(poll.expires) > now ? poll : null;
  }

  remove(id) {
    const before = this.polls.length;
    this.polls = this.polls.filter((p) => p.id !== String(id).toUpperCase());
    return this.polls.length !== before;
  }

  /** A vote: one for each voter (a browser), who can change their mind. Returns the poll. */
  vote(token, choice, voter, now = Date.now()) {
    const poll = this.find(token, now);
    if (!poll) throw new PollError(404, 'Questo link non è più valido.');
    if (choice !== 'a' && choice !== 'b') throw new PollError(400, 'Scegli uno dei due.');
    if (typeof voter !== 'string' || !VOTER.test(voter)) throw new PollError(400, 'Richiesta non valida.');
    const before = poll.voters[voter];
    if (!before && Object.keys(poll.voters).length >= MAX_VOTERS) throw new PollError(409, 'Questo sondaggio ha già tutti i voti che può avere.');
    if (before === choice) return poll;
    if (before) poll.votes[before] = Math.max(0, poll.votes[before] - 1);
    poll.voters[voter] = choice;
    poll.votes[choice] += 1;
    return poll;
  }

  /** Whether a photo is one of a poll's: only those are shown to who has the link. */
  hasPhoto(poll, name) {
    if (!isPhotoName(name)) return false;
    const wanted = name.toUpperCase();
    return [...poll.a.pieces, ...poll.b.pieces].some((p) => p.photo && p.photo.toUpperCase() === wanted);
  }

  /** The photo files of the open polls: kept while they are open, even when the piece is deleted. */
  photoNames() {
    return this.polls.flatMap((p) => [...p.a.pieces, ...p.b.pieces].map((piece) => piece.photo).filter(Boolean));
  }

  /** What whoever has the link sees: the two outfits; the votes only once they have voted. */
  forVoter(poll, voter) {
    const mine = typeof voter === 'string' ? poll.voters[voter] ?? null : null;
    const side = (s) => ({ name: s.name, pieces: s.pieces });
    return { question: poll.question, a: side(poll.a), b: side(poll.b), expires: poll.expires, voted: mine, votes: mine ? poll.votes : null };
  }

  /** What the owner sees: everything but who voted. */
  forOwner(poll) {
    const { voters, ...rest } = poll;
    return rest;
  }
}
