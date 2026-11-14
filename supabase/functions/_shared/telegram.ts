const TELEGRAM_API = 'https://api.telegram.org/bot';

function getBotToken(): string {
  const token = Deno.env.get('TELEGRAM_BOT_TOKEN');
  if (!token) throw new Error('TELEGRAM_BOT_TOKEN not set');
  return token;
}

function getChannelId(): string {
  const id = Deno.env.get('TELEGRAM_CHANNEL_ID');
  if (!id) throw new Error('TELEGRAM_CHANNEL_ID not set');
  return id;
}

export type TelegramMediaType = 'image' | 'video' | 'audio' | 'document';

export interface TelegramFileResult {
  fileId: string;
  fileName: string;
  mime: string;
  size: number;
  type: TelegramMediaType;
}

/** Canonical mime for every extension chat media is allowed to use. */
const EXTENSION_MIME: Record<string, string> = {
  // images
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  // video
  mp4: 'video/mp4',
  mov: 'video/quicktime',
  // audio
  m4a: 'audio/mp4',
  aac: 'audio/aac',
  mp3: 'audio/mpeg',
  ogg: 'audio/ogg',
  wav: 'audio/wav',
  // documents
  zip: 'application/zip',
  rar: 'application/vnd.rar',
  '7z': 'application/x-7z-compressed',
  pdf: 'application/pdf',
  doc: 'application/msword',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  ppt: 'application/vnd.ms-powerpoint',
  pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  xls: 'application/vnd.ms-excel',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  txt: 'text/plain',
};

/** Fallbacks for the few mimes Telegram reports with an alternate spelling. */
const MIME_ALIASES: Record<string, string> = {
  'application/x-zip-compressed': 'application/zip',
  'application/x-rar-compressed': 'application/vnd.rar',
  'application/x-rar': 'application/vnd.rar',
  'audio/mp3': 'audio/mpeg',
  'audio/mp4a-latm': 'audio/mp4',
  'audio/x-m4a': 'audio/mp4',
  'audio/x-wav': 'audio/wav',
  'audio/wave': 'audio/wav',
  'audio/vnd.wave': 'audio/wav',
  'video/x-matroska': 'video/webm',
  'image/jpg': 'image/jpeg',
};

export function normaliseMime(mime: string): string {
  const value = (mime ?? '').trim().toLowerCase().split(';')[0];
  return MIME_ALIASES[value] ?? value;
}

export function extensionOf(fileName: string): string {
  const dot = (fileName ?? '').toLowerCase().lastIndexOf('.');
  return dot > 0 ? (fileName ?? '').toLowerCase().slice(dot + 1) : '';
}

export function mimeForExtension(fileName: string): string | null {
  return EXTENSION_MIME[extensionOf(fileName)] ?? null;
}

export function inferMime(fileName: string, fallback: string): string {
  return mimeForExtension(fileName) ?? normaliseMime(fallback);
}

export function inferType(mime: string): TelegramMediaType {
  const value = normaliseMime(mime);
  if (value.startsWith('video/')) return 'video';
  if (value.startsWith('audio/')) return 'audio';
  if (value.startsWith('image/')) return 'image';
  return 'document';
}

/**
 * Upload one file to Telegram via sendDocument.
 * Returns only the Telegram file metadata. No chat message is sent.
 */
export async function sendToTelegram(
  file: File,
  originalName: string,
): Promise<TelegramFileResult> {
  const token = getBotToken();
  const chatId = getChannelId();
  const mime = inferMime(originalName, file.type);
  const type = inferType(mime);

  const formData = new FormData();
  formData.append('chat_id', chatId);
  formData.append('document', file, originalName);

  const resp = await fetch(`${TELEGRAM_API}${token}/sendDocument`, {
    method: 'POST',
    body: formData,
  });

  if (!resp.ok) {
    const err = await resp.text();
    throw new Error(`Telegram sendDocument failed: ${resp.status} ${err}`);
  }

  const data = await resp.json();
  if (!data.ok || !data.result?.document?.file_id) {
    throw new Error('Telegram response missing file_id');
  }

  const doc = data.result.document;
  return {
    fileId: doc.file_id,
    fileName: doc.file_name ?? originalName,
    mime: normaliseMime(doc.mime_type ?? '') || mime,
    size: doc.file_size ?? file.size,
    type,
  };
}

/**
 * getFile is one extra round trip to Telegram on every single media read, so
 * the resolved `file_path` is memoised per file_id. Telegram guarantees the
 * path stays valid for at least an hour; 30 minutes is a safe window.
 */
const FILE_PATH_TTL_MS = 30 * 60 * 1000;
/**
 * Hard ceiling on cached paths. `fileId` is caller-supplied, so without a cap a
 * client that varies it across requests can grow this map without bound and
 * exhaust the isolate's memory. Eviction is oldest-insertion-first, which for a
 * uniformly-TTL'd map is a correct FIFO approximation of LRU.
 */
