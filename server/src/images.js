// "Provalo addosso": the outfit drawn on a photo of the person by a service that makes pictures.
// The server speaks the OpenAI way of asking for it (POST <address>/images/edits with the pictures
// and what to do with them), which OpenAI and the programs that copy its API understand.

/** The address of a picture service with its /v1: "https://api.openai.com" → "https://api.openai.com/v1". */
export function imageBase(text) {
  let value = String(text ?? '').trim();
  if (!value) return '';
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(value)) value = `http://${value}`;
  let parsed;
  try {
    parsed = new URL(value);
  } catch {
    return null;
  }
  if (!['http:', 'https:'].includes(parsed.protocol) || !parsed.hostname || value.length > 300) return null;
  const pathname = parsed.pathname.replace(/\/+$/, '');
  return `${parsed.protocol}//${parsed.host}${/\/v1(\/|$)/.test(`${pathname}/`) ? pathname : `${pathname}/v1`}`;
}

/** 'png' or 'jpg' from the first bytes of a picture; null for anything else. */
export function imageKind(bytes) {
  if (!Buffer.isBuffer(bytes) || bytes.length < 100) return null;
  if (bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'png';
  if (bytes[0] === 0xff && bytes[1] === 0xd8) return 'jpg';
  return null;
}

/**
 * Asks the service for one picture made from `images` (the person first, then the clothes) and
 * `prompt`. Returns its bytes. `fetcher` is fetch, or a stand-in for the tests.
 */
export async function editImage({ base, model, key = '', prompt, images, fetcher = fetch, timeoutMs = 400_000 }) {
  const form = new FormData();
  form.set('model', model);
  form.set('prompt', prompt);
  form.set('n', '1');
  images.forEach((bytes, index) => {
    const kind = imageKind(bytes) ?? 'jpg';
    form.append('image[]', new Blob([bytes], { type: kind === 'png' ? 'image/png' : 'image/jpeg' }), `${index}.${kind}`);
  });
  const response = await fetcher(`${base}/images/edits`, {
    method: 'POST',
    headers: key ? { authorization: `Bearer ${key}` } : {},
    body: form,
    signal: AbortSignal.timeout(timeoutMs),
  });
  const raw = await response.text();
  let json = null;
  try {
    json = JSON.parse(raw);
  } catch {
    // Not JSON: an error page of a proxy, most likely.
  }
  if (!response.ok) {
    const detail = typeof json?.error === 'string' ? json.error : json?.error?.message;
    throw new Error(detail ? String(detail).slice(0, 300) : `HTTP ${response.status}`);
  }
  const first = json?.data?.[0];
  if (typeof first?.b64_json === 'string' && first.b64_json) {
    const bytes = Buffer.from(first.b64_json, 'base64');
    if (imageKind(bytes)) return bytes;
  }
  if (typeof first?.url === 'string' && /^https?:\/\//i.test(first.url)) {
    const picture = await fetcher(first.url, { signal: AbortSignal.timeout(120_000) });
    if (picture.ok) {
      const bytes = Buffer.from(await picture.arrayBuffer());
      if (imageKind(bytes)) return bytes;
    }
  }
  throw new Error('nessuna immagine nella risposta');
}
