import { NextResponse } from "next/server";
import { randomBytes } from "node:crypto";
import { getAuthenticatedOwner, signOAuthState } from "@/lib/google-drive";

export const runtime = "nodejs";
export async function GET(request: Request) {
  try {
    const userId = await getAuthenticatedOwner(request);
    const clientId = process.env.GOOGLE_OAUTH_CLIENT_ID;
    if (!clientId) throw new Error("Google OAuth client ID is not configured.");
    const redirectUri = new URL("/api/google-drive/callback", request.url).toString();
    const nonce = randomBytes(24).toString("base64url");
    const state = signOAuthState({ userId, nonce, issuedAt: Date.now() });
    const url = new URL("https://accounts.google.com/o/oauth2/v2/auth");
    url.searchParams.set("client_id", clientId);
    url.searchParams.set("redirect_uri", redirectUri);
    url.searchParams.set("response_type", "code");
    url.searchParams.set("scope", "https://www.googleapis.com/auth/drive.file");
    url.searchParams.set("access_type", "offline");
    url.searchParams.set("prompt", "consent");
    url.searchParams.set("include_granted_scopes", "true");
    url.searchParams.set("state", state);
    const response = NextResponse.redirect(url);
    response.cookies.set("jbm_google_oauth_nonce", nonce, { httpOnly: true, secure: process.env.NODE_ENV === "production", sameSite: "lax", path: "/", maxAge: 600 });
    return response;
  } catch (error) {
    return NextResponse.json({ error: error instanceof Error ? error.message : "Unable to start Google authorization." }, { status: 401 });
  }
}