const FILE_PATH_CACHE_MAX = 2000;
const filePathCache = new Map<string, { path: string; expiresAt: number }>();

function pruneFilePathCache(now: number): void {
  if (filePathCache.size <= FILE_PATH_CACHE_MAX) return;
  for (const [key, entry] of filePathCache) {
    if (entry.expiresAt <= now) filePathCache.delete(key);
  }
  // Still over the cap after dropping expired entries: evict oldest insertions.
  while (filePathCache.size > FILE_PATH_CACHE_MAX) {
    const oldest = filePathCache.keys().next();
    if (oldest.done) break;
    filePathCache.delete(oldest.value);
  }
}

async function resolveFilePath(token: string, fileId: string): Promise<string> {
  const cached = filePathCache.get(fileId);
  if (cached && cached.expiresAt > Date.now()) return cached.path;

  const fileResp = await fetch(
    `${TELEGRAM_API}${token}/getFile?file_id=${encodeURIComponent(fileId)}`,
  );
  if (!fileResp.ok) {
    const err = await fileResp.text();
    throw new Error(`Telegram getFile failed: ${fileResp.status} ${err}`);
  }
  const fileData = await fileResp.json();
  if (!fileData.ok || !fileData.result?.file_path) {
    throw new Error('Telegram getFile response missing file_path');
  }

  const filePath: string = fileData.result.file_path;
  const now = Date.now();
  filePathCache.set(fileId, { path: filePath, expiresAt: now + FILE_PATH_TTL_MS });
  pruneFilePathCache(now);
  return filePath;
}

/**
 * Stream a previously uploaded Telegram file back to the client.
 *
 * Content-Type comes from the stored extension, never from the request.
 *
 * `downloadName` lets the caller supply the name it actually wants the browser
 * or file manager to see. Telegram's `file_path` last segment is the `file_id`,
 * NOT the original filename, so deriving the name from it (as an earlier revision
 * did) both re-disclosed the private `file_id` on every single download via
 * Content-Disposition and handed the user a meaningless name. Callers that know
 * the real name should pass it; otherwise a neutral, non-identifying name is
 * derived from the extension only.
 */
export async function getTelegramFileStream(
  fileId: string,
  downloadName?: string,
): Promise<{ stream: ReadableStream; mime: string; fileName: string; size: number }> {
  const token = getBotToken();

  const filePath = await resolveFilePath(token, fileId);
  const fileUrl = `https://api.telegram.org/file/bot${token}/${filePath}`;

  const downloadResp = await fetch(fileUrl);
  if (!downloadResp.ok) {
    const err = await downloadResp.text();
    throw new Error(`Telegram file download failed: ${downloadResp.status} ${err}`);
  }

  const bytes = new Uint8Array(await downloadResp.arrayBuffer());

  // Sniff mime from magic bytes when Telegram's path/headers give nothing usable.
  function sniffMime(b: Uint8Array): string | null {
    if (b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
    if (b.length >= 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'image/png';
    if (b.length >= 12 && b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 && b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50) return 'image/webp';
    return null;
  }

  const pathExt = filePath.includes('.') ? filePath.slice(filePath.lastIndexOf('.') + 1) : '';
  const mime =
    (pathExt ? mimeForExtension(`x.${pathExt}`) : null) ??
    sniffMime(bytes) ??
    (normaliseMime(downloadResp.headers.get('content-type') ?? '') || 'application/octet-stream');

  const fallbackName = mimeToExtension(mime) ? `file.${mimeToExtension(mime)}` : 'file';
  const fileName = sanitiseDownloadName(downloadName) ?? fallbackName;

  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(bytes);
      controller.close();
    },
  });

  return {
    stream,
    mime,
    fileName,
    size: bytes.length,
  };
}

/** Canonical extension for the mimes this backend produces, for name building. */
const MIME_EXTENSION: Record<string, string> = {
  'application/zip': 'zip',
  'application/pdf': 'pdf',
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'video/mp4': 'mp4',
  'audio/mp4': 'm4a',
  'audio/mpeg': 'mp3',
  'text/plain': 'txt',
};

function mimeToExtension(mime: string): string {
  return MIME_EXTENSION[normaliseMime(mime)] ?? '';
}

/**
 * Reduce a caller-supplied download name to a bare, safe filename.
 *
 * Strips any directory component and every character outside a conservative
 * allow-list, including CR and LF so a crafted name can never inject a header
 * into `Content-Disposition`. Returns null when nothing usable remains.
 */
export function sanitiseDownloadName(raw: string | undefined): string | null {
  if (!raw) return null;
  const base = raw.split(/[\\/]/).pop() ?? '';
  const cleaned = base.replace(/[^A-Za-z0-9._ -]/g, '').replace(/^\.+/, '').trim();
  if (!cleaned || cleaned === '.' || cleaned === '..') return null;
  return cleaned.slice(0, 120);
}
