export interface Env {
  DB: D1Database;
  GEMINI_API_KEY: string;
  GOOGLE_WEB_CLIENT_ID: string;
  GEMINI_LIVE_MODEL?: string;
  DAILY_SESSION_LIMIT?: string;
  MIN_APP_VERSION?: string;
}

interface JwkKey extends JsonWebKey {
  kid?: string;
  alg?: string;
  use?: string;
}

interface GoogleIdTokenPayload {
  iss: string;
  aud: string;
  sub: string;
  exp: number;
  email?: string;
}

const GOOGLE_JWKS_URL = "https://www.googleapis.com/oauth2/v3/certs";
const GEMINI_AUTH_TOKENS_URL =
  "https://generativelanguage.googleapis.com/v1beta/auth_tokens";

const VALID_ISSUERS = new Set([
  "https://accounts.google.com",
  "accounts.google.com",
]);

let cachedJwks: { keys: JwkKey[]; expiresAt: number } | null = null;

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  extraHeaders?: Record<string, string>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}

function base64UrlToUint8Array(input: string): Uint8Array {
  const padded = input
    .replace(/-/g, "+")
    .replace(/_/g, "/")
    .padEnd(Math.ceil(input.length / 4) * 4, "=");
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function decodeJwtPart<T>(part: string): T {
  const text = new TextDecoder().decode(base64UrlToUint8Array(part));
  return JSON.parse(text) as T;
}

async function getGoogleJwks(): Promise<JwkKey[]> {
  const now = Date.now();
  if (cachedJwks && now < cachedJwks.expiresAt) {
    return cachedJwks.keys;
  }

  const res = await fetch(GOOGLE_JWKS_URL);
  if (!res.ok) {
    throw new Error(`Failed to fetch Google JWKS (${res.status})`);
  }
  const data = (await res.json()) as { keys?: JwkKey[] };
  if (!Array.isArray(data.keys) || data.keys.length === 0) {
    throw new Error("Google JWKS response contained no keys");
  }

  const cacheControl = res.headers.get("Cache-Control") ?? "";
  const maxAgeMatch = cacheControl.match(/max-age=(\d+)/i);
  const maxAgeMs = maxAgeMatch ? Number(maxAgeMatch[1]) * 1000 : 3600_000;

  cachedJwks = {
    keys: data.keys,
    expiresAt: now + Math.max(60_000, maxAgeMs),
  };
  return cachedJwks.keys;
}

async function verifyGoogleIdToken(
  token: string,
  expectedAudience: string,
): Promise<GoogleIdTokenPayload> {
  const parts = token.split(".");
  if (parts.length !== 3) {
    throw new Error("Malformed JWT");
  }

  const header = decodeJwtPart<{ alg?: string; kid?: string }>(parts[0]);
  if (header.alg !== "RS256" || !header.kid) {
    throw new Error("Unsupported JWT algorithm or missing kid");
  }

  const keys = await getGoogleJwks();
  const jwk = keys.find((k) => k.kid === header.kid);
  if (!jwk) {
    throw new Error("Signing key not found in Google JWKS");
  }

  const cryptoKey = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );

  const signedData = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const signature = base64UrlToUint8Array(parts[2]);
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    signature,
    signedData,
  );
  if (!valid) {
    throw new Error("Invalid JWT signature");
  }

  const payload = decodeJwtPart<GoogleIdTokenPayload>(parts[1]);
  const nowSec = Math.floor(Date.now() / 1000);

  if (!VALID_ISSUERS.has(payload.iss)) {
    throw new Error("Invalid token issuer");
  }
  if (payload.aud !== expectedAudience) {
    throw new Error("Invalid token audience");
  }
  if (typeof payload.exp !== "number" || payload.exp <= nowSec) {
    throw new Error("Token expired");
  }
  if (!payload.sub) {
    throw new Error("Missing token subject");
  }

  return payload;
}

