import test from 'node:test';
import assert from 'node:assert/strict';
import {
  apart, showsKind,
  band, clearOut, dayDistance, dayKey, idle, laundry, mentioned, outfitLine, packingCounts, packingLines, packingPlan,
  packingReminders, readable, recapYears, seasonOf, seasonSwap, seasonsOf, seedFor, spending, stats, stylistAnswer, suggestions,
  washEvery, wearsSinceWash, yearRecap,
  REMAKE_LIMIT, aiObject, closestPiece, fitsKind, mixKinds, mixPieces, mixShuffle, outfitNameFor, remakeRead, seeded,
  boards, looksOn, usualSizes, sizeBrands, gaps, gapPartners, streak, forgotten, rescueGoal, challengeState, settleChallenges,
  openChallenge, trophies, COLOR_SEASONS, colorVerdict, colorSplit, colorsRead, outfitScore, tryOnPieces, tryOnPrompt, TRYON_LIMIT,
} from '../web/logic.mjs';

const id = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const piece = (n, category, more = {}) => ({ id: id(n), name: `${category} ${n}`, category, colors: [], created: '2026-01-10T10:00:00.000Z', ...more });
const worn = (day, items, more = {}) => ({ id: id(9000 + Number(day.replaceAll('-', '')) % 1000), day, items: items.map((i) => i.id), ...more });
const today = new Date(2026, 10, 21);

test('days: the key of a day and the days between two', () => {
  assert.equal(dayKey(new Date(2026, 0, 5)), '2026-01-05');
  assert.equal(dayDistance('2026-11-21', today), 0);
  assert.equal(dayDistance('2026-11-14', today), 7);
  assert.equal(dayDistance('nonsense', today), null);
});

test('the weather band leans on the highest temperature', () => {
  assert.equal(band({ high: 8, low: 0 }), 'cold');
  assert.equal(band({ high: 16, low: 8 }), 'cool');
  assert.equal(band({ high: 24, low: 14 }), 'mild');
  assert.equal(band({ high: 31, low: 20 }), 'hot');
});

test('seasons: of a date, of a piece, and what to put away', () => {
  assert.equal(seasonOf(new Date(2026, 6, 1)), 'summer');
  assert.equal(seasonOf(new Date(2026, 6, 1), true), 'winter');
  assert.deepEqual([...seasonsOf(piece(1, 'outerwear'))], ['autumn', 'winter']);
  assert.deepEqual([...seasonsOf(piece(1, 'top', { warmth: 0 }))], ['spring', 'summer']);
  assert.deepEqual([...seasonsOf(piece(1, 'top', { warmth: 0, seasons: ['winter', 'whatever'] }))], ['winter']);
  const linen = piece(1, 'top', { warmth: 0 });
  const coat = piece(2, 'outerwear', { stored: true });
  const tee = piece(3, 'top');
  const swap = seasonSwap([linen, coat, tee], today);
  assert.equal(swap.season, 'autumn');
  assert.deepEqual(swap.putAway.map((i) => i.id), [linen.id]);
  assert.deepEqual(swap.bringOut.map((i) => i.id), [coat.id]);
});

test('washing: a top after two days, counted from the last wash', () => {
  const tee = piece(1, 'top');
  const shoes = piece(2, 'shoes');
  const wears = [worn('2026-11-10', [tee, shoes]), worn('2026-11-12', [tee, shoes]), { ...worn('2026-11-12', [tee]), id: id(77) }];
  assert.equal(washEvery(tee), 2);
  assert.equal(washEvery(shoes), null);
  assert.equal(washEvery({ ...tee, washEvery: 0 }), null);
  assert.equal(wearsSinceWash(tee, wears), 2);
  assert.deepEqual(laundry([tee, shoes], wears).map((e) => e.item.id), [tee.id]);
  // Washed on the 11th: only the 12th counts.
  const washed = { ...tee, washed: new Date(2026, 10, 11, 20).toISOString() };
  assert.equal(wearsSinceWash(washed, wears), 1);
  assert.deepEqual(laundry([washed], wears), []);
});

test('clear-out: not worn for months, or never since long; not what is put away or kept', () => {
  const old = piece(1, 'top');
  const recent = piece(2, 'top');
  const never = piece(3, 'bottom', { created: '2025-01-01T10:00:00.000Z' });
  const fresh = piece(4, 'bottom', { created: '2026-11-01T10:00:00.000Z' });
  const stored = piece(5, 'top', { created: '2025-01-01T10:00:00.000Z', stored: true });
  const kept = piece(6, 'top', { created: '2025-01-01T10:00:00.000Z', keepUntil: '2027-01-01T10:00:00.000Z' });
  const wears = [worn('2026-02-01', [old]), worn('2026-11-01', [recent])];
  const list = clearOut([old, recent, never, fresh, stored, kept], wears, 6, today);
  assert.deepEqual(list.map((e) => e.item.id), [never.id, old.id]);
  assert.equal(list[1].lastWorn, '2026-02-01');
  assert.equal(list[1].times, 1);
});

