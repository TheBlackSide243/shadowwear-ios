// What the site works out from the closet, the same way the iPhone app does: the ideas of the day,
// the suitcase, what to wash, the change of season, the clear-out and the numbers.
// Only functions of their arguments (no page, no network), so they are tested with node.

export const up = (id) => String(id).toUpperCase();

// ---------- days ----------

export function dayKey(date) {
  const p = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${p(date.getMonth() + 1)}-${p(date.getDate())}`;
}

export function fromKey(key) {
  const [y, m, d] = String(key).split('-').map(Number);
  return new Date(y, m - 1, d);
}

export function addDays(date, n) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() + n);
}

/** Whole days from the day `key` to `today` (0 for today, 1 for yesterday). */
export function dayDistance(key, today) {
  const from = fromKey(key);
  if (Number.isNaN(from.getTime())) return null;
  const to = new Date(today.getFullYear(), today.getMonth(), today.getDate());
  return Math.round((to - from) / 86_400_000);
}

// ---------- pieces ----------

export const CATEGORY_ORDER = ['top', 'bottom', 'dress', 'outerwear', 'shoes', 'bag', 'accessory', 'ski', 'other'];

/** Kept apart from the everyday closet: the ski gear has its own section, and the ideas of the day,
 * the laundry, the change of season and the clear-out leave it alone. */
export const apart = (item) => item.category === 'ski';

/** The filter of the grids: a kind shows its pieces; no kind shows the everyday closet. */
export const showsKind = (kind, item) => (kind ? item.category === kind : !apart(item));
export const SEASONS = ['spring', 'summer', 'autumn', 'winter'];

/** How warm a piece is (0 light, 1 medium, 2 warm): what was chosen, or coats warm and the rest in between. */
export function warmthOf(item) {
  return typeof item.warmth === 'number' ? item.warmth : (item.category === 'outerwear' ? 2 : 1);
}

/** The seasons a piece is for: the ones chosen, or from how warm it is. */
export function seasonsOf(item) {
  const chosen = (item.seasons ?? []).filter((s) => SEASONS.includes(s));
  if (chosen.length) return new Set(chosen);
  const warmth = warmthOf(item);
  if (warmth === 0) return new Set(['spring', 'summer']);
  if (warmth === 2) return new Set(['autumn', 'winter']);
  return new Set(SEASONS);
}

export function seasonOf(date, south = false) {
  const month = date.getMonth() + 1;
  const north = month >= 3 && month <= 5 ? 'spring' : month >= 6 && month <= 8 ? 'summer' : month >= 9 && month <= 11 ? 'autumn' : 'winter';
  return south ? { spring: 'autumn', summer: 'winter', autumn: 'spring', winter: 'summer' }[north] : north;
}

// ---------- weather ----------

/** What a day feels like in the hours spent out: mostly the highest temperature. */
export function band(conditions) {
  const day = conditions.high * 0.7 + conditions.low * 0.3;
  if (day < 9) return 'cold';
  if (day < 17) return 'cool';
  if (day < 25) return 'mild';
  return 'hot';
}

export const rainy = (conditions) => (conditions.rain ?? 0) >= 50;

/** The forecast of a day as conditions, when its temperatures are known. */
export function conditionsOf(day) {
  return typeof day?.high === 'number' && typeof day?.low === 'number' ? { high: day.high, low: day.low, rain: day.rain ?? 0 } : null;
}

// ---------- the diary ----------

/** The days each piece was worn: id → Set of days. */
export function wornDays(wears) {
  const out = new Map();
  for (const wear of wears) for (const id of wear.items ?? []) {
    const k = up(id);
    if (!out.has(k)) out.set(k, new Set());
    out.get(k).add(wear.day);
  }
  return out;
}

/** The last day each piece was worn: id → day. */
export function lastWorn(wears) {
  const out = new Map();
  for (const wear of wears) for (const id of wear.items ?? []) {
    const k = up(id);
    if ((out.get(k) ?? '') < wear.day) out.set(k, wear.day);
  }
  return out;
}

/** Liked minus not liked, for each piece. */
export function affinity(wears) {
  const out = new Map();
  for (const wear of wears) {
    if (!wear.rating) continue;
    for (const id of wear.items ?? []) out.set(up(id), (out.get(up(id)) ?? 0) + (wear.rating > 0 ? 1 : -1));
  }
  return out;
}

// ---------- washing ----------

const WASH_EVERY = { top: 2, dress: 2, bottom: 4, outerwear: 12 };

/** Wears between two washes: the piece's own, or the usual for its kind; null for what is not washed. */
export function washEvery(item) {
  if (typeof item.washEvery === 'number') return item.washEvery > 0 ? item.washEvery : null;
  return WASH_EVERY[item.category] ?? null;
}

/** Days a piece was worn after its last wash (each day once). */
export function wearsSinceWash(item, wears) {
  const since = item.washed ? dayKey(new Date(item.washed)) : '';
  const k = up(item.id);
  return new Set(wears.filter((w) => w.day > since && (w.items ?? []).some((i) => up(i) === k)).map((w) => w.day)).size;
}

/** The pieces to wash, the most worn first. */
export function laundry(items, wears) {
  return items
    .map((item) => ({ item, times: wearsSinceWash(item, wears), every: washEvery(item) }))
    .filter((e) => e.every !== null && e.times >= e.every)
    .sort((a, b) => b.times - a.times);
}

// ---------- seasons ----------

/** What to put away and what to bring out for the season of `date` and the one a month later. */
export function seasonSwap(items, date = new Date(), south = false) {
  const now = seasonOf(date, south);
  const wanted = new Set([now, seasonOf(addDays(date, 30), south)]);
  const inSeason = (item) => [...seasonsOf(item)].some((s) => wanted.has(s));
  return {
    season: now,
    // The ski gear is kept apart: it is not the season that puts it away.
    putAway: items.filter((i) => !apart(i) && !i.stored && !inSeason(i)),
    bringOut: items.filter((i) => !apart(i) && i.stored && inSeason(i)),
  };
}

// ---------- clear-out ----------

/** The pieces not worn for `months` (or never, after `months` in the closet), the oldest first.
 * Pieces put away, pieces kept recently and the ski gear (worn a week a year) are left out. */
export function clearOut(items, wears, months, today = new Date()) {
  const limit = new Date(today.getFullYear(), today.getMonth() - months, today.getDate());
  const limitKey = dayKey(limit);
  const last = lastWorn(wears);
  const days = wornDays(wears);
  return items.flatMap((item) => {
    if (item.stored || apart(item)) return [];
    if (item.keepUntil && new Date(item.keepUntil) > today) return [];
    const day = last.get(up(item.id));
    if (day) {
      if (!(day < limitKey)) return [];
    } else if (!(new Date(item.created ?? 0) < limit)) return [];
    return [{ item, lastWorn: day ?? null, times: days.get(up(item.id))?.size ?? 0 }];
  }).sort((a, b) => (a.lastWorn ?? '').localeCompare(b.lastWorn ?? ''));
}

// ---------- the idea of the day ----------

/** A small random generator that gives the same numbers for the same seed, so the idea of the day
 * stays put until another one is asked for. */
export function seeded(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4_294_967_296;
  };
}

/** The seed for a day: the same all day long, different the next. */
export function seedFor(text, shuffle = 0) {
  let hash = 2_166_136_261;
  for (let i = 0; i < text.length; i += 1) hash = Math.imul(hash ^ text.charCodeAt(i), 16_777_619);
  return (hash + Math.imul(shuffle, 0x9e3779b9)) >>> 0;
}

const NEUTRALS = new Set(['black', 'white', 'grey', 'beige', 'brown', 'navy']);

/** Something for the body and the legs: a dress, or a top with a bottom. */
export function wearable(pieces) {
  const kinds = new Set(pieces.map((p) => p.category));
  return kinds.has('dress') || (kinds.has('top') && kinds.has('bottom'));
}

/** How much the main colors fight: two strong colors that are not the same (denim goes with anything). */
export function clash(pieces) {
  const strong = new Set(pieces
    .filter((p) => ['top', 'bottom', 'dress', 'outerwear'].includes(p.category))
    .map((p) => p.colors?.[0])
    .filter((c) => c && !NEUTRALS.has(c) && c !== 'blue' && c !== 'lightblue'));
  return strong.size > 1 ? (strong.size - 1) * 1.2 : 0;
}

function pieceScore(item, ctx) {
  let s = 0;
  const k = up(item.id);
  // Waiting for a wash: only if nothing else will do.
  if (ctx.dirty.has(k)) s -= 2.5;
  // Liked days lift a piece, days not liked lower it (a little each, up to a point).
  s += Math.max(-3, Math.min(3, ctx.affinity.get(k) ?? 0)) * 0.25;
  if (ctx.band) {
    const warmth = warmthOf(item);
    if ((ctx.band === 'cold' && warmth === 2) || (ctx.band === 'hot' && warmth === 0)) s += 1;
    else if ((ctx.band === 'cold' && warmth === 0) || (ctx.band === 'hot' && warmth === 2)) s -= 1.5;
    else if (ctx.band === 'cool' && warmth === 0) s -= 0.5;
    else if (ctx.band === 'mild' && warmth === 2) s -= 0.7;
  }
  const day = ctx.lastWorn.get(k);
  const gap = day ? dayDistance(day, ctx.today) : null;
  if (gap === null) s += 0.4; // never worn: give it a go
  else if (gap < 2) s -= 2;
  else if (gap < 4) s -= 1;
  else if (gap < 8) s -= 0.4;
  else s += 0.2;
  if (item.favorite) s += 0.3;
  // Near the face, a color that suits the person is a little better and one that does not a little worse.
  const color = item.colors?.[0];
  if (color && NEAR_FACE.includes(item.category)) {
    if (ctx.good?.has(color)) s += 0.3;
    else if (ctx.avoid?.has(color)) s -= 0.3;
  }
  return s;
}

/** How good the pieces are for today: higher is better, around 0 is fine. */
export function outfitScore(pieces, ctx) {
  if (!pieces.length) return -10;
  let total = pieces.reduce((sum, p) => sum + pieceScore(p, ctx), 0) / pieces.length;
  const coat = pieces.some((p) => p.category === 'outerwear');
  if (ctx.band === 'cold') total += coat ? 1.5 : -3;
  else if (ctx.band === 'cool') total += coat ? 1 : -1;
  else if (ctx.band === 'mild') total += coat ? -0.5 : 0.3;
  else if (ctx.band === 'hot') total += coat ? -2.5 : 0.5;
  return total - clash(pieces);
}

function combine(items, ctx, random) {
  const pick = (category, chosen) => {
    const options = items.filter((i) => i.category === category);
    if (!options.length) return null;
    // Better pieces are likelier, but every one has a chance.
    const weights = options.map((o) => Math.exp(pieceScore(o, ctx) - clash([...chosen, o])));
    let r = random() * weights.reduce((a, b) => a + b, 0);
    for (let i = 0; i < options.length; i += 1) {
      r -= weights[i];
      if (r <= 0) return options[i];
    }
    return options[options.length - 1];
  };
  const count = (category) => items.filter((i) => i.category === category).length;
  const dresses = count('dress');
  const tops = count('top');
  const canSplit = tops > 0 && count('bottom') > 0;
  if (!dresses && !canSplit) return null;

  const chosen = [];
  const add = (category) => {
    const piece = pick(category, chosen);
    if (piece) chosen.push(piece);
  };
  if (dresses > 0 && random() < (canSplit ? dresses / (dresses + tops) : 1)) add('dress');
  else {
    add('top');
    add('bottom');
  }
  if (ctx.band === 'cold' || ctx.band === 'cool') add('outerwear');
  else if (ctx.band === 'mild') { if (random() < 0.25) add('outerwear'); }
  else if (!ctx.band && random() < 0.4) add('outerwear');
  add('shoes');
  if (random() < 0.4) add('bag');
  if (random() < 0.4) add('accessory');
  return chosen;
}

/**
 * The ideas for the day, best first: saved outfits and new combinations together. Pieces put away
 * for the season stay out; pieces to wash and the liked ones weigh in.
 */
export function suggestions({ items, outfits, wears, conditions = null, today = new Date(), seed = 1, count = 8, colors = null }) {
  // Not what is put away, and not the ski gear: it is not for every day.
  const usable = items.filter((i) => !i.stored && !apart(i));
  const byID = new Map(usable.map((i) => [up(i.id), i]));
  const ctx = {
    today,
    band: conditions ? band(conditions) : null,
    lastWorn: lastWorn(wears),
    affinity: affinity(wears),
    good: new Set(colors?.good ?? []),
    avoid: new Set(colors?.avoid ?? []),
    dirty: new Set(laundry(usable, wears).map((e) => up(e.item.id))),
  };
  const outfitLast = new Map();
  for (const wear of wears) if (wear.outfit && (outfitLast.get(up(wear.outfit)) ?? '') < wear.day) outfitLast.set(up(wear.outfit), wear.day);

  const ideas = [];
  for (const outfit of outfits) {
    const pieces = (outfit.items ?? []).map((id) => byID.get(up(id))).filter(Boolean);
    if (!pieces.length || !wearable(pieces)) continue;
    let score = outfitScore(pieces, ctx);
    if (outfit.favorite) score += 0.5;
    const day = outfitLast.get(up(outfit.id));
    const gap = day ? dayDistance(day, today) : null;
    if (gap !== null && gap < 7) score -= gap < 2 ? 3 : 1.5;
    ideas.push({ items: pieces.map((p) => p.id), outfit: outfit.id, score });
  }
  const random = seeded(seed);
  for (let i = 0; i < 24; i += 1) {
    const pieces = combine(usable, ctx, random);
    if (!pieces) break;
    ideas.push({ items: pieces.map((p) => p.id), outfit: null, score: outfitScore(pieces, ctx) });
  }
  // The same pieces only once: a saved outfit wins over the same combination made up.
  const seen = new Set();
  const unique = [];
  for (const idea of [...ideas].sort((a, b) => (Boolean(b.outfit) - Boolean(a.outfit)) || b.score - a.score)) {
    const key = idea.items.map(up).sort().join(',');
    if (seen.has(key)) continue;
    seen.add(key);
    unique.push(idea);
  }
  return unique.sort((a, b) => b.score - a.score).slice(0, count);
}

// ---------- the suitcase ----------

/** How many pieces of each kind a trip calls for: its length, the weather and what it is for. */
export function packingCounts({ days, conditions, occasions, items }) {
  const has = new Set(items.map((i) => i.category));
  const bands = new Set(conditions.map(band));
  const wet = conditions.some(rainy);
  const out = {};
  // Up to a week without washing; longer trips wash once.
  const wearDays = Math.min(days, 7);
  out.top = wearDays;
  out.bottom = Math.max(1, Math.ceil(wearDays / 3));
  if (has.has('dress') && (occasions.has('evening') || !has.has('top'))) {
    out.dress = occasions.has('evening') ? Math.min(2, Math.max(1, Math.floor(days / 3))) : Math.max(1, Math.floor(wearDays / 2));
  }
  out.outerwear = bands.has('cold') || bands.has('cool') || wet || !conditions.length ? 1 : 0;
  out.shoes = Math.min(3, 1 + (occasions.has('sport') ? 1 : 0) + (occasions.has('evening') || occasions.has('work') ? 1 : 0));
  out.bag = 1;
  out.accessory = bands.has('cold') ? 2 : 1;
  if (occasions.has('sport')) out.top += Math.min(2, Math.floor(days / 2) + 1);
  return Object.fromEntries(Object.entries(out).filter(([, n]) => n > 0));
}

function packingFit(item, conditions, occasions, liking) {
  let s = 0;
  if (conditions.length) {
    const warmth = warmthOf(item);
    const hot = conditions.filter((c) => band(c) === 'hot').length;
    const cold = conditions.filter((c) => band(c) === 'cold').length;
    if (hot * 2 > conditions.length) s += warmth === 0 ? 1.2 : (warmth === 2 ? -1.5 : 0);
    if (cold * 2 > conditions.length) s += warmth === 2 ? 1.2 : (warmth === 0 ? -1.2 : 0);
  }
  if (item.formality === 'formal' || item.formality === 'smart') s += occasions.has('work') || occasions.has('evening') ? 0.8 : -0.2;
  else if (item.formality === 'sporty') s += occasions.has('sport') ? 0.8 : -0.3;
  else if (item.formality === 'casual') s += occasions.has('everyday') ? 0.3 : 0;
  if (item.favorite) s += 0.5;
  s += (liking.get(up(item.id)) ?? 0) * 0.3;
  if (item.stored) s -= 0.4;
  return s;
}

const PACKING_ORDER = ['top', 'bottom', 'dress', 'outerwear', 'shoes', 'bag', 'accessory'];
// As shown: pieces of the kind Other can be put in by hand too.
const LINE_ORDER = ['ski', ...PACKING_ORDER, 'other'];

const tripOccasions = (trip) => new Set(trip.occasions?.length ? trip.occasions : ['everyday']);
const tripConditions = (trip) => (trip.days ?? []).map(conditionsOf).filter(Boolean);
export const tripDays = (trip) => Math.max(1, (trip.nights ?? 0) + 1);

/** The pieces for a trip: for each kind, the ones that suit the weather and the occasions best. */
export function packingPlan(items, trip, wears = [], name = (item) => item.name ?? '') {
  const conditions = tripConditions(trip);
  const occasions = tripOccasions(trip);
  const wanted = packingCounts({ days: tripDays(trip), conditions, occasions, items });
  const liking = affinity(wears);
  // To the snow goes all the ski gear: it is one kit, not a choice among many.
  const gear = trip.ski ? items.filter(apart).map((i) => i.id) : [];
  return gear.concat(PACKING_ORDER.flatMap((category) => {
    const options = items.filter((i) => i.category === category);
    if (!wanted[category] || !options.length) return [];
    const best = options
      .map((item) => ({ item, fit: packingFit(item, conditions, occasions, liking) }))
      .sort((a, b) => b.fit - a.fit || name(a.item).localeCompare(name(b.item)));
    return best.slice(0, wanted[category]).map((e) => e.item.id);
  }));
}

/** The suitcase as it is shown: for each kind how many are needed and the pieces chosen. Packed
 * by hand there is no count to reach: a kind shows when it has pieces. */
export function packingLines(items, trip) {
  const wanted = trip.manual ? {} : packingCounts({ days: tripDays(trip), conditions: tripConditions(trip), occasions: tripOccasions(trip), items });
  const byID = new Map(items.map((i) => [up(i.id), i]));
  const chosen = (trip.chosen ?? []).map((id) => byID.get(up(id))).filter(Boolean);
  return LINE_ORDER.flatMap((category) => {
    const pieces = chosen.filter((p) => p.category === category);
    const count = wanted[category] ?? (pieces.length || null);
    return count ? [{ category, count, items: pieces }] : [];
  });
}

/** Things that are not in the closet but go in the suitcase: [text, number] to be translated. */
export function packingReminders(trip) {
  const conditions = tripConditions(trip);
  const out = [['Biancheria e calze:', tripDays(trip) + 1], ['Pigiama'], ['Caricabatterie e documenti']];
  if (conditions.some(rainy)) out.push(['Ombrello: è prevista pioggia']);
  if (conditions.some((c) => band(c) === 'hot')) out.push(['Occhiali da sole e crema solare']);
  if (conditions.some((c) => band(c) === 'cold')) out.push(['Sciarpa, guanti e berretto']);
  if (trip.ski) out.push(['Skipass, crema solare e burrocacao'], ['Scaldacollo e calze termiche di ricambio']);
  if ((trip.occasions ?? []).includes('sport')) out.push(['Calze e borraccia per lo sport']);
  if ((trip.nights ?? 0) > 7) out.push(['Un sacchetto per i panni sporchi: oltre una settimana conviene un lavaggio']);
  return out;
}

// ---------- the stylist ----------

/** The pieces named as [n] in an answer of the AI, each once, in order. */
export function mentioned(text, items) {
  const out = [];
  for (const match of String(text).matchAll(/\[(\d{1,3})\]/g)) {
    const item = items[Number(match[1]) - 1];
    if (item && !out.includes(item)) out.push(item);
  }
  return out;
}

/** "[3]" becomes the name of piece 3, so the answer reads well. */
export function readable(text, items, name) {
  return String(text).replace(/\s?\[(\d{1,3})\]/g, (whole, n, at, all) => {
    const item = items[Number(n) - 1];
    if (!item) return whole;
    const label = name(item);
    // Already written by the AI just before: drop the number only.
    return all.slice(Math.max(0, at - label.length - 2), at).toLowerCase().includes(label.toLowerCase()) ? '' : ` (${label})`;
  });
}

/** More pieces than this in one outfit are a mistake of the model. */
export const ADVICE_LIMIT = 8;

/** The numbers of a line that lists an outfit ("OUTFIT: [3] [7]", "**Outfit:** 3, 7"), or null for any other line. */
export function outfitLine(line) {
  const match = /^[\s*_#>•-]*outfit[\s*_]*[:：](.*)$/i.exec(String(line));
  return match ? [...match[1].matchAll(/(?<!\d)(\d{1,3})(?!\d)/g)].map((m) => Number(m[1])) : null;
}

/** The pieces of the list with those numbers, each once, in order. */
function numbered(numbers, list) {
  const out = [];
  for (const n of numbers) {
    const item = list[n - 1];
    if (item && !out.includes(item) && out.length < ADVICE_LIMIT) out.push(item);
  }
  return out;
}

/**
 * The pieces are one outfit and nothing else: a dress, or one bottom with one or two tops, and no
 * more than one pair of shoes, one coat and one bag. Two pairs of trousers are a choice between
 * outfits, not an outfit.
 */
export function completeOutfit(pieces) {
  if (pieces.length < 2 || pieces.length > 7) return false;
  const count = (kind) => pieces.filter((p) => p.category === kind).length;
  const body = (count('dress') === 1 && count('bottom') === 0 && count('top') <= 1)
    || (count('dress') === 0 && count('bottom') === 1 && count('top') >= 1 && count('top') <= 2);
  return body && count('shoes') <= 1 && count('outerwear') <= 1 && count('bag') <= 1 && count('accessory') <= 2;
}

/**
 * An answer of the stylist, read: the words to show, and the outfit it proposes when it proposes
 * one. The outfit is in a last line ("OUTFIT: [3] [7] [12]"), taken out of the words; without that
 * line, the pieces named are the outfit only when they make exactly one. `list` is the numbered
 * closet the AI was shown.
 */
export function stylistAnswer(answer, list) {
  const kept = [];
  let named = null;
  for (const line of String(answer).split(/\r?\n/)) {
    const numbers = outfitLine(line);
    // The last such line counts, when the model wrote more than one.
    if (numbers) named = numbered(numbers, list);
    else kept.push(line);
  }
  const text = kept.join('\n').trim();
  if (named) return { text, outfit: named.length >= 2 ? named : [] };
  const said = mentioned(text, list);
  return { text, outfit: completeOutfit(said) ? said : [] };
}

// ---------- the numbers ----------

const counted = (object) => Object.entries(object).map(([key, count]) => ({ key, count })).sort((a, b) => b.count - a.count || a.key.localeCompare(b.key));
const priced = (item) => (typeof item.price === 'number' && item.price > 0 ? item.price : 0);

/** The numbers of the closet and the diary, for all time (`since` null) or from a day on. */
export function stats(items, wears, since = null, name = (item) => item.name ?? '') {
  const period = wears.filter((w) => !since || w.day >= since);
  const byID = new Map(items.map((i) => [up(i.id), i]));
  const times = wornDays(period);
  const allTimes = wornDays(wears);
  const categories = {};
  const colors = {};
  const worn = [];
  for (const [key, days] of times) {
    const item = byID.get(key);
    if (!item) continue;
    categories[item.category] = (categories[item.category] ?? 0) + days.size;
    if (item.colors?.[0]) colors[item.colors[0]] = (colors[item.colors[0]] ?? 0) + days.size;
    worn.push({ item, times: days.size });
  }
  const owned = {};
  for (const item of items) if (item.colors?.[0]) owned[item.colors[0]] = (owned[item.colors[0]] ?? 0) + 1;
  worn.sort((a, b) => b.times - a.times || name(a.item).localeCompare(name(b.item)));
  return {
    pieces: items.length,
    daysWritten: new Set(period.map((w) => w.day)).size,
    wornPieces: worn.length,
    neverWorn: items.filter((i) => !(allTimes.get(up(i.id))?.size)),
    byCategory: counted(categories),
    byColor: counted(colors),
    closetColors: counted(owned),
    mostWorn: worn.slice(0, 5),
    liked: [...affinity(wears)].filter(([, v]) => v > 0).sort((a, b) => b[1] - a[1]).map(([k]) => byID.get(k)).filter(Boolean).slice(0, 5),
    closetValue: items.reduce((sum, i) => sum + (typeof i.price === 'number' ? i.price : 0), 0),
    costPerWear: items.filter((i) => priced(i)).map((item) => {
      const n = allTimes.get(up(item.id))?.size ?? 0;
      return { item, times: n, cost: n ? item.price / n : item.price };
    }).sort((a, b) => b.cost - a.cost),
  };
}

/** What was spent month by month, the last `months` to `today`: the price of each piece in the
 * month it came into the closet. */
export function spending(items, months = 12, today = new Date()) {
  const out = [];
  for (let i = months - 1; i >= 0; i -= 1) {
    const first = new Date(today.getFullYear(), today.getMonth() - i, 1);
    out.push({ month: dayKey(first).slice(0, 7), total: 0, pieces: 0 });
  }
  const byMonth = new Map(out.map((m) => [m.month, m]));
  for (const item of items) {
    if (!priced(item) || !item.created) continue;
    const month = byMonth.get(dayKey(new Date(item.created)).slice(0, 7));
    if (!month) continue;
    month.total += item.price;
    month.pieces += 1;
  }
  return out;
}

/** Pieces in the closet for more than `days` and never worn, the dearest first, and what they cost. */
export function idle(items, wears, days = 60, today = new Date()) {
  const limit = addDays(today, -days);
  const worn = wornDays(wears);
  const list = items
    .filter((i) => !apart(i) && !worn.get(up(i.id))?.size && i.created && new Date(i.created) < limit)
    .sort((a, b) => priced(b) - priced(a) || String(a.created).localeCompare(String(b.created)));
  return { items: list, value: list.reduce((sum, i) => sum + priced(i), 0) };
}

/** The years that have something to tell: the ones with days in the diary, the latest first. */
export function recapYears(wears) {
  return [...new Set(wears.map((w) => Number(String(w.day).slice(0, 4))).filter((y) => y > 2000))].sort((a, b) => b - a);
}

/** A year in a few numbers, to look back on and to share. */
export function yearRecap(items, outfits, wears, year, name = (item) => item.name ?? '') {
  const prefix = `${year}-`;
  const period = wears.filter((w) => String(w.day).startsWith(prefix));
  const byID = new Map(items.map((i) => [up(i.id), i]));
  const times = wornDays(period);
  const worn = [...times].map(([key, days]) => ({ item: byID.get(key), times: days.size })).filter((e) => e.item)
    .sort((a, b) => b.times - a.times || name(a.item).localeCompare(name(b.item)));
  const colors = {};
  for (const e of worn) if (e.item.colors?.[0]) colors[e.item.colors[0]] = (colors[e.item.colors[0]] ?? 0) + e.times;
  const outfitTimes = new Map();
  for (const wear of period) if (wear.outfit) {
    const k = up(wear.outfit);
    if (!outfitTimes.has(k)) outfitTimes.set(k, new Set());
    outfitTimes.get(k).add(wear.day);
  }
  const topOutfit = [...outfitTimes].map(([key, days]) => ({ outfit: outfits.find((o) => up(o.id) === key), times: days.size }))
    .filter((e) => e.outfit).sort((a, b) => b.times - a.times)[0] ?? null;
  const added = items.filter((i) => i.created && new Date(i.created).getFullYear() === year);
  // The piece that paid for itself best: the lowest cost per wear, with the wears of this year.
  const best = worn.filter((e) => priced(e.item)).map((e) => ({ ...e, cost: e.item.price / e.times })).sort((a, b) => a.cost - b.cost)[0] ?? null;
  return {
    year,
    days: new Set(period.map((w) => w.day)).size,
    wornPieces: worn.length,
    pieces: items.length,
    mostWorn: worn.slice(0, 3),
    colors: counted(colors).slice(0, 5),
    topOutfit,
    added: added.length,
    spent: added.reduce((sum, i) => sum + priced(i), 0),
    best,
  };
}

// ---------- the mixer ----------

/** The strips there can be, from the head to the feet, and the ones added by hand. */
export const MIX_ORDER = ['outerwear', 'top', 'dress', 'bottom', 'shoes', 'bag', 'accessory'];
export const MIX_EXTRAS = ['outerwear', 'bag', 'accessory'];

/** The strips on the page: a dress takes the place of what is worn above and below, and the extra
 * ones are there when chosen. */
export function mixKinds(dress, extras = []) {
  return MIX_ORDER.filter((kind) => {
    if (kind === 'top' || kind === 'bottom') return !dress;
    if (kind === 'dress') return Boolean(dress);
    return kind === 'shoes' || extras.includes(kind);
  });
}

/** The pieces of a strip, the newest first: not the ones put away for the season. */
export function mixPieces(kind, items) {
  return items.filter((i) => i.category === kind && !i.stored)
    .sort((a, b) => String(b.created ?? '').localeCompare(String(a.created ?? '')));
}

/** A new mix, as {kind: id}. The locked strips keep their piece, the others take one by chance: out
 * of a few tries the one whose colors fight least, and not the outfit that is already there when
 * another one can be made. `strips` is [{kind, pieces}]. */
export function mixShuffle(strips, current = {}, locked = [], random = Math.random) {
  const same = (mix) => strips.every(({ kind }) => mix[kind] === current[kind]);
  let best = null;
  let bestClash = Infinity;
  for (let n = 0; n < 8; n += 1) {
    const mix = {};
    const chosen = [];
    for (const { kind, pieces } of strips) {
      if (!pieces.length) continue;
      const kept = locked.includes(kind) ? pieces.find((p) => p.id === current[kind]) : null;
      const piece = kept ?? pieces[Math.floor(random() * pieces.length)];
      mix[kind] = piece.id;
      chosen.push(piece);
    }
    if (same(mix)) continue;
    const fight = clash(chosen);
    if (fight < bestClash) {
      best = mix;
      bestClash = fight;
    }
    if (fight === 0) break;
  }
  return best ?? { ...current };
}

/** The name an outfit takes when none was written: what is worn above and below. */
export function outfitNameFor(pieces, name = (item) => item.name ?? '') {
  return pieces.filter((p) => ['top', 'dress', 'bottom'].includes(p.category)).slice(0, 2).map(name).join(' + ');
}

// ---------- an outfit seen in a photo, made again with the closet ----------

export const COLOR_KEYS = ['black', 'white', 'grey', 'beige', 'brown', 'red', 'burgundy', 'pink', 'orange', 'yellow',
  'olive', 'green', 'lightblue', 'blue', 'navy', 'purple'];
/** More pieces than this in one outfit are a mistake of the model. */
export const REMAKE_LIMIT = 8;
/** From here up a piece of the closet is close enough to stand in. */
const ENOUGH = 2;
/** Colors that look alike from a distance: one stands in for the other, less well than the same. */
const FAMILIES = [['blue', 'navy', 'lightblue'], ['red', 'burgundy'], ['beige', 'brown'], ['white', 'beige'],
  ['black', 'grey'], ['green', 'olive'], ['pink', 'purple'], ['orange', 'yellow']];

/** The AI's JSON, which is not always clean: code fences or words around it. */
export function aiObject(text) {
  const read = (value) => {
    try {
      const parsed = JSON.parse(value);
      return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
    } catch {
      return null;
    }
  };
  const whole = read(String(text ?? ''));
  if (whole) return whole;
  const match = String(text ?? '').match(/\{[\s\S]*\}/);
  return match ? read(match[0]) : null;
}

/** The words of a name that say something: four letters or more, without accents or capitals. */
export function nameWords(text) {
  return new Set(String(text ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
    .split(/[^a-z]+/).filter((w) => w.length >= 4));
}

/** Whether a piece of the closet of one kind can stand in for one seen as another kind: the same
 * kind, or the pair models mix up (a shirt worn open as a jacket, a cardigan). */
export function fitsKind(own, seen) {
  if (own === seen || seen === 'other') return true;
  return (own === 'top' && seen === 'outerwear') || (own === 'outerwear' && seen === 'top');
}

/** How much a piece of the closet looks like one of the look: 0 for nothing in common. */
export function similarity(item, piece, name = (i) => i.name ?? '') {
  let score = 0;
  const seen = piece.colors?.[0];
  const own = item.colors?.[0];
  if (seen) {
    if (own === seen) score += 3;
    else if ((item.colors ?? []).includes(seen) || (own && piece.colors.includes(own))) score += 2;
    else if (own && FAMILIES.some((f) => f.includes(own) && f.includes(seen))) score += 1.2;
  }
  const mine = nameWords([name(item), item.style, item.material, item.pattern].filter(Boolean).join(' '));
  const shared = [...nameWords(piece.what)].filter((w) => mine.has(w)).length;
  return score + Math.min(2, shared) * 1.5;
}

/** The piece of the closet closest to one of the look, when one is close enough: the same kind,
 * then the color and the words of its name. `taken` is a Set of ids in capitals. */
export function closestPiece(piece, items, taken = new Set(), name = undefined) {
  let best = null;
  let bestScore = ENOUGH;
  for (const item of items) {
    if (taken.has(up(item.id)) || item.stored || item.category !== piece.category) continue;
    const score = similarity(item, piece, name);
    if (score >= bestScore && (best === null || score > bestScore)) {
      best = item;
      bestScore = score;
    }
  }
  return best;
}

/** The AI's answer as the pieces of the look, each {what, category, colors, match}: `list` is the
 * numbered closet the AI was shown, `items` what may be picked from when the AI proposed nothing
 * (or something of another kind). `match` is the id of a piece of the closet, or null. */
export function remakeRead(object, list, items, name = undefined) {
  const entries = (Array.isArray(object?.pieces) ? object.pieces : []).filter((e) => e && typeof e === 'object').slice(0, REMAKE_LIMIT);
  const pieces = [];
  const proposed = [];
  for (const entry of entries) {
    const what = typeof entry.what === 'string' ? entry.what.trim().slice(0, 60) : '';
    const category = CATEGORY_ORDER.includes(entry.category) ? entry.category : 'other';
    if (!what && category === 'other') continue;
    const colors = [...new Set((Array.isArray(entry.colors) ? entry.colors : []).map((c) => String(c).trim().toLowerCase()))]
      .filter((c) => COLOR_KEYS.includes(c)).slice(0, 3);
    pieces.push({ what, category, colors, match: null });
    proposed.push(Number.parseInt(String(entry.match ?? '').replace(/[^0-9-]/g, ''), 10));
  }
  const taken = new Set();
  // What the AI proposed first, when it is a piece of the list, of the right kind, not used twice.
  pieces.forEach((piece, index) => {
    const item = list[proposed[index] - 1];
    if (!item || !fitsKind(item.category, piece.category) || taken.has(up(item.id))) return;
    piece.match = item.id;
    taken.add(up(item.id));
  });
  // Then the closest piece of the closet for what is still without one.
  for (const piece of pieces) {
    if (piece.match) continue;
    const item = closestPiece(piece, items, taken, name);
    if (!item) continue;
    piece.match = item.id;
    taken.add(up(item.id));
  }
  return pieces;
}

// ---------- inspirations ----------

const trimmed = (text) => String(text ?? '').trim();

/** The names of the boards, in alphabetical order, each once whatever its capitals. */
export function boards(looks) {
  const seen = new Map();
  for (const look of looks) {
    const name = trimmed(look.board);
    if (name && !seen.has(name.toLowerCase())) seen.set(name.toLowerCase(), name);
  }
  return [...seen.values()].sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }));
}

/** The pictures of a board (null: all of them, '': the ones on no board), the newest first. */
export function looksOn(looks, board) {
  return looks
    .filter((look) => board === null || board === undefined || trimmed(look.board).toLowerCase() === board.toLowerCase())
    .sort((a, b) => String(b.created ?? '').localeCompare(String(a.created ?? '')));
}

// ---------- sizes ----------

export const SIZE_KINDS = ['top', 'bottom', 'dress', 'outerwear', 'shoes', 'ski', 'accessory', 'bag', 'other'];

/** A size as written on a label: no spaces around, letters in capitals. */
export const cleanSize = (size) => trimmed(size).toUpperCase();

/** The size most pieces have, and how many; the newest piece wins a tie. */
function commonestSize(items) {
  const counts = new Map();
  const newest = new Map();
  for (const item of items) {
    const size = cleanSize(item.size);
    counts.set(size, (counts.get(size) ?? 0) + 1);
    if (String(item.created ?? '') > (newest.get(size) ?? '')) newest.set(size, String(item.created ?? ''));
  }
  let best = null;
  for (const [size, count] of counts) {
    if (!best || count > best.count || (count === best.count && (newest.get(size) ?? '') > (newest.get(best.size) ?? ''))) best = { size, count };
  }
  return best;
}

/** The size worn most often for each kind of piece: the one written by hand without a brand, or the one most pieces have. */
export function usualSizes(items, notes = []) {
  const out = [];
  for (const kind of SIZE_KINDS) {
    const note = [...notes].reverse().find((n) => !trimmed(n.brand) && n.category === kind && cleanSize(n.size));
    if (note) {
      out.push({ category: kind, size: cleanSize(note.size), count: 0, note: note.id });
      continue;
    }
    const best = commonestSize(items.filter((i) => i.category === kind && cleanSize(i.size)));
    if (best) out.push({ category: kind, size: best.size, count: best.count, note: null });
  }
  return out;
}

/** Brand by brand, in alphabetical order: the size of each kind of piece, from the closet and from the notes. */
export function sizeBrands(items, notes = []) {
  const usual = new Map(usualSizes(items, notes).map((e) => [e.category, e.size]));
  const names = new Map();
  const pieces = new Map();
  const written = new Map();
  const push = (map, key, value) => map.set(key, [...(map.get(key) ?? []), value]);
  for (const item of items) {
    if (!trimmed(item.brand) || !cleanSize(item.size)) continue;
    const key = trimmed(item.brand).toLowerCase();
    if (!names.has(key)) names.set(key, trimmed(item.brand));
    push(pieces, key, item);
  }
  for (const note of notes) {
    if (!trimmed(note.brand) || !cleanSize(note.size)) continue;
    const key = trimmed(note.brand).toLowerCase();
    if (!names.has(key)) names.set(key, trimmed(note.brand));
    push(written, key, note);
  }
  return [...names.keys()]
    .sort((a, b) => names.get(a).localeCompare(names.get(b), undefined, { numeric: true, sensitivity: 'base' }))
    .map((key) => {
      const entries = [];
      for (const kind of SIZE_KINDS) {
        for (const note of written.get(key) ?? []) {
          if (note.category === kind) entries.push({ category: kind, size: cleanSize(note.size), count: 0, note: note.id });
        }
        const counts = new Map();
        for (const item of (pieces.get(key) ?? []).filter((i) => i.category === kind)) counts.set(cleanSize(item.size), (counts.get(cleanSize(item.size)) ?? 0) + 1);
        for (const [size, count] of [...counts].sort((a, b) => (b[1] - a[1]) || a[0].localeCompare(b[0]))) {
          if (!entries.some((e) => e.category === kind && e.size === size)) entries.push({ category: kind, size, count, note: null });
        }
      }
      for (const note of written.get(key) ?? []) {
        if (!note.category) entries.push({ category: 'other', size: cleanSize(note.size), count: 0, note: note.id });
      }
      for (const entry of entries) entry.differs = usual.has(entry.category) && usual.get(entry.category) !== entry.size;
      return { name: names.get(key), entries };
    });
}

// ---------- what is missing ----------

export const GAP_MINIMUM = 4;
const GAP_TOP_COLORS = ['white', 'black', 'grey', 'navy', 'beige', 'lightblue', 'blue', 'olive', 'burgundy', 'green', 'brown'];
const GAP_BOTTOM_COLORS = ['blue', 'black', 'beige', 'grey', 'navy', 'olive', 'brown', 'white'];

/** The pieces of `others` a new piece of this kind and color goes with: the colors do not fight. */
export function gapPartners(category, color, others) {
  const ghost = { category, colors: [color] };
  return others.filter((other) => clash([ghost, other]) === 0);
}

/**
 * What to buy next, worked out from the closet without the AI: a piece is worth buying when it
 * goes with many of the pieces already there. The most useful first, two for each kind at most.
 */
export function gaps(allItems, season, limit = 6) {
  const items = allItems.filter((i) => !apart(i));
  if (items.length < GAP_MINIMUM) return [];
  const of = (kind) => items.filter((i) => i.category === kind);
  const tops = of('top');
  const bottoms = of('bottom');
  const dresses = of('dress');
  const shoes = of('shoes');
  const coats = of('outerwear');
  const pairs = tops.reduce((total, top) => total + bottoms.filter((b) => clash([top, b]) === 0).length, 0);
  const bases = pairs + dresses.length;
  const found = [];
  const sample = (pieces) => [...pieces].sort((a, b) => String(b.created ?? '').localeCompare(String(a.created ?? ''))).slice(0, 4).map((p) => p.id);
  const firstMissing = (colors, own) => {
    const had = new Set(own.map((i) => i.colors?.[0]).filter(Boolean));
    return colors.find((c) => !had.has(c)) ?? null;
  };
  const add = (category, color, reason, unlocks, withPieces, score) => found.push({ category, color, reason, unlocks, with: sample(withPieces), score });
  const cold = season === 'autumn' || season === 'winter';

  if (!tops.length && bottoms.length) add('top', firstMissing(GAP_TOP_COLORS, tops), 'missing', bottoms.length, bottoms, 100);
  if (!bottoms.length && tops.length) add('bottom', firstMissing(GAP_BOTTOM_COLORS, bottoms), 'missing', tops.length, tops, 100);
  if (!shoes.length && bases > 0) add('shoes', null, 'missing', bases, [...tops, ...dresses], 90);
  // No jacket at all: the first thing to buy in the cold months, something to think about in the warm ones.
  if (!coats.length && bases > 0) add('outerwear', null, 'missing', bases, [...tops, ...dresses], cold ? 85 : 2.5);

  const colors = (category, candidates, own, others, lopsided) => {
    if (!own.length || !others.length) return;
    const had = new Set(own.map((i) => i.colors?.[0]).filter(Boolean));
    candidates.forEach((color, rank) => {
      if (had.has(color)) return;
      const mates = gapPartners(category, color, others);
      if (mates.length < 2) return;
      let score = mates.length - rank * 0.15;
      if (lopsided) score += others.length * 0.5;
      add(category, color, lopsided ? 'balance' : 'pairs', mates.length, mates, score);
    });
  };
  const fewBottoms = bottoms.length > 0 && tops.length >= bottoms.length * 3;
  const fewTops = tops.length > 0 && bottoms.length >= tops.length * 3;
  colors('bottom', GAP_BOTTOM_COLORS, bottoms, tops, fewBottoms);
  colors('top', GAP_TOP_COLORS, tops, bottoms, fewTops);

  if (shoes.length === 1 && bases >= 4) {
    const had = shoes[0].colors?.[0];
    add('shoes', ['white', 'black', 'brown'].find((c) => c !== had), 'shoes', bases, [...tops, ...dresses], bases * 0.6);
  }
  if (tops.length) {
    const fitting = tops.filter((t) => warmthOf(t) === (cold ? 2 : 0) || (t.seasons ?? []).includes(season));
    if (!fitting.length) add('top', null, 'season', bottoms.length, bottoms, bottoms.length + 3);
  }
  const dressy = items.filter((i) => i.formality === 'formal' || i.formality === 'smart');
  const said = items.filter((i) => i.formality);
  if (items.length >= 8 && !dressy.length && said.length >= Math.floor(items.length / 2)) add('top', 'white', 'formal', bottoms.length, bottoms, bottoms.length + 1);

  const id = (g) => `${g.category}-${g.color ?? 'any'}-${g.reason}`;
  const seen = new Set();
  const perKind = new Map();
  const out = [];
  for (const gap of found.sort((a, b) => (b.score - a.score) || (id(a) < id(b) ? -1 : 1))) {
    const key = `${gap.category}-${gap.color ?? 'any'}`;
    if (seen.has(key) || (perKind.get(gap.category) ?? 0) >= 2) continue;
    seen.add(key);
    perKind.set(gap.category, (perKind.get(gap.category) ?? 0) + 1);
    out.push({ ...gap, id: id(gap) });
    if (out.length === limit) break;
  }
  return out;
}

// ---------- challenges and trophies ----------

/** The days in a row with something written in the diary: the open run, the longest ever, and whether today is in. */
export function streak(wears, today = new Date()) {
  const days = new Set(wears.map((w) => w.day));
  const out = { current: 0, best: 0, today: days.has(dayKey(today)) };
  if (!days.size) return out;
  let cursor = out.today ? today : addDays(today, -1);
  while (days.has(dayKey(cursor))) {
    out.current += 1;
    cursor = addDays(cursor, -1);
  }
  for (const day of days) {
    const start = fromKey(day);
    if (Number.isNaN(start.getTime()) || days.has(dayKey(addDays(start, -1)))) continue;
    let length = 0;
    let walk = start;
    while (days.has(dayKey(walk))) {
      length += 1;
      walk = addDays(walk, 1);
    }
    out.best = Math.max(out.best, length);
  }
  out.best = Math.max(out.best, out.current);
  return out;
}

/** The challenges: how long there is to do each (days) and what is counted (goal). The keys are stored: never rename. */
export const CHALLENGES = {
  noBuy: { days: 30, goal: 30 },
  rescue: { days: 30, goal: 10 },
  capsule: { days: 10, goal: 7 },
  noRepeat: { days: 21, goal: 14 },
};
const CLOTHES = ['top', 'bottom', 'dress', 'outerwear'];

/** The pieces left aside on a day: in the closet for two months, not put away, not worn in the two months before. */
export function forgotten(items, wears, day) {
  const date = fromKey(day);
  if (Number.isNaN(date.getTime())) return [];
  const limit = dayKey(addDays(date, -60));
  const last = new Map();
  for (const wear of wears) {
    if (!(wear.day < day)) continue;
    for (const id of wear.items ?? []) if ((last.get(up(id)) ?? '') < wear.day) last.set(up(id), wear.day);
  }
  return items.filter((i) => !apart(i) && !i.stored && dayKey(new Date(i.created)) <= limit && (last.get(up(i.id)) ?? '') < limit);
}

/** How many pieces a "wear the forgotten ones again" started today would ask for; null under three. */
export function rescueGoal(items, wears, today = new Date()) {
  const count = forgotten(items, wears, dayKey(today)).length;
  return count >= 3 ? Math.min(CHALLENGES.rescue.goal, count) : null;
}

/** A challenge taken up as it stands today. A run already closed keeps the result it was closed with. */
export function challengeState(run, items, wears, today = new Date()) {
  const rules = CHALLENGES[run.kind];
  const start = fromKey(run.started);
  if (!rules || Number.isNaN(start.getTime())) return null;
  const todayKey = dayKey(today);
  const passed = Math.max(0, dayDistance(run.started, today) ?? 0);
  const last = dayKey(addDays(start, rules.days - 1));
  const state = { run, kind: run.kind, status: 'running', progress: 0, goal: run.goal ?? rules.goal, daysLeft: Math.max(0, rules.days - passed), pieces: 0, ended: null };
  const window = wears.filter((w) => w.day >= run.started && w.day <= last && w.day <= todayKey).sort((a, b) => a.day.localeCompare(b.day));
  const logged = [...new Set(window.map((w) => w.day))].sort();
  const kinds = new Map(items.map((i) => [up(i.id), i.category]));
  const isClothes = (id) => CLOTHES.includes(kinds.get(up(id)) ?? 'other');

  if (run.kind === 'noBuy') {
    state.progress = Math.min(rules.goal, passed);
    const bought = items.map((i) => dayKey(new Date(i.created))).filter((d) => d > run.started && d <= last).sort()[0];
    if (bought) {
      state.status = 'lost';
      state.ended = bought;
      state.progress = Math.max(0, dayDistance(run.started, fromKey(bought)) ?? 0);
    } else if (passed >= rules.goal) {
      state.status = 'won';
      state.ended = dayKey(addDays(start, rules.goal));
    }
  } else if (run.kind === 'rescue') {
    const aside = new Set(forgotten(items, wears, run.started).map((i) => up(i.id)));
    const back = new Set();
    for (const wear of window) {
      for (const id of wear.items ?? []) if (aside.has(up(id))) back.add(up(id));
      if (back.size >= state.goal && !state.ended) state.ended = wear.day;
    }
    state.progress = Math.min(state.goal, back.size);
    if (back.size >= state.goal) state.status = 'won';
    else if (todayKey > last) {
      state.status = 'lost';
      state.ended = last;
    }
  } else if (run.kind === 'capsule') {
    const worn = new Set();
    const days = new Set();
    for (const wear of window) {
      for (const id of wear.items ?? []) if (isClothes(id)) worn.add(up(id));
      days.add(wear.day);
      if (worn.size > 10) {
        state.status = 'lost';
        state.ended = wear.day;
        break;
      }
      if (days.size >= rules.goal) {
        state.status = 'won';
        state.ended = wear.day;
        break;
      }
    }
    state.pieces = worn.size;
    state.progress = Math.min(rules.goal, days.size);
    if (state.status === 'running' && todayKey > last) {
      state.status = 'lost';
      state.ended = last;
    }
  } else if (run.kind === 'noRepeat') {
    const seen = new Set();
    let count = 0;
    for (const day of logged) {
      const outfit = [...new Set(window.filter((w) => w.day === day).flatMap((w) => w.items ?? []).filter(isClothes).map(up))].sort().join(',');
      if (!outfit) continue;
      if (seen.has(outfit)) {
        state.status = 'lost';
        state.ended = day;
        break;
      }
      seen.add(outfit);
      count += 1;
      if (count >= rules.goal) {
        state.status = 'won';
        state.ended = day;
        break;
      }
    }
    state.progress = Math.min(rules.goal, count);
    if (state.status === 'running' && todayKey > last) {
      state.status = 'lost';
      state.ended = last;
    }
  }
  if (typeof run.won === 'boolean') {
    state.status = run.won ? 'won' : 'lost';
    state.ended = run.ended ?? state.ended;
  }
  if (state.status !== 'running') state.daysLeft = 0;
  return state;
}

/** The runs with what today says about them: the ones that are over get their result written. Null when nothing changed. */
export function settleChallenges(runs, items, wears, today = new Date()) {
  let changed = false;
  const out = runs.map((run) => {
    if (typeof run.won === 'boolean') return run;
    const state = challengeState(run, items, wears, today);
    if (!state || state.status === 'running') return run;
    changed = true;
    return { ...run, won: state.status === 'won', ended: state.ended ?? dayKey(today) };
  });
  return changed ? out : null;
}

/** The run of a challenge that is still open, if there is one. */
export const openChallenge = (kind, runs) => [...runs].reverse().find((r) => r.kind === kind && typeof r.won !== 'boolean') ?? null;

/** The trophies: an id, how far along (value) and where to get to (goal). The words are the page's. */
export function trophies(items, outfits, wears, runs = [], today = new Date()) {
  const run = streak(wears, today);
  const days = new Set(wears.map((w) => w.day));
  const worn = wornDays(wears);
  let most = 0;
  for (const set of worn.values()) most = Math.max(most, set.size);
  const since = dayKey(addDays(today, -90));
  const old = dayKey(addDays(today, -30));
  const everyday = items.filter((i) => !apart(i) && !i.stored && dayKey(new Date(i.created)) <= old);
  const used = everyday.filter((i) => [...(worn.get(up(i.id)) ?? [])].some((d) => d >= since)).length;
  const inUse = everyday.length >= 10 ? Math.round((used / everyday.length) * 100) : 0;
  const paid = items.some((i) => typeof i.price === 'number' && i.price > 0 && (worn.get(up(i.id))?.size ?? 0) > 0 && i.price / worn.get(up(i.id)).size <= 1);
  const rated = new Set(wears.filter((w) => w.rating).map((w) => w.day)).size;
  const won = runs.filter((r) => r.won === true);
  const trophy = (id, value, goal) => ({ id, value: Math.min(goal, value), goal, earned: value >= goal });
  return [
    trophy('first', days.size, 1),
    trophy('streak7', run.best, 7),
    trophy('streak30', run.best, 30),
    trophy('streak100', run.best, 100),
    trophy('pieces25', items.length, 25),
    trophy('pieces100', items.length, 100),
    trophy('outfits10', outfits.length, 10),
    trophy('wears30', most, 30),
    trophy('inuse', inUse, 80),
    trophy('paid', paid ? 1 : 0, 1),
    trophy('rated20', rated, 20),
    ...Object.keys(CHALLENGES).map((kind) => trophy(`won-${kind}`, won.filter((r) => r.kind === kind).length, 1)),
    trophy('won5', won.length, 5),
  ];
}

// ---------- the colors that suit you ----------

/** The four color seasons: the colors of the palette that suit each near the face, and the ones that do not. */
export const COLOR_SEASONS = {
  spring: { good: ['beige', 'orange', 'yellow', 'green', 'lightblue', 'pink', 'white', 'red', 'brown'], avoid: ['black', 'grey', 'burgundy', 'purple'] },
  summer: { good: ['lightblue', 'grey', 'pink', 'purple', 'navy', 'blue', 'white', 'burgundy'], avoid: ['orange', 'yellow', 'black', 'brown', 'olive'] },
  autumn: { good: ['brown', 'olive', 'orange', 'burgundy', 'beige', 'yellow', 'green', 'navy'], avoid: ['black', 'pink', 'lightblue', 'grey', 'purple'] },
  winter: { good: ['black', 'white', 'navy', 'red', 'blue', 'purple', 'burgundy', 'grey', 'pink'], avoid: ['beige', 'brown', 'orange', 'olive', 'yellow'] },
};

/** Trousers, shoes and bags are far from the face: any color will do. */
export const NEAR_FACE = ['top', 'dress', 'outerwear'];

/** What the main color of a piece does for the person: 'good', 'avoid', 'neutral', or null when it does not count. */
export function colorVerdict(item, profile) {
  const color = item.colors?.[0];
  if (!NEAR_FACE.includes(item.category) || !color) return null;
  if ((profile.good ?? []).includes(color)) return 'good';
  if ((profile.avoid ?? []).includes(color)) return 'avoid';
  return 'neutral';
}

/** The closet in three: what suits, what does not, what is in between; and how much of it suits (0-100). */
export function colorSplit(items, profile) {
  const out = { good: [], avoid: [], neutral: [], share: 0 };
  for (const item of [...items].sort((a, b) => String(b.created ?? '').localeCompare(String(a.created ?? '')))) {
    if (apart(item)) continue;
    const verdict = colorVerdict(item, profile);
    if (verdict) out[verdict].push(item);
  }
  const counted = out.good.length + out.avoid.length + out.neutral.length;
  out.share = counted ? Math.round((out.good.length / counted) * 100) : 0;
  return out;
}

/** The AI's answer about a selfie as a profile; `colorKey` turns a word into a color of the palette (or null). */
export function colorsRead(object, colorKey = (word) => (COLOR_KEYS.includes(word) ? word : null)) {
  const word = String(object?.season ?? '').toLowerCase();
  const names = { spring: 'spring', summer: 'summer', autumn: 'autumn', fall: 'autumn', winter: 'winter', primavera: 'spring', estate: 'summer', autunno: 'autumn', inverno: 'winter' };
  const season = Object.entries(names).find(([name]) => word.includes(name))?.[1];
  if (!season) return null;
  const keys = (value) => {
    const words = Array.isArray(value) ? value : String(value ?? '').split(/[,; ]+/);
    const out = [];
    for (const w of words) {
      const key = typeof w === 'string' ? colorKey(w.toLowerCase().trim()) : null;
      if (key && !out.includes(key)) out.push(key);
    }
    return out;
  };
  let good = keys(object.best);
  let avoid = keys(object.avoid);
  // Too few colors named: the ones of the season, without what it said to avoid.
  if (good.length < 3) good = COLOR_SEASONS[season].good.filter((c) => !avoid.includes(c));
  else avoid = avoid.filter((c) => !good.includes(c));
  if (!avoid.length) avoid = COLOR_SEASONS[season].avoid.filter((c) => !good.includes(c));
  return { season, good, avoid, note: String(object.why ?? '').trim().slice(0, 300), byAI: true };
}

// ---------- try it on ----------

export const TRYON_LIMIT = 5;
const TRYON_ORDER = ['dress', 'top', 'bottom', 'outerwear', 'shoes', 'ski', 'bag', 'accessory', 'other'];

/** The pieces to send to the picture service, the ones that cover the most first. */
export function tryOnPieces(items) {
  const rank = (i) => (TRYON_ORDER.indexOf(i.category) < 0 ? 9 : TRYON_ORDER.indexOf(i.category));
  return [...items].sort((a, b) => rank(a) - rank(b)).slice(0, TRYON_LIMIT);
}

/** What is asked of the picture service: the first picture is the person, the others the clothes, in this order. */
export function tryOnPrompt(names) {
  const list = names.map((name, index) => `image ${index + 2}: ${name}`).join('; ');
  return `The first image is a photo of a person. The other images are pieces of clothing (${list}). `
    + 'Show the same person wearing all of these pieces together as one outfit. '
    + "Keep the person's face, hair, skin, body shape, pose and the background exactly as in the first image: change only the clothes. "
    + 'Keep each piece true to its picture: the same color, cut, fabric and details. '
    + 'A realistic full-body photo, natural light, no text.';
}
