type JsonRecord = Record<string, unknown>;

const corsHeaders = (origin: string | null) => ({
  "Access-Control-Allow-Origin": origin ?? "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
});

const operations: Record<string, Record<string, (id?: string) => string>> = {
  kinopoisk: {
    "movie-list": () => "/movie",
    "movie-search": () => "/movie/search",
    "movie-details": (id) => `/movie/${id}`,
    seasons: () => "/season",
  },
  youtube: {
    search: () => "/search",
    videos: () => "/videos",
  },
};

const allowedParameters: Record<string, Record<string, Set<string>>> = {
  kinopoisk: {
    "movie-list": new Set([
      "page",
      "limit",
      "selectFields",
      "sortField",
      "sortType",
      "isSeries",
      "type",
      "rating.kp",
    ]),
    "movie-search": new Set(["page", "limit", "query"]),
    "movie-details": new Set(),
    seasons: new Set(["movieId", "page", "limit", "sortField", "sortType"]),
  },
  youtube: {
    search: new Set([
      "part",
      "q",
      "type",
      "maxResults",
      "relevanceLanguage",
      "videoCaption",
      "videoEmbeddable",
      "order",
      "pageToken",
      "videoCategoryId",
      "channelId",
    ]),
    videos: new Set([
      "part",
      "id",
      "chart",
      "regionCode",
      "videoCategoryId",
      "maxResults",
    ]),
  },
};

function isRecord(value: unknown): value is JsonRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isAllowedOrigin(origin: string): boolean {
  try {
    const url = new URL(origin);
    return url.origin === "https://verge88.github.io" ||
      url.hostname === "localhost" ||
      url.hostname === "127.0.0.1";
  } catch {
    return false;
  }
}

function addParameters(
  target: URL,
  provider: string,
  operation: string,
  parameters: unknown,
): void {
  if (!isRecord(parameters)) throw new Error("Invalid parameters");
  const allowed = allowedParameters[provider]?.[operation];
  if (!allowed) throw new Error("Unsupported operation");

  for (const [key, value] of Object.entries(parameters)) {
    if (!allowed.has(key)) throw new Error(`Unsupported parameter: ${key}`);
    const values = Array.isArray(value) ? value : [value];
    if (
      values.length === 0 ||
      values.length > 20 ||
      values.some((entry) => typeof entry !== "string" || entry.length > 2048)
    ) {
      throw new Error(`Invalid parameter: ${key}`);
    }
    if (Array.isArray(value) && key !== "selectFields") {
      throw new Error(`Invalid parameter: ${key}`);
    }
    const strings: string[] = [];
    for (const entry of values) {
      if (typeof entry !== "string") {
        throw new Error(`Invalid parameter: ${key}`);
      }
      strings.push(entry);
    }
    if (
      ["page", "limit", "maxResults"].includes(key) &&
      strings.some((entry) => {
        const number = Number(entry);
        const maximum = key === "maxResults" ? 50 : 100;
        return !Number.isInteger(number) || number < 1 || number > maximum;
      })
    ) {
      throw new Error(`Invalid parameter: ${key}`);
    }
    if (
      ["q", "query"].includes(key) &&
      strings.some((entry) => entry.trim().length === 0 || entry.length > 200)
    ) {
      throw new Error(`Invalid parameter: ${key}`);
    }
    if (
      key === "id" &&
      strings.some((entry) =>
        entry.split(",").length > 50 ||
        !/^[\w,-]+$/.test(entry)
      )
    ) {
      throw new Error("Invalid video ids");
    }
    for (const entry of strings) {
      target.searchParams.append(key, entry);
    }
  }
}