test('the idea of the day: the same for the same seed, a coat when it is cold, nothing put away', () => {
  const items = [piece(1, 'top'), piece(2, 'top'), piece(3, 'bottom'), piece(4, 'outerwear'), piece(5, 'shoes'), piece(6, 'top', { stored: true })];
  const ask = (seed, conditions) => suggestions({ items, outfits: [], wears: [], conditions, today, seed });
  const cold = ask(seedFor('2026-11-21'), { high: 5, low: -1, rain: 10 });
  assert.ok(cold.length >= 1);
  assert.deepEqual(cold, ask(seedFor('2026-11-21'), { high: 5, low: -1, rain: 10 }));
  for (const idea of cold) {
    assert.ok(idea.items.includes(items[3].id), 'a coat when it is cold');
    assert.ok(!idea.items.includes(items[5].id), 'nothing put away');
  }
  // The same pieces only once.
  assert.equal(new Set(cold.map((i) => [...i.items].sort().join())).size, cold.length);
  // Nothing to make an outfit with: no ideas.
  assert.deepEqual(suggestions({ items: [piece(1, 'shoes')], outfits: [], wears: [], seed: 1 }), []);
});

test('the idea of the day: a saved outfit worn yesterday goes after the others', () => {
  const items = [piece(1, 'top'), piece(2, 'bottom'), piece(3, 'top'), piece(4, 'bottom')];
  const outfits = [{ id: id(100), name: 'Ufficio', items: [items[0].id, items[1].id], favorite: true }];
  const fresh = suggestions({ items, outfits, wears: [], today, seed: 3 });
  assert.equal(fresh[0].outfit, outfits[0].id);
  const wears = [{ ...worn('2026-11-20', [items[0], items[1]]), outfit: outfits[0].id }];
  const after = suggestions({ items, outfits, wears, today, seed: 3 });
  assert.notEqual(after[0].outfit, outfits[0].id);
});

test('the suitcase: how many of each kind, the best pieces, what not to forget', () => {
  const items = [1, 2, 3, 4, 5, 6].map((n) => piece(n, 'top')).concat([piece(10, 'bottom'), piece(11, 'bottom'), piece(20, 'outerwear'), piece(30, 'shoes'), piece(31, 'shoes'), piece(40, 'dress')]);
  const cold = [{ high: 4, low: -2, rain: 80 }];
  const counts = packingCounts({ days: 4, conditions: cold, occasions: new Set(['everyday', 'evening']), items });
  assert.deepEqual(counts, { top: 4, bottom: 2, dress: 1, outerwear: 1, shoes: 2, bag: 1, accessory: 2 });
  assert.equal(packingCounts({ days: 3, conditions: [{ high: 30, low: 20, rain: 0 }], occasions: new Set(['everyday']), items }).outerwear, undefined);

  const trip = { nights: 3, occasions: ['everyday'], days: [{ day: '2026-12-01', high: 4, low: -2, rain: 80 }, { day: '2026-12-02' }] };
  const favourite = { ...items[5], favorite: true };
  const chosen = packingPlan(items.map((i) => (i.id === favourite.id ? favourite : i)), trip);
  assert.equal(chosen[0], favourite.id);
  assert.equal(chosen.filter((c) => items.find((i) => i.id === c).category === 'top').length, 4);
  const lines = packingLines(items, { ...trip, chosen: [items[0].id, items[6].id] });
  assert.deepEqual(lines.map((l) => [l.category, l.count, l.items.length]).slice(0, 2), [['top', 4, 1], ['bottom', 2, 1]]);
  const reminders = packingReminders(trip).map(([text]) => text);
  assert.deepEqual(packingReminders(trip)[0], ['Biancheria e calze:', 5]);
  assert.ok(reminders.includes('Ombrello: è prevista pioggia'));
  assert.ok(reminders.includes('Sciarpa, guanti e berretto'));
});

test('the stylist: the pieces it names by number', () => {
  const items = [piece(1, 'top', { name: 'Camicia bianca' }), piece(2, 'bottom', { name: 'Jeans' })];
  const text = 'Metti la camicia bianca [1] con [2] e [9].';
  assert.deepEqual(mentioned(text, items).map((i) => i.id), [items[0].id, items[1].id]);
  assert.equal(readable(text, items, (i) => i.name), 'Metti la camicia bianca con (Jeans) e [9].');
});

test('the stylist: the outfit it proposes, from its last line or from the pieces it names', () => {
  // 1 shirt, 2 jeans, 3 loafers, 4 trousers, 5 coat, 6 T-shirt, 7 dress.
  const list = [piece(1, 'top', { name: 'Camicia' }), piece(2, 'bottom', { name: 'Jeans' }), piece(3, 'shoes', { name: 'Mocassini' }),
    piece(4, 'bottom', { name: 'Pantaloni neri' }), piece(5, 'outerwear', { name: 'Cappotto' }), piece(6, 'top', { name: 'T-shirt' }),
    piece(7, 'dress', { name: 'Vestito' })];
  const names = (answer) => stylistAnswer(answer, list).outfit.map((i) => i.name);
  const answer = stylistAnswer('Per la cena metti [1] con [4]: elegante senza esagerare.\nOUTFIT: [1] [4] [3] [5]', list);
  assert.equal(answer.text, 'Per la cena metti [1] con [4]: elegante senza esagerare.');
  assert.deepEqual(answer.outfit.map((i) => i.name), ['Camicia', 'Pantaloni neri', 'Mocassini', 'Cappotto']);
  // Written the way small models write it: bold, without brackets, a number twice, one that is not there.
  const loose = stylistAnswer('Ecco qui.\r\n**Outfit:** 1, 4, 4, 99 e 3', list);
  assert.equal(loose.text, 'Ecco qui.');
  assert.deepEqual(loose.outfit.map((i) => i.name), ['Camicia', 'Pantaloni neri', 'Mocassini']);
  // One piece is not an outfit; the line goes away all the same.
  assert.deepEqual(stylistAnswer('Ti manca una giacca.\nOUTFIT: [1]', list), { text: 'Ti manca una giacca.', outfit: [] });
  // A sentence about outfits is not the line.
  assert.equal(outfitLine('Outfit del genere stanno bene con [3].'), null);
  // Without the line: a top, a bottom and shoes named in the answer are the outfit.
  assert.deepEqual(names('Metti [6] con [2] e [3].'), ['T-shirt', 'Jeans', 'Mocassini']);
  assert.deepEqual(names('Stasera [7] con [5].'), ['Vestito', 'Cappotto']);
  // Two pairs of trousers are a choice, three tops a list: nothing to wear as it is.
  assert.deepEqual(names('Metti [1] con [2], oppure con [4].'), []);
  assert.deepEqual(names('Con [2] stanno bene [1] e [6], non [7].'), []);
  assert.deepEqual(names('Ti manca una giacca leggera.'), []);
});

