import { NextRequest, NextResponse } from "next/server";
import { encryptGoogleToken, supabaseServiceHeaders, verifyOAuthState } from "@/lib/google-drive";

export const runtime = "nodejs";
export async function GET(request: NextRequest) {
  const origin = new URL(request.url).origin;
  const fail = (message: string) => {
    const response = NextResponse.redirect(new URL("/?googleDrive=error", origin));
    response.cookies.delete("jbm_google_oauth_nonce");
    return response;
  };
  try {
    const code = request.nextUrl.searchParams.get("code");
    const stateParam = request.nextUrl.searchParams.get("state");
    const state = verifyOAuthState(stateParam || "");
    if (!code || request.cookies.get("jbm_google_oauth_nonce")?.value !== state.nonce) return fail("OAuth state check failed");
    const clientId = process.env.GOOGLE_OAUTH_CLIENT_ID;
    const clientSecret = process.env.GOOGLE_OAUTH_CLIENT_SECRET;
    if (!clientId || !clientSecret) throw new Error("Google OAuth client credentials are not configured.");
    const redirectUri = new URL("/api/google-drive/callback", request.url).toString();
    const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ code, client_id: clientId, client_secret: clientSecret, redirect_uri: redirectUri, grant_type: "authorization_code" }),
      cache: "no-store",
    });
    const tokens = await tokenResponse.json() as { refresh_token?: string; access_token?: string; expires_in?: number; scope?: string; error?: string };
    if (!tokenResponse.ok || !tokens.refresh_token) throw new Error(tokens.error || "Google did not return a refresh token. Revoke the app's prior access and reconnect with consent.");
    const serviceHeaders = supabaseServiceHeaders();
    const save = await fetch(process.env.NEXT_PUBLIC_SUPABASE_URL + "/rest/v1/google_drive_connections?on_conflict=connection_name", {
      method: "POST", headers: { ...serviceHeaders, Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify({
        connection_name: "julfar_company_backup",
        connected_by: state.userId,
        refresh_token_encrypted: encryptGoogleToken(tokens.refresh_token),
        granted_scope: tokens.scope || "https://www.googleapis.com/auth/drive.file",
        connected_at: new Date().toISOString(),
        is_active: true,
      }), cache: "no-store",
    });
    if (!save.ok) throw new Error("Could not securely save the Google connection. Check the database migration and server environment.");
    const response = NextResponse.redirect(new URL("/?googleDrive=connected", origin));
    response.cookies.delete("jbm_google_oauth_nonce");
    return response;
  } catch {
    return fail("Google Drive connection failed");
  }
}