async function getUserId(authorization: string): Promise<string | null> {
  const projectUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!projectUrl || !anonKey) return null;
  try {
    const response = await fetch(`${projectUrl}/auth/v1/user`, {
      headers: { "apikey": anonKey, "Authorization": authorization },
      signal: AbortSignal.timeout(8_000),
    });
    if (!response.ok) return null;
    const user = await response.json();
    return typeof user.id === "string" &&
        /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
          user.id,
        )
      ? user.id
      : null;
  } catch {
    return null;
  }
}
async function consumeQuota(userId: string): Promise<boolean | null> {
  const projectUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!projectUrl || !serviceKey) return null;

  const response = await fetch(
    `${projectUrl}/rest/v1/rpc/consume_provider_proxy_quota`,
    {
      method: "POST",
      headers: {
        "apikey": serviceKey,
        "Authorization": `Bearer ${serviceKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ p_user_id: userId, p_limit: 60 }),
      signal: AbortSignal.timeout(8_000),
    },
  );
  if (!response.ok) return null;
  return await response.json() === true;
}

Deno.serve(async (request: Request): Promise<Response> => {
  const origin = request.headers.get("origin");
  const headers = corsHeaders(origin);

  if (origin && !isAllowedOrigin(origin)) {
    return new Response("Origin not allowed", { status: 403 });
  }
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers });
  }
  if (request.method !== "POST") {
    return new Response("Method not allowed", { status: 405, headers });
  }
  if (!/^Bearer\s+\S+$/.test(request.headers.get("authorization") ?? "")) {
    return new Response("Authentication required", { status: 401, headers });
  }
  let rawBody: string;
  try {
    rawBody = await request.text();
  } catch {
    return new Response("Invalid request body", { status: 400, headers });
  }
  if (rawBody.length > 16_384) {
    return new Response("Request too large", { status: 413, headers });
  }

  let payload: unknown;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return new Response("Invalid JSON", { status: 400, headers });
  }
  if (!isRecord(payload)) {
    return new Response("Invalid request", { status: 400, headers });
  }

  const provider = payload.provider;
  const operation = payload.operation;
  const id = payload.id;
  if (
    typeof provider !== "string" ||
    typeof operation !== "string" ||
    (id !== undefined && typeof id !== "string")
  ) {
    return new Response("Invalid request", { status: 400, headers });
  }
  if (
    provider === "kinopoisk" &&
    operation === "movie-details" &&
    (!id || !/^\d+$/.test(id))
  ) {
    return new Response("Invalid movie id", { status: 400, headers });
  }

  const providerOperations = Object.hasOwn(operations, provider) ? operations[provider] : undefined;
  const path = providerOperations && Object.hasOwn(providerOperations, operation)
    ? providerOperations[operation](id)
    : null;
  if (!path) {
    return new Response("Unsupported provider operation", {
      status: 400,
      headers,
    });
  }

  const baseUrl = provider === "kinopoisk"
    ? "https://api.kinopoisk.dev/v1.4"
    : provider === "youtube"
    ? "https://www.googleapis.com/youtube/v3"
    : null;
  const apiKey = provider === "kinopoisk"
    ? Deno.env.get("KINOPOISK_API_KEY")
    : provider === "youtube"
    ? Deno.env.get("YOUTUBE_API_KEY")
    : null;
  if (!baseUrl || !apiKey) {
    return new Response("Provider is not configured", {
      status: 503,
      headers,
    });
  }

  const userId = await getUserId(request.headers.get("authorization")!);
  if (!userId) {
    return new Response("Invalid user session", { status: 401, headers });
  }
  try {
    const allowed = await consumeQuota(userId);
    if (allowed === null) {
      return new Response("Request limit unavailable", {
        status: 503,
        headers,
      });
    }
    if (!allowed) {
      return new Response("Request limit exceeded", { status: 429, headers });
    }
  } catch {
    return new Response("Request limit unavailable", { status: 503, headers });
  }

  const upstream = new URL(`${baseUrl}${path}`);
  try {
    addParameters(upstream, provider, operation, payload.params ?? {});
  } catch {
    return new Response("Invalid provider parameters", { status: 400, headers });
  }

  // Google accepts an API key on public YouTube Data API requests.
  if (provider === "youtube") upstream.searchParams.set("key", apiKey);

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12_000);
  try {
    const response = await fetch(upstream, {
      headers: provider === "kinopoisk"
        ? { "X-API-KEY": apiKey, "Accept": "application/json" }
        : { "Accept": "application/json" },
      signal: controller.signal,
      redirect: "error",
    });
    const body = (await response.text()).replaceAll(apiKey, "[redacted]")
      .replaceAll(encodeURIComponent(apiKey), "[redacted]");
    return new Response(body, {
      status: response.status,
      headers: {
        ...headers,
        "Cache-Control": "no-store",
        "Content-Type": response.headers.get("content-type") ??
          "application/json",
      },
    });
  } catch {
    return new Response("Upstream provider unavailable", {
      status: 502,
      headers,
    });
  } finally {
    clearTimeout(timeout);
  }
});