test('the numbers: what is worn, the colors, the cost per wear', () => {
  const shirt = piece(1, 'top', { colors: ['white'], price: 40 });
  const jeans = piece(2, 'bottom', { colors: ['blue'], price: 90 });
  const coat = piece(3, 'outerwear', { colors: ['navy'], price: 200 });
  const wears = [worn('2026-10-01', [shirt, jeans], { rating: 1 }), worn('2026-11-01', [shirt])];
  const all = stats([shirt, jeans, coat], wears);
  assert.equal(all.pieces, 3);
  assert.equal(all.daysWritten, 2);
  assert.equal(all.wornPieces, 2);
  assert.deepEqual(all.neverWorn.map((i) => i.id), [coat.id]);
  assert.deepEqual(all.byCategory, [{ key: 'top', count: 2 }, { key: 'bottom', count: 1 }]);
  assert.deepEqual(all.mostWorn.map((e) => e.times), [2, 1]);
  assert.equal(all.closetValue, 330);
  assert.deepEqual(all.costPerWear.map((e) => [e.item.id, e.cost]), [[coat.id, 200], [jeans.id, 90], [shirt.id, 20]]);
  assert.deepEqual(all.liked.map((i) => i.id).sort(), [shirt.id, jeans.id].sort());
  assert.equal(stats([shirt, jeans, coat], wears, '2026-10-15').daysWritten, 1);
});

test('spending by month: the price of a piece in the month it came in', () => {
  const items = [
    piece(1, 'top', { price: 30, created: '2026-11-03T10:00:00.000Z' }),
    piece(2, 'top', { price: 20.5, created: '2026-11-20T10:00:00.000Z' }),
    piece(3, 'top', { price: 100, created: '2026-09-15T10:00:00.000Z' }),
    piece(4, 'top', { created: '2026-10-15T10:00:00.000Z' }),
    piece(5, 'top', { price: 999, created: '2020-10-15T10:00:00.000Z' }),
  ];
  const months = spending(items, 3, today);
  assert.deepEqual(months, [
    { month: '2026-09', total: 100, pieces: 1 },
    { month: '2026-10', total: 0, pieces: 0 },
    { month: '2026-11', total: 50.5, pieces: 2 },
  ]);
  assert.equal(spending(items, 12, today).length, 12);
});

test('bought and never worn: in the closet for more than 60 days, the dearest first', () => {
  const old = piece(1, 'top', { price: 30, created: '2026-06-01T10:00:00.000Z' });
  const dear = piece(2, 'outerwear', { price: 180, created: '2026-08-01T10:00:00.000Z' });
  const wornOnce = piece(3, 'top', { price: 60, created: '2026-06-01T10:00:00.000Z' });
  const fresh = piece(4, 'top', { price: 70, created: '2026-11-01T10:00:00.000Z' });
  const found = idle([old, dear, wornOnce, fresh], [worn('2026-07-01', [wornOnce])], 60, today);
  assert.deepEqual(found.items.map((i) => i.id), [dear.id, old.id]);
  assert.equal(found.value, 210);
});

test('the year in a few numbers', () => {
  const shirt = piece(1, 'top', { colors: ['white'], price: 40, created: '2026-03-01T10:00:00.000Z' });
  const jeans = piece(2, 'bottom', { colors: ['blue'], price: 90, created: '2025-03-01T10:00:00.000Z' });
  const outfit = { id: id(100), name: 'Ufficio', items: [shirt.id, jeans.id] };
  const wears = [
    { ...worn('2026-10-01', [shirt, jeans]), outfit: outfit.id },
    { ...worn('2026-10-02', [shirt, jeans]), outfit: outfit.id },
    worn('2026-11-01', [shirt]),
    worn('2025-11-01', [jeans]),
  ];
  assert.deepEqual(recapYears(wears), [2026, 2025]);
  const year = yearRecap([shirt, jeans], [outfit], wears, 2026);
  assert.equal(year.days, 3);
  assert.equal(year.wornPieces, 2);
  assert.deepEqual(year.mostWorn.map((e) => [e.item.id, e.times]), [[shirt.id, 3], [jeans.id, 2]]);
  assert.deepEqual(year.colors, [{ key: 'white', count: 3 }, { key: 'blue', count: 2 }]);
  assert.equal(year.topOutfit.outfit.id, outfit.id);
  assert.equal(year.topOutfit.times, 2);
  assert.equal(year.added, 1);
  assert.equal(year.spent, 40);
  assert.equal(year.best.item.id, shirt.id);
  assert.ok(Math.abs(year.best.cost - 40 / 3) < 1e-9);
  assert.equal(yearRecap([shirt, jeans], [outfit], wears, 2024).days, 0);
});

