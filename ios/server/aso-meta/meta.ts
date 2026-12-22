// Pure helpers for aso-meta: turn an App Store lookup result into a snapshot, fingerprint it, and
// work out what changed between two snapshots. No I/O here so it can be tested with node.

export type Snapshot = {
  name: string;
  developer: string;
  iconUrl: string | null;
  iconHash: string | null;
  description: string;
  version: string | null;
  releaseNotes: string | null;
  releasedAt: string | null;
  genre: string | null;
  price: string | null;
  screenshots: string[];
  ipadScreenshots: string[];
};

export type Field = "icon" | "name" | "developer" | "description" | "version" | "screenshots" | "ipadScreenshots" | "price" | "genre";

export type Change = { field: Field; before: unknown; after: unknown };

export type Entry = { at: string; first: boolean; changes: Change[]; snapshot: Snapshot };

const str = (v: unknown) => (typeof v === "string" ? v : "");
const strs = (v: unknown) => (Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : []);

export function parseLookup(r: Record<string, unknown>): Snapshot {
  return {
    name: str(r.trackName).trim(),
    developer: str(r.sellerName || r.artistName).trim(),
    iconUrl: str(r.artworkUrl512 || r.artworkUrl100) || null,
    iconHash: null,
    description: str(r.description).replace(/\r\n/g, "\n").trim(),
    version: str(r.version) || null,
    releaseNotes: str(r.releaseNotes).trim() || null,
    releasedAt: str(r.currentVersionReleaseDate) || null,
    genre: str(r.primaryGenreName) || null,
    price: str(r.formattedPrice) || null,
    screenshots: strs(r.screenshotUrls),
    ipadScreenshots: strs(r.ipadScreenshotUrls),
  };
}

/** A screenshot's identity without the size Apple serves it at: ".../1-iOS-Home.png/392x696bb.jpg" → ".../1-iOS-Home.png". */
export function imageKey(url: string): string {
  return url.replace(/^https?:\/\/is\d+(-ssl)?\.mzstatic\.com/, "").replace(/\/[^/]*\d+x\d+[^/]*$/, "");
}

/** Icon identity: the picture's fingerprint when there is one (Apple gives each build a new URL), else its URL. */
const iconKey = (s: Snapshot) => s.iconHash ?? (s.iconUrl ? imageKey(s.iconUrl) : "");

export function fingerprint(s: Snapshot): string {
  return JSON.stringify([
    iconKey(s), s.name, s.developer, s.description, s.version, s.genre, s.price,
    s.screenshots.map(imageKey), s.ipadScreenshots.map(imageKey),
  ]);
}

/** 64-bit average hash of an 8×8 grayscale image (64 values 0–255), as 16 hex digits. */
export function averageHash(gray: ArrayLike<number>): string {
  if (gray.length !== 64) throw new Error("need 64 pixels");
  let mean = 0;
  for (let i = 0; i < 64; i++) mean += gray[i];
  mean /= 64;
  let hex = "";
  for (let i = 0; i < 64; i += 4) {
    let n = 0;
    for (let j = 0; j < 4; j++) n = (n << 1) | (gray[i + j] > mean ? 1 : 0);
    hex += n.toString(16);
  }
  return hex;
}

export function hamming(a: string, b: string): number {
  if (a.length !== b.length) return 64;
  let d = 0;
  for (let i = 0; i < a.length; i++) {
    let x = parseInt(a[i], 16) ^ parseInt(b[i], 16);
    while (x) { d += x & 1; x >>= 1; }
  }
  return d;
}

/** Icons whose hashes differ by only a few bits are the same picture re-encoded. */
export const sameIcon = (a: Snapshot, b: Snapshot) =>
  a.iconHash && b.iconHash ? hamming(a.iconHash, b.iconHash) <= 6 : iconKey(a) === iconKey(b);

const sameList = (a: string[], b: string[]) => a.length === b.length && a.every((u, i) => imageKey(u) === imageKey(b[i]));

