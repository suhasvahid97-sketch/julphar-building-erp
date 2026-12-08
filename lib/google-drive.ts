import { createCipheriv, createDecipheriv, createHmac, randomBytes, timingSafeEqual } from "node:crypto";

const b64url = (value: Buffer | string) => Buffer.from(value).toString("base64url");
const encryptionKey = () => {
  const raw = process.env.GOOGLE_TOKEN_ENCRYPTION_KEY;
  if (!raw) throw new Error("GOOGLE_TOKEN_ENCRYPTION_KEY is not configured");
  const key = Buffer.from(raw, "base64");
  if (key.length !== 32) throw new Error("GOOGLE_TOKEN_ENCRYPTION_KEY must be 32 bytes encoded as base64");
  return key;
};
const stateSecret = () => {
  const value = process.env.GOOGLE_OAUTH_STATE_SECRET;
  if (!value || value.length < 32) throw new Error("GOOGLE_OAUTH_STATE_SECRET must be at least 32 characters");
  return value;
};

export function signOAuthState(payload: { userId: string; nonce: string; issuedAt: number }) {
  const body = b64url(JSON.stringify(payload));
  const signature = createHmac("sha256", stateSecret()).update(body).digest("base64url");
  return body + "." + signature;
}
export function verifyOAuthState(token: string) {
  const [body, signature] = token.split(".");
  if (!body || !signature) throw new Error("Invalid OAuth state");
  const expected = createHmac("sha256", stateSecret()).update(body).digest();
  const actual = Buffer.from(signature, "base64url");
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) throw new Error("Invalid OAuth state signature");
  const value = JSON.parse(Buffer.from(body, "base64url").toString("utf8")) as { userId: string; nonce: string; issuedAt: number };
  if (!value.userId || !value.nonce || Date.now() - value.issuedAt > 10 * 60 * 1000 || value.issuedAt > Date.now() + 60_000) throw new Error("OAuth state expired");
  return value;
}
export function encryptGoogleToken(value: string) {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  const encrypted = Buffer.concat([cipher.update(value, "utf8"), cipher.final()]);
  return [iv.toString("base64url"), cipher.getAuthTag().toString("base64url"), encrypted.toString("base64url")].join(".");
}
export function decryptGoogleToken(value: string) {
  const [iv, tag, data] = value.split(".");
  const decipher = createDecipheriv("aes-256-gcm", encryptionKey(), Buffer.from(iv, "base64url"));
  decipher.setAuthTag(Buffer.from(tag, "base64url"));
  return Buffer.concat([decipher.update(Buffer.from(data, "base64url")), decipher.final()]).toString("utf8");
}
export async function getAuthenticatedOwner(request: Request) {
  const authorization = request.headers.get("authorization") || "";
  const accessToken = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  if (!accessToken) throw new Error("Sign in again to continue.");
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anon = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anon) throw new Error("Supabase client configuration is missing.");
  const userResponse = await fetch(url + "/auth/v1/user", { headers: { apikey: anon, Authorization: "Bearer " + accessToken }, cache: "no-store" });
  if (!userResponse.ok) throw new Error("Your login session is invalid or expired.");
  const user = await userResponse.json() as { id?: string };
  if (!user.id) throw new Error("Unable to identify signed-in user.");
  const ownerResponse = await fetch(url + "/rest/v1/rpc/is_primary_owner", {
    method: "POST", headers: { apikey: anon, Authorization: "Bearer " + accessToken, "Content-Type": "application/json" }, body: "{}",
    cache: "no-store",
  });
  if (!ownerResponse.ok || await ownerResponse.json() !== true) throw new Error("Only the verified Primary Owner can connect company-wide Google Drive backups.");
  return user.id;
}
export function supabaseServiceHeaders() {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!key) throw new Error("SUPABASE_SERVICE_ROLE_KEY is not configured on the server.");
  return { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };
}