test('the suitcase packed by hand: only what was chosen, the kind Other too', () => {
  const items = [piece(1, 'top'), piece(2, 'bottom'), piece(3, 'other'), piece(4, 'shoes')];
  const trip = { nights: 3, occasions: ['everyday'], others: ['Serata romantica'], manual: true, days: [{ day: '2026-12-01', high: 5, low: 0, rain: 80 }], chosen: [] };
  assert.deepEqual(packingLines(items, trip), []);
  const lines = packingLines(items, { ...trip, chosen: [items[1].id, items[2].id] });
  assert.deepEqual(lines.map((l) => [l.category, l.count, l.items.length]), [['bottom', 1, 1], ['other', 1, 1]]);
  // Made by the app: the kinds the trip calls for show even when empty.
  const auto = packingLines(items, { ...trip, manual: false, chosen: [items[2].id] });
  assert.equal(auto[0].category, 'top');
  assert.equal(auto[0].items.length, 0);
  assert.ok(auto.some((l) => l.category === 'other'));
});

test('the ski gear is kept apart, and goes all together on a trip to the snow', () => {
  const tee = piece(1, 'top'), jeans = piece(2, 'bottom'), goggles = piece(3, 'ski'), helmet = piece(4, 'ski', { seasons: ['winter'] });
  const items = [tee, jeans, goggles, helmet];
  assert.ok(apart(goggles));
  // The grids: no kind is the everyday closet, the kind shows the gear.
  assert.deepEqual(items.filter((i) => showsKind(null, i)), [tee, jeans]);
  assert.deepEqual(items.filter((i) => showsKind('ski', i)), [goggles, helmet]);
  // Never worn since January, but neither the clear-out nor the numbers ask about it.
  assert.ok(!clearOut(items, [], 6, today).some((e) => apart(e.item)));
  assert.ok(clearOut(items, [], 6, today).some((e) => e.item === tee));
  assert.ok(!idle(items, [], 60, today).items.some(apart));
  assert.equal(washEvery(goggles), null);
  assert.ok(!seasonSwap(items, new Date(2026, 6, 15)).putAway.some(apart));
  assert.ok(!suggestions({ items, outfits: [], wears: [], today, seed: 3 }).some((idea) => idea.items.some((i) => apart(i) || i === goggles.id)));
  // The suitcase.
  const trip = { nights: 3, occasions: ['everyday'], days: [{ day: '2026-12-01', high: 0, low: -8, rain: 10 }], chosen: [] };
  assert.ok(!packingPlan(items, trip).includes(goggles.id));
  assert.ok(!packingReminders(trip).some(([text]) => text.startsWith('Skipass')));
  const snow = { ...trip, ski: true };
  assert.deepEqual(packingPlan(items, snow).slice(0, 2), [goggles.id, helmet.id]);
  assert.ok(packingReminders(snow).some(([text]) => text.startsWith('Skipass')));
  const lines = packingLines(items, { ...snow, chosen: [goggles.id, tee.id] });
  assert.deepEqual([lines[0].category, lines[0].count, lines[0].items.length], ['ski', 1, 1]);
});

test('the mixer: its strips, a shuffle that keeps what is locked, and the name of the outfit', () => {
  assert.deepEqual(mixKinds(false), ['top', 'bottom', 'shoes']);
  assert.deepEqual(mixKinds(true), ['dress', 'shoes']);
  assert.deepEqual(mixKinds(false, ['bag', 'outerwear']), ['outerwear', 'top', 'bottom', 'shoes', 'bag']);
  const old = piece(1, 'top', { created: '2026-01-01T10:00:00.000Z' });
  const fresh = piece(2, 'top', { created: '2026-03-01T10:00:00.000Z' });
  const away = piece(3, 'top', { stored: true });
  assert.deepEqual(mixPieces('top', [old, away, piece(4, 'bottom'), fresh]), [fresh, old]);

  const tops = [1, 2, 3, 4, 5].map((n) => piece(n, 'top', { colors: ['white'] }));
  const bottoms = [11, 12, 13, 14].map((n) => piece(n, 'bottom', { colors: ['black'] }));
  const shoes = [21, 22].map((n) => piece(n, 'shoes'));
  const strips = [{ kind: 'top', pieces: tops }, { kind: 'bottom', pieces: bottoms }, { kind: 'shoes', pieces: shoes }];
  const current = { top: tops[2].id, bottom: bottoms[0].id, shoes: shoes[0].id };
  const random = seeded(5);
  for (let n = 0; n < 20; n += 1) {
    const mix = mixShuffle(strips, current, ['top'], random);
    assert.equal(mix.top, tops[2].id);
    assert.notDeepEqual(mix, current);
    assert.equal(Object.keys(mix).length, 3);
  }
  // Colors that do not fight win over the ones that do.
  const red = piece(31, 'top', { colors: ['red'] }), green = piece(32, 'bottom', { colors: ['green'] }), black = piece(33, 'bottom', { colors: ['black'] });
  let calm = 0;
  for (let n = 0; n < 30; n += 1) {
    if (mixShuffle([{ kind: 'top', pieces: [red] }, { kind: 'bottom', pieces: [green, black] }], {}, [], random).bottom === black.id) calm += 1;
  }
  assert.ok(calm > 25);
  // One piece only, locked: there is nothing else to make.
  assert.deepEqual(mixShuffle([{ kind: 'top', pieces: [red] }], { top: red.id }, ['top'], random), { top: red.id });
  assert.equal(outfitNameFor([shoes[0], tops[0], bottoms[0]], (i) => i.name), 'top 1 + bottom 11');
});