export function diff(prev: Snapshot, next: Snapshot): Change[] {
  const out: Change[] = [];
  if (!sameIcon(prev, next)) out.push({ field: "icon", before: prev.iconUrl, after: next.iconUrl });
  if (prev.name !== next.name) out.push({ field: "name", before: prev.name, after: next.name });
  if (prev.developer !== next.developer) out.push({ field: "developer", before: prev.developer, after: next.developer });
  if (!sameList(prev.screenshots, next.screenshots)) out.push({ field: "screenshots", before: prev.screenshots, after: next.screenshots });
  if (!sameList(prev.ipadScreenshots, next.ipadScreenshots)) out.push({ field: "ipadScreenshots", before: prev.ipadScreenshots, after: next.ipadScreenshots });
  if (prev.description !== next.description) out.push({ field: "description", before: prev.description, after: next.description });
  if (prev.version !== next.version) out.push({ field: "version", before: prev.version, after: { version: next.version, notes: next.releaseNotes } });
  if (prev.price !== next.price) out.push({ field: "price", before: prev.price, after: next.price });
  if (prev.genre !== next.genre) out.push({ field: "genre", before: prev.genre, after: next.genre });
  return out;
}

/** Whether `next` is worth storing after `prev`: something a person would see changed. */
export const changed = (prev: Snapshot | null, next: Snapshot) => !prev || diff(prev, next).length > 0;

/** Snapshots oldest-first → timeline newest-first, each with what changed since the one before. */
export function timeline(rows: { at: string; snapshot: Snapshot }[]): Entry[] {
  const out: Entry[] = rows.map((r, i) => ({
    at: r.at,
    first: i === 0,
    changes: i === 0 ? [] : diff(rows[i - 1].snapshot, r.snapshot),
    snapshot: r.snapshot,
  }));
  return out.filter((e) => e.first || e.changes.length).reverse();
}

export const validCountry = (c: unknown) => typeof c === "string" && /^[a-z]{2}$/.test(c);
export const validAppId = (v: unknown) => Number.isSafeInteger(Number(v)) && Number(v) > 0;

/**
 * Grayscale pixels of a small 8-bit, non-interlaced RGB or RGBA PNG (what Apple's image service sends for
 * ".../8x8bb.png"). Uses the platform's DecompressionStream, so it runs the same in Deno and node.
 */
export async function pngGray(bytes: Uint8Array): Promise<number[]> {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (view.getUint32(0) !== 0x89504e47) throw new Error("not a png");
  let at = 8, width = 0, height = 0, channels = 0;
  const idat: Uint8Array[] = [];
  while (at + 8 <= bytes.length) {
    const len = view.getUint32(at);
    const type = String.fromCharCode(...bytes.subarray(at + 4, at + 8));
    const data = bytes.subarray(at + 8, at + 8 + len);
    if (type === "IHDR") {
      width = view.getUint32(at + 8);
      height = view.getUint32(at + 12);
      const depth = data[8], color = data[9], interlace = data[12];
      if (depth !== 8 || interlace !== 0 || (color !== 2 && color !== 6)) throw new Error("unsupported png");
      channels = color === 2 ? 3 : 4;
    } else if (type === "IDAT") idat.push(data);
    else if (type === "IEND") break;
    at += 12 + len;
  }
  const inflated = new Uint8Array(await new Response(new Blob(idat).stream().pipeThrough(new DecompressionStream("deflate"))).arrayBuffer());
  const stride = width * channels;
  const out = new Uint8Array(width * height * channels);
  for (let y = 0; y < height; y++) {
    const filter = inflated[y * (stride + 1)];
    const src = inflated.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    for (let x = 0; x < stride; x++) {
      const a = x >= channels ? out[y * stride + x - channels] : 0;
      const b = y > 0 ? out[(y - 1) * stride + x] : 0;
      const c = x >= channels && y > 0 ? out[(y - 1) * stride + x - channels] : 0;
      let v = src[x];
      if (filter === 1) v += a;
      else if (filter === 2) v += b;
      else if (filter === 3) v += (a + b) >> 1;
      else if (filter === 4) {
        const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
        v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
      out[y * stride + x] = v & 255;
    }
  }
  return Array.from({ length: width * height }, (_, i) =>
    0.299 * out[i * channels] + 0.587 * out[i * channels + 1] + 0.114 * out[i * channels + 2]);
}
