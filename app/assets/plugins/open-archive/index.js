// Internet Archive 开放音频（官方小插件，API 1.2）。
//
// 仅访问 archive.org 公开的公版 / Creative Commons 音频接口（无需 API Key）：
// - search: 检索 mediatype:audio 公开条目；
// - browse: 浏览精选合集（开源独立音乐 / Live 现场 / 78rpm 黑胶 / LibriVox 有声书等）；
// - stream: 按偏好音质（无损 FLAC 优先或有损流畅优先）解析可直连的 HTTPS 音频流地址。

const BASE_URL = "https://archive.org";

const COLLECTIONS = [
  { id: "audio_music", titleKey: "collection.audio_music.title", subtitleKey: "collection.audio_music.subtitle" },
  { id: "etree", titleKey: "collection.etree.title", subtitleKey: "collection.etree.subtitle" },
  { id: "78rpm", titleKey: "collection.78rpm.title", subtitleKey: "collection.78rpm.subtitle" },
  { id: "librivoxaudio", titleKey: "collection.librivoxaudio.title", subtitleKey: "collection.librivoxaudio.subtitle" },
  { id: "audio_bookspoetry", titleKey: "collection.audio_bookspoetry.title", subtitleKey: "collection.audio_bookspoetry.subtitle" },
  { id: "opensource_audio", titleKey: "collection.opensource_audio.title", subtitleKey: "collection.opensource_audio.subtitle" },
];

const VALID_SORTS = new Set(["downloads desc", "avg_rating desc", "addeddate desc"]);

const MIME_BY_EXT = {
  flac: "audio/flac",
  mp3: "audio/mpeg",
  m4a: "audio/mp4",
  ogg: "audio/ogg",
  oga: "audio/ogg",
  opus: "audio/opus",
  wav: "audio/wav",
};

function text(key, fallback) {
  if (typeof host !== "undefined" && typeof host.t === "function") {
    const localized = host.t(key);
    if (localized && localized !== key) return localized;
  }
  return fallback;
}

function normalizeArtists(creator) {
  if (Array.isArray(creator)) {
    const list = creator.map((v) => String(v || "").trim()).filter(Boolean);
    if (list.length > 0) return list;
  } else if (typeof creator === "string" && creator.trim().length > 0) {
    return [creator.trim()];
  }
  return [text("artist.unknown", "Internet Archive")];
}

function normalizeTitle(title, fallbackId) {
  if (Array.isArray(title)) {
    const first = title.map((v) => String(v || "").trim()).find(Boolean);
    if (first) return first;
  } else if (typeof title === "string" && title.trim().length > 0) {
    return title.trim();
  }
  return fallbackId;
}

function encodePathSegments(relativePath) {
  return String(relativePath || "")
    .split("/")
    .filter((segment) => segment.length > 0)
    .map((segment) => encodeURIComponent(segment))
    .join("/");
}

function parsePage(cursor) {
  const n = Number.parseInt(String(cursor || "1"), 10);
  return Number.isFinite(n) && n >= 1 ? n : 1;
}