test('an outfit seen in a photo is made again with the closet', () => {
  const jacket = piece(1, 'outerwear', { name: 'Giacca blu', colors: ['navy'] });
  const shirt = piece(2, 'top', { name: 'Camicia di lino', colors: ['white'] });
  const jeans = piece(3, 'bottom', { name: 'Jeans dritti', colors: ['blue'] });
  const sneakers = piece(4, 'shoes', { name: 'Sneakers bianche', colors: ['white'] });
  const list = [jacket, shirt, jeans, sneakers];
  const answer = aiObject('Here it is:\n```json\n' + JSON.stringify({ pieces: [
    { what: 'Giacca blu scuro', category: 'outerwear', colors: ['navy'], match: 1 },
    // The number as text, and a piece of the wrong kind proposed.
    { what: 'Maglietta bianca', category: 'top', colors: ['White', 'nonsense'], match: '3' },
    // Nothing proposed: the site finds the jeans by itself.
    { what: 'Jeans chiari', category: 'bottom', colors: ['blue'], match: 0 },
    { what: 'Stivaletti marroni', category: 'shoes', colors: ['brown'], match: 0 },
    // The same number twice, and a number that is not in the list.
    { what: 'Cappotto blu', category: 'outerwear', colors: ['navy'], match: 1 },
    { what: 'Cintura nera', category: 'whatever', colors: ['black'], match: 40 },
  ] }) + '\n```');
  const pieces = remakeRead(answer, list, list);
  assert.deepEqual(pieces.map((p) => p.match), [jacket.id, shirt.id, jeans.id, null, null, null]);
  assert.deepEqual(pieces[1].colors, ['white']);
  assert.equal(pieces[5].category, 'other');
  assert.equal(aiObject('no json here'), null);
  assert.deepEqual(remakeRead(null, [], []), []);
  assert.equal(remakeRead({ pieces: Array.from({ length: 20 }, (_, n) => ({ what: `Capo ${n}`, category: 'top' })) }, [], []).length, REMAKE_LIMIT);

  // The closest piece: the same kind, then a close color and the words of the name.
  const navy = piece(11, 'top', { name: 'Maglione blu', colors: ['navy'] });
  const red = piece(12, 'top', { name: 'Maglione rosso', colors: ['red'] });
  const away = piece(13, 'top', { name: 'Maglione azzurro', colors: ['lightblue'], stored: true });
  const trousers = piece(14, 'bottom', { name: 'Pantaloni azzurri', colors: ['lightblue'] });
  const closet = [red, navy, away, trousers];
  const seen = { what: 'Maglione azzurro', category: 'top', colors: ['lightblue'] };
  assert.equal(closestPiece(seen, closet), navy);
  assert.equal(closestPiece(seen, closet, new Set([navy.id.toUpperCase()])), null);
  assert.equal(closestPiece({ what: 'Polo', category: 'top', colors: ['lightblue'] }, closet), null);
  assert.ok(fitsKind('top', 'other') && fitsKind('top', 'outerwear') && !fitsKind('top', 'bottom'));
});

// ---------- 0.13 ----------

const dayBefore = (n) => dayKey(new Date(today.getFullYear(), today.getMonth(), today.getDate() - n));

test('inspirations: the boards once each, and the pictures of one', () => {
  const looks = [
    { id: id(1), board: 'Estate', created: '2026-06-01T10:00:00.000Z' },
    { id: id(2), board: ' estate ', created: '2026-06-03T10:00:00.000Z' },
    { id: id(3), board: 'Ufficio', created: '2026-06-02T10:00:00.000Z' },
    { id: id(4), board: '', created: '2026-06-04T10:00:00.000Z' },
  ];
  assert.deepEqual(boards(looks), ['Estate', 'Ufficio']);
  assert.deepEqual(looksOn(looks, 'estate').map((l) => l.id), [id(2), id(1)]);
  assert.deepEqual(looksOn(looks, '').map((l) => l.id), [id(4)]);
  assert.equal(looksOn(looks, null).length, 4);
  assert.equal(looksOn(looks, null)[0].id, id(4));
});