function getUtcDateKey(): string {
  return new Date().toISOString().slice(0, 10); // YYYY-MM-DD
}

async function consumeDailyQuota(
  db: D1Database,
  userId: string,
  dailyLimit: number,
): Promise<{ allowed: boolean; used: number }> {
  const usageDate = getUtcDateKey();

  const row = await db
    .prepare(
      `INSERT INTO daily_usage (user_id, usage_date, sessions_minted)
       VALUES (?1, ?2, 1)
       ON CONFLICT(user_id, usage_date) DO UPDATE
         SET sessions_minted = sessions_minted + 1
       WHERE sessions_minted < ?3
       RETURNING sessions_minted`,
    )
    .bind(userId, usageDate, dailyLimit)
    .first<{ sessions_minted: number }>();

  if (!row) {
    return { allowed: false, used: dailyLimit };
  }
  return { allowed: true, used: row.sessions_minted };
}

async function mintGeminiEphemeralToken(
  apiKey: string,
): Promise<{ name: string; expireTime?: string }> {
  const now = Date.now();
  const expireTime = new Date(now + 30 * 60_000).toISOString();
  const newSessionExpireTime = new Date(now + 2 * 60_000).toISOString();

  const res = await fetch(GEMINI_AUTH_TOKENS_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": apiKey,
    },
    body: JSON.stringify({
      uses: 1,
      expireTime,
      newSessionExpireTime,
    }),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(
      `Gemini auth_tokens provisioning failed (${res.status}): ${errText}`,
    );
  }

  const data = (await res.json()) as { name?: string; expireTime?: string };
  if (!data.name) {
    throw new Error("Gemini auth_tokens response missing token name");
  }
  return { name: data.name, expireTime: data.expireTime ?? expireTime };
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({ status: "ok" }, 200);
    }

    if (request.method !== "POST" || url.pathname !== "/api/token") {
      return jsonResponse({ error: "Not found" }, 404);
    }

    if (!env.GEMINI_API_KEY || !env.GOOGLE_WEB_CLIENT_ID) {
      return jsonResponse(
        { error: "Worker secrets are not configured" },
        500,
      );
    }

    const authHeader = request.headers.get("Authorization") ?? "";
    const idToken = authHeader.startsWith("Bearer ")
      ? authHeader.slice(7).trim()
      : "";
    if (!idToken) {
      return jsonResponse({ error: "Missing Bearer ID token" }, 401);
    }

    let payload: GoogleIdTokenPayload;
    try {
      payload = await verifyGoogleIdToken(idToken, env.GOOGLE_WEB_CLIENT_ID);
    } catch (err) {
      const message = err instanceof Error ? err.message : "Invalid token";
      return jsonResponse({ error: `Unauthorized: ${message}` }, 401);
    }

    const dailyLimit = Math.max(1, Number(env.DAILY_SESSION_LIMIT ?? "20"));
    const quota = await consumeDailyQuota(env.DB, payload.sub, dailyLimit);
    if (!quota.allowed) {
      return jsonResponse(
        {
          error: "Daily session limit reached. Please try again tomorrow (UTC).",
          dailyLimit,
          used: quota.used,
        },
        429,
      );
    }

    try {
      const ephemeral = await mintGeminiEphemeralToken(env.GEMINI_API_KEY);
      const model = env.GEMINI_LIVE_MODEL ?? "models/gemini-4-live";
      return jsonResponse(
        {
          token: ephemeral.name,
          model,
          expireTime: ephemeral.expireTime,
          config: {
            dailySessionLimit: dailyLimit,
            sessionsUsedToday: quota.used,
            minAppVersion: env.MIN_APP_VERSION ?? "1.0.0",
          },
        },
        200,
      );
    } catch (err) {
      const message =
        err instanceof Error ? err.message : "Token provisioning failed";
      return jsonResponse({ error: message }, 502);
    }
  },
};