function sanitizeQuery(raw) {
  return String(raw || "")
    .replace(/[()[\]{}\x22\\]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function parseDurationMs(rawLength) {
  if (rawLength == null) return 0;
  const s = String(rawLength).trim();
  if (!s) return 0;
  if (/^\d+(?:\.\d+)?$/.test(s)) {
    const sec = Number.parseFloat(s);
    return Number.isFinite(sec) && sec > 0 ? Math.round(sec * 1000) : 0;
  }
  const parts = s.split(":").map((p) => Number.parseFloat(p));
  if (parts.some((n) => !Number.isFinite(n) || n < 0)) return 0;
  if (parts.length === 2) return Math.round((parts[0] * 60 + parts[1]) * 1000);
  if (parts.length === 3) return Math.round((parts[0] * 3600 + parts[1] * 60 + parts[2]) * 1000);
  return 0;
}

function fileExtension(name) {
  const idx = String(name || "").lastIndexOf(".");
  if (idx < 0) return "";
  return String(name).slice(idx + 1).toLowerCase();
}

function scoreAudioCandidate(file, preferLossless) {
  const name = String(file?.name || "");
  if (!name || name.startsWith("__") || name.includes("/._")) return -1;
  const ext = fileExtension(name);
  if (!MIME_BY_EXT[ext]) return -1;

  const lower = name.toLowerCase();
  const isDerivative = String(file?.source || "").toLowerCase() === "derivative";
  const isLowPreview = lower.includes("_64kb") || lower.includes("_sample") || lower.includes("spectrogram");

  let score = 0;
  if (preferLossless) {
    if (ext === "flac") score = 100;
    else if (ext === "wav") score = 85;
    else if (ext === "m4a" || ext === "opus") score = 75;
    else if (ext === "mp3") score = 70;
    else if (ext === "ogg" || ext === "oga") score = 65;
  } else {
    if (ext === "mp3") score = 100;
    else if (ext === "m4a" || ext === "opus") score = 95;
    else if (ext === "ogg" || ext === "oga") score = 90;
    else if (ext === "flac") score = 70;
    else if (ext === "wav") score = 50;
  }
  if (!isDerivative) score += 8;
  if (isLowPreview) score -= 40;
  const durationMs = parseDurationMs(file?.length);
  if (durationMs >= 15000) score += 5;
  return score;
}

async function queryArchive(luceneQuery, page, limit, sort) {
  const query = {
    q: luceneQuery,
    "fl[]": "identifier,title,creator",
    rows: Math.min(Math.max(Number(limit) || 25, 1), 50),
    page,
    output: "json",
  };
  if (sort) {
    query["sort[]"] = sort;
  }
  const res = await host.http.get(`${BASE_URL}/advancedsearch.php`, {
    query,
    headers: { Accept: "application/json" },
  });
  if (res.status === 429) {
    throw new PluginError("rateLimited", text("error.rateLimited", "Rate limited by Internet Archive"));
  }
  if (res.status < 200 || res.status >= 300) {
    throw new PluginError("unavailable", `Internet Archive HTTP ${res.status}`);
  }
  const body = await res.json();
  const docs = Array.isArray(body?.response?.docs) ? body.response.docs : [];
  const numFound = Number(body?.response?.numFound || 0);
  const rows = query.rows;
  const hasMore = page * rows < numFound && docs.length >= rows;
  return {
    docs,
    next: hasMore ? String(page + 1) : undefined,
  };
}

function docToTrack(doc, albumFallback) {
  const id = String(doc?.identifier || "").trim();
  if (!id) return null;
  return {
    id,
    title: normalizeTitle(doc?.title, id),
    artists: normalizeArtists(doc?.creator),
    album: albumFallback || undefined,
    artworkUrl: `${BASE_URL}/services/img/${encodeURIComponent(id)}`,
  };
}

export async function search({ query, cursor, limit }) {
  const cleaned = sanitizeQuery(query);
  if (!cleaned) return { items: [] };
  const page = parsePage(cursor);
  const { docs, next } = await queryArchive(
    `(${cleaned}) AND mediatype:audio`,
    page,
    limit || 25,
    "downloads desc",
  );
  const items = [];
  for (const doc of docs) {
    const track = docToTrack(doc);
    if (track) items.push(track);
  }
  return next ? { items, next } : { items };
}

export async function browse({ path, cursor, limit }) {
  const rawPath = String(path || "").trim();
  if (!rawPath) {
    return {
      items: COLLECTIONS.map((col) => ({
        kind: "playlist",
        id: `collection:${col.id}`,
        title: text(col.titleKey, col.id),
        subtitle: text(col.subtitleKey, ""),
      })),
    };
  }

  if (rawPath.startsWith("collection:")) {
    const slug = rawPath.slice("collection:".length).replace(/[^a-zA-Z0-9_-]/g, "");
    if (!slug) {
      throw new PluginError("unsupported", "Invalid collection path");
    }
    const configuredSort = String(host.setting("defaultSort") || "downloads desc");
    const sort = VALID_SORTS.has(configuredSort) ? configuredSort : "downloads desc";
    const colMeta = COLLECTIONS.find((c) => c.id === slug);
    const albumLabel = colMeta ? text(colMeta.titleKey, slug) : slug;
    const page = parsePage(cursor);
    const { docs, next } = await queryArchive(
      `collection:${slug} AND mediatype:audio`,
      page,
      limit || 30,
      sort,
    );
    const items = [];
    for (const doc of docs) {
      const track = docToTrack(doc, albumLabel);
      if (track) {
        items.push({ kind: "track", ...track });
      }
    }
    return next ? { items, next } : { items };
  }

  throw new PluginError("unsupported", `Unsupported browse path: ${rawPath}`);
}

export async function stream({ id, quality }) {
  const rawId = String(id || "").trim();
  if (!rawId) {
    throw new PluginError("unavailable", text("error.unavailable", "Track ID is empty"));
  }
  const sep = rawId.indexOf("::");
  if (sep > 0) {
    const identifier = rawId.slice(0, sep);
    const fileName = rawId.slice(sep + 2);
    const ext = fileExtension(fileName);
    return {
      url: `${BASE_URL}/download/${encodeURIComponent(identifier)}/${encodePathSegments(fileName)}`,
      mimeType: MIME_BY_EXT[ext] || "audio/mpeg",
    };
  }

  const res = await host.http.get(`${BASE_URL}/metadata/${encodeURIComponent(rawId)}/files`, {
    headers: { Accept: "application/json" },
  });
  if (res.status === 429) {
    throw new PluginError("rateLimited", text("error.rateLimited", "Rate limited by Internet Archive"));
  }
  if (res.status < 200 || res.status >= 300) {
    throw new PluginError("unavailable", text("error.unavailable", "Audio metadata unavailable"));
  }
  const data = await res.json();
  const files = Array.isArray(data?.result) ? data.result : [];
  const settingLossless = host.setting("preferLossless");
  const preferLossless =
    quality === "lossless" || (quality !== "low" && settingLossless !== false);

  let best = null;
  let bestScore = -1;
  for (const file of files) {
    const score = scoreAudioCandidate(file, preferLossless);
    if (score > bestScore) {
      bestScore = score;
      best = file;
    }
  }
  if (!best || !best.name) {
    throw new PluginError("unavailable", text("error.unavailable", "No playable audio file found"));
  }
  const ext = fileExtension(best.name);
  return {
    url: `${BASE_URL}/download/${encodeURIComponent(rawId)}/${encodePathSegments(best.name)}`,
    mimeType: MIME_BY_EXT[ext] || "audio/mpeg",
  };
}