test('sizes: the usual one of each kind, and brand by brand with the exceptions marked', () => {
  const items = [
    piece(1, 'top', { brand: 'Linea', size: 'M' }),
    piece(2, 'top', { brand: 'linea', size: 'm ' }),
    piece(3, 'top', { brand: 'Basic Co.', size: 'L' }),
    piece(4, 'bottom', { brand: 'Linea', size: '32' }),
    piece(5, 'top', { brand: 'Senza taglia', size: '' }),
    piece(6, 'bag', { brand: '', size: 'U' }),
  ];
  const notes = [{ id: id(50), brand: '', category: 'shoes', size: '43' }, { id: id(51), brand: 'Vetta', category: 'top', size: 'l' }];
  assert.deepEqual(usualSizes(items, notes), [
    { category: 'top', size: 'M', count: 2, note: null },
    { category: 'bottom', size: '32', count: 1, note: null },
    { category: 'shoes', size: '43', count: 0, note: id(50) },
    { category: 'bag', size: 'U', count: 1, note: null },
  ]);
  const brands = sizeBrands(items, notes);
  assert.deepEqual(brands.map((b) => b.name), ['Basic Co.', 'Linea', 'Vetta']);
  assert.deepEqual(brands[0].entries, [{ category: 'top', size: 'L', count: 1, note: null, differs: true }]);
  assert.deepEqual(brands[1].entries.map((e) => [e.category, e.size, e.count, e.differs]), [['top', 'M', 2, false], ['bottom', '32', 1, false]]);
  assert.deepEqual(brands[2].entries, [{ category: 'top', size: 'L', count: 0, note: id(51), differs: true }]);
  // A tie goes to the newest piece.
  const tie = [piece(1, 'top', { size: 'M', created: '2026-01-01T10:00:00.000Z' }), piece(2, 'top', { size: 'L', created: '2026-02-01T10:00:00.000Z' })];
  assert.equal(usualSizes(tie)[0].size, 'L');
});

test('what is missing: the piece that goes with the most of what is there', () => {
  const closet = [
    piece(1, 'top', { colors: ['white'] }), piece(2, 'top', { colors: ['black'] }), piece(3, 'top', { colors: ['red'] }),
    piece(4, 'bottom', { colors: ['blue'] }), piece(5, 'shoes', { colors: ['white'] }),
    piece(6, 'ski', { colors: ['orange'] }),
  ];
  const found = gaps(closet, 'winter');
  assert.deepEqual(found.map((g) => g.id), ['outerwear-any-missing', 'bottom-black-balance', 'bottom-beige-balance', 'top-any-season']);
  assert.equal(found[0].unlocks, 3);
  assert.equal(found[1].unlocks, 3);
  assert.deepEqual(new Set(found[1].with), new Set([id(1), id(2), id(3)]));
  // In summer a coat matters less, and the tops are not too warm for it... but none is light either.
  assert.equal(gaps(closet, 'summer')[0].id, 'bottom-black-balance');
  // Too few pieces to say anything.
  assert.deepEqual(gaps(closet.slice(0, 3), 'winter'), []);
  assert.deepEqual(gaps([...closet.slice(0, 3), piece(6, 'ski')], 'winter'), []);
  // A strong color goes with the neutral ones and with denim, not with another strong color.
  const bottoms = [piece(1, 'bottom', { colors: ['blue'] }), piece(2, 'bottom', { colors: ['red'] }), piece(3, 'bottom', { colors: ['black'] })];
  assert.deepEqual(gapPartners('top', 'burgundy', bottoms).map((b) => b.id), [id(1), id(3)]);
  assert.equal(gapPartners('top', 'white', bottoms).length, 3);
});

test('what is missing: shoes, something dressed up, and nothing when the closet has it all', () => {
  const tops = ['white', 'black', 'grey', 'navy'].map((c, i) => piece(i + 1, 'top', { colors: [c], formality: 'casual', seasons: ['winter'] }));
  const bottoms = ['blue', 'black'].map((c, i) => piece(i + 10, 'bottom', { colors: [c], formality: 'casual' }));
  const closet = [...tops, ...bottoms, piece(20, 'shoes', { colors: ['white'], formality: 'casual' }), piece(21, 'outerwear', { colors: ['navy'], formality: 'casual' })];
  const found = gaps(closet, 'winter', 20);
  const shoes = found.find((g) => g.category === 'shoes');
  assert.equal(shoes.reason, 'shoes');
  assert.equal(shoes.color, 'black');
  assert.equal(shoes.unlocks, 8);
  assert.ok(found.some((g) => g.reason === 'formal'));
  assert.ok(found.every((g) => g.reason !== 'missing' && g.reason !== 'season'));
  // At most two for each kind of piece.
  for (const kind of ['top', 'bottom', 'shoes']) assert.ok(found.filter((g) => g.category === kind).length <= 2);
});

test('the streak: the open run, the longest ever, and today still to write', () => {
  const tee = piece(1, 'top');
  const days = (list) => list.map((n) => worn(dayBefore(n), [tee]));
  assert.deepEqual(streak(days([0, 1, 2, 5, 6, 7, 8]), today), { current: 3, best: 4, today: true });
  assert.deepEqual(streak(days([1, 2, 5]), today), { current: 2, best: 2, today: false });
  assert.deepEqual(streak(days([3, 4]), today), { current: 0, best: 2, today: false });
  assert.deepEqual(streak([], today), { current: 0, best: 0, today: false });
});

test('challenge: a month without buying', () => {
  const closet = [piece(1, 'top'), piece(2, 'bottom')];
  const run = { id: id(1), kind: 'noBuy', started: '2026-11-01' };
  let state = challengeState(run, closet, [], today);
  assert.deepEqual([state.status, state.progress, state.goal, state.daysLeft], ['running', 20, 30, 10]);
  // A piece added on the first day was there before; one added later ends it.
  const sameDay = piece(3, 'top', { created: '2026-11-01T18:00:00.000Z' });
  assert.equal(challengeState(run, [...closet, sameDay], [], today).status, 'running');
  const bought = piece(4, 'top', { created: new Date(2026, 10, 10, 12).toISOString() });
  state = challengeState(run, [...closet, bought], [], today);
  assert.deepEqual([state.status, state.ended, state.progress, state.daysLeft], ['lost', '2026-11-10', 9, 0]);
  state = challengeState(run, closet, [], new Date(2026, 11, 1));
  assert.deepEqual([state.status, state.ended, state.progress], ['won', '2026-12-01', 30]);
  assert.equal(challengeState({ kind: 'whatever', started: '2026-11-01' }, closet, [], today), null);
});

test('challenge: wear the forgotten pieces again', () => {
  const closet = [1, 2, 3, 4].map((n) => piece(n, 'top'));
  const recent = { id: id(900), day: '2026-10-20', items: [id(1)] };
  assert.deepEqual(forgotten(closet, [recent], '2026-11-01').map((i) => i.id), [id(2), id(3), id(4)]);
  assert.equal(rescueGoal(closet, [recent], new Date(2026, 10, 1)), 3);
  assert.equal(rescueGoal(closet.slice(0, 3), [recent], new Date(2026, 10, 1)), null);
  // New pieces and pieces put away are not forgotten.
  assert.equal(forgotten([piece(7, 'top', { created: '2026-10-15T10:00:00.000Z' }), piece(8, 'top', { stored: true })], [], '2026-11-01').length, 0);
  const run = { id: id(1), kind: 'rescue', started: '2026-11-01', goal: 3 };
  const two = [recent, { id: id(901), day: '2026-11-02', items: [id(2)] }, { id: id(902), day: '2026-11-05', items: [id(3), id(1)] }];
  let state = challengeState(run, closet, two, today);
  assert.deepEqual([state.status, state.progress, state.goal], ['running', 2, 3]);
  state = challengeState(run, closet, [...two, { id: id(903), day: '2026-11-10', items: [id(4)] }], today);
  assert.deepEqual([state.status, state.ended, state.progress], ['won', '2026-11-10', 3]);
  state = challengeState(run, closet, two, new Date(2026, 11, 5));
  assert.deepEqual([state.status, state.ended], ['lost', '2026-11-30']);
});

test('challenge: a week with ten pieces', () => {
  const tops = Array.from({ length: 12 }, (_, i) => piece(i + 1, 'top'));
  const jeans = piece(50, 'bottom');
  const shoes = Array.from({ length: 12 }, (_, i) => piece(i + 100, 'shoes'));
  const run = { id: id(1), kind: 'capsule', started: '2026-11-10' };
  const day = (n) => `2026-11-${String(10 + n).padStart(2, '0')}`;
  // Seven days, three tops and one pair of jeans; the shoes do not count.
  const week = Array.from({ length: 7 }, (_, i) => ({ id: id(900 + i), day: day(i), items: [tops[i % 3].id, jeans.id, shoes[i].id] }));
  let state = challengeState(run, [...tops, jeans, ...shoes], week, today);
  assert.deepEqual([state.status, state.ended, state.progress, state.pieces], ['won', '2026-11-16', 7, 4]);
  state = challengeState(run, [...tops, jeans, ...shoes], week.slice(0, 4), new Date(2026, 10, 14));
  assert.deepEqual([state.status, state.progress, state.pieces, state.daysLeft], ['running', 4, 4, 6]);
  // An eleventh piece ends it.
  const many = Array.from({ length: 6 }, (_, i) => ({ id: id(900 + i), day: day(i), items: [tops[i * 2].id, tops[i * 2 + 1].id] }));
  state = challengeState(run, [...tops, jeans], many, today);
  assert.deepEqual([state.status, state.ended], ['lost', '2026-11-15']);
  // Not enough days written in time.
  state = challengeState(run, [...tops, jeans], week.slice(0, 4), today);
  assert.deepEqual([state.status, state.ended], ['lost', '2026-11-19']);
});

test('challenge: never the same outfit, and the result that stays', () => {
  const t1 = piece(1, 'top');
  const t2 = piece(2, 'top');
  const jeans = piece(3, 'bottom');
  const s1 = piece(4, 'shoes');
  const s2 = piece(5, 'shoes');
  const closet = [t1, t2, jeans, s1, s2];
  const run = { id: id(1), kind: 'noRepeat', started: '2026-11-01' };
  const diary = [
    { id: id(900), day: '2026-11-01', items: [t1.id, jeans.id, s1.id] },
    { id: id(901), day: '2026-11-02', items: [t2.id, jeans.id] },
    // Other shoes are not another outfit.
    { id: id(902), day: '2026-11-03', items: [t1.id, jeans.id, s2.id] },
  ];
  let state = challengeState(run, closet, diary.slice(0, 2), today);
  assert.deepEqual([state.status, state.progress, state.goal], ['running', 2, 14]);
  state = challengeState(run, closet, diary, today);
  assert.deepEqual([state.status, state.ended], ['lost', '2026-11-03']);

  // Written down once it is over, and then it stays even if the diary changes.
  const settled = settleChallenges([run], closet, diary, today);
  assert.deepEqual(settled, [{ ...run, won: false, ended: '2026-11-03' }]);
  assert.equal(settleChallenges(settled, closet, diary, today), null);
  assert.equal(challengeState(settled[0], closet, diary.slice(0, 2), today).status, 'lost');
  assert.equal(settleChallenges([run], closet, diary.slice(0, 2), today), null);
  assert.equal(openChallenge('noRepeat', [run]), run);
  assert.equal(openChallenge('noRepeat', settled), null);
  assert.equal(openChallenge('noBuy', [run]), null);
});

test('trophies: worked out from the closet, the diary and the challenges won', () => {
  const tee = piece(1, 'top', { price: 6 });
  const diary = Array.from({ length: 8 }, (_, i) => worn(dayBefore(i), [tee], i < 3 ? { rating: 1 } : {}));
  const runs = [{ kind: 'noBuy', started: '2026-09-01', won: true }, { kind: 'capsule', started: '2026-10-01', won: false }];
  const list = Object.fromEntries(trophies([tee], [], diary, runs, today).map((tr) => [tr.id, tr]));
  assert.equal(list.first.earned, true);
  assert.deepEqual([list.streak7.value, list.streak7.earned], [7, true]);
  assert.deepEqual([list.streak30.value, list.streak30.earned], [8, false]);
  assert.deepEqual([list.wears30.value, list.wears30.goal], [8, 30]);
  assert.equal(list.paid.earned, true);
  assert.equal(list.rated20.value, 3);
  assert.equal(list['won-noBuy'].earned, true);
  assert.equal(list['won-capsule'].earned, false);
  assert.deepEqual([list.won5.value, list.won5.goal], [1, 5]);
  assert.equal(list.inuse.earned, false);
  // Eight pieces in ten worn in the last three months.
  const old = Array.from({ length: 10 }, (_, i) => piece(i + 1, 'top', { created: '2026-01-10T10:00:00.000Z' }));
  const used = old.slice(0, 8).map((p, i) => worn(dayBefore(i + 1), [p]));
  assert.equal(trophies(old, [], used, [], today).find((tr) => tr.id === 'inuse').earned, true);
  assert.equal(trophies(old, [], used.slice(0, 7), [], today).find((tr) => tr.id === 'inuse').earned, false);
});

test('your colors: what suits near the face, the closet in three, and the AI answer kept to the palette', () => {
  const autumn = { season: 'autumn', ...COLOR_SEASONS.autumn };
  const olive = piece(1, 'top', { colors: ['olive', 'black'] });
  const black = piece(2, 'outerwear', { colors: ['black'] });
  const white = piece(3, 'dress', { colors: ['white'] });
  const trousers = piece(4, 'bottom', { colors: ['black'] });
  const plain = piece(5, 'top');
  assert.equal(colorVerdict(olive, autumn), 'good');
  assert.equal(colorVerdict(black, autumn), 'avoid');
  assert.equal(colorVerdict(white, autumn), 'neutral');
  assert.equal(colorVerdict(trousers, autumn), null);
  assert.equal(colorVerdict(plain, autumn), null);
  const split = colorSplit([olive, black, white, trousers, plain, piece(6, 'ski', { colors: ['olive'] })], autumn);
  assert.deepEqual([split.good.length, split.avoid.length, split.neutral.length, split.share], [1, 1, 1, 33]);
  for (const season of Object.values(COLOR_SEASONS)) assert.ok(season.good.every((c) => !season.avoid.includes(c)));

  const words = { marrone: 'brown', nero: 'black' };
  const key = (w) => words[w] ?? (['olive', 'brown', 'black', 'orange', 'beige', 'pink'].includes(w) ? w : null);
  const read = colorsRead({ season: 'Deep Autumn', best: ['olive', 'Marrone', 'orange', 'glitter', 'olive'], avoid: ['nero', 'orange'], why: ' Pelle calda. ' }, key);
  assert.deepEqual(read, { season: 'autumn', good: ['olive', 'brown', 'orange'], avoid: ['black'], note: 'Pelle calda.', byAI: true });
  // Too few colors named: the ones of the season, without what it said to avoid.
  const filled = colorsRead({ season: 'winter', best: ['pink'], avoid: 'pink, beige' }, key);
  assert.deepEqual(filled.avoid, ['pink', 'beige']);
  assert.deepEqual(filled.good, COLOR_SEASONS.winter.good.filter((c) => c !== 'pink'));
  assert.equal(colorsRead({ season: '' }, key), null);
  assert.equal(colorsRead({}, key), null);
});

test('your colors weigh a little on the ideas of the day', () => {
  const ctx = { today, band: null, lastWorn: new Map(), affinity: new Map(), dirty: new Set() };
  const olive = piece(1, 'top', { colors: ['olive'] });
  const trousers = piece(2, 'bottom', { colors: ['olive'] });
  const plain = outfitScore([olive], ctx);
  assert.ok(outfitScore([olive], { ...ctx, good: new Set(['olive']) }) > plain);
  assert.ok(outfitScore([olive], { ...ctx, avoid: new Set(['olive']) }) < plain);
  // Not for what is worn far from the face.
  assert.equal(outfitScore([trousers], { ...ctx, avoid: new Set(['olive']) }), outfitScore([trousers], ctx));
});

test('try it on: the clothes first, five pieces at most, and the pictures named in order', () => {
  const pieces = [piece(1, 'bag'), piece(2, 'shoes'), piece(3, 'bottom'), piece(4, 'top'), piece(5, 'accessory'), piece(6, 'outerwear'), piece(7, 'dress')];
  assert.deepEqual(tryOnPieces(pieces).map((p) => p.category), ['dress', 'top', 'bottom', 'outerwear', 'shoes']);
  assert.equal(tryOnPieces(pieces).length, TRYON_LIMIT);
  const prompt = tryOnPrompt(['Maglietta nera', 'Jeans dritti']);
  assert.match(prompt, /image 2: Maglietta nera; image 3: Jeans dritti/);
  assert.match(prompt, /first image is a photo of a person/);
});
