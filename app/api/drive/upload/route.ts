import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { NextResponse } from "next/server";

const MAX_FILE_BYTES = 10 * 1024 * 1024;
const ALLOWED_TYPES = new Set([
  "application/pdf",
  "image/jpeg",
  "image/png",
  "image/webp",
]);

export async function POST(request: Request) {
  const cookieStore = await cookies();
  const supabase = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll() { return cookieStore.getAll(); },
        setAll(cookiesToSet) {
          cookiesToSet.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
        },
      },
    }
  );

  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) return NextResponse.json({ error: "Sign in required." }, { status: 401 });

  const form = await request.formData();
  const file = form.get("file");
  const storeId = String(form.get("store_id") || "");
  const entityType = String(form.get("entity_type") || "OTHER");
  const entityId = String(form.get("entity_id") || "");

  if (!(file instanceof File) || !storeId || !entityId) {
    return NextResponse.json({ error: "File, branch and linked record are required." }, { status: 400 });
  }
  if (file.size <= 0 || file.size > MAX_FILE_BYTES) {
    return NextResponse.json({ error: "File must be between 1 byte and 10 MB." }, { status: 400 });
  }
  if (!ALLOWED_TYPES.has(file.type)) {
    return NextResponse.json({ error: "Only PDF, JPG, PNG and WEBP files are supported." }, { status: 415 });
  }
  if (!["INVOICE", "PURCHASE", "STOCK_IN", "EMPLOYEE", "TASK", "EXPENSE", "OTHER"].includes(entityType)) {
    return NextResponse.json({ error: "Unsupported document category." }, { status: 400 });
  }

  const [{ data: canAccess }, { data: canManage }] = await Promise.all([
    supabase.rpc("jbm_can_access_store", { p_store_id: storeId }),
    supabase.rpc("jbm_has_permission", { p_store_id: storeId, p_permission_key: "documents_manage" }),
  ]);
  if (!canAccess || !canManage) {
    return NextResponse.json({ error: "You do not have document upload access for this branch." }, { status: 403 });
  }

  const clientId = process.env.GOOGLE_DRIVE_CLIENT_ID;
  const clientSecret = process.env.GOOGLE_DRIVE_CLIENT_SECRET;
  const refreshToken = process.env.GOOGLE_DRIVE_REFRESH_TOKEN;
  const parentFolderId = process.env.GOOGLE_DRIVE_PARENT_FOLDER_ID;
  if (!clientId || !clientSecret || !refreshToken || !parentFolderId) {
    return NextResponse.json({
      error: "Google Drive is not configured. Add the server-only Google Drive OAuth and parent-folder settings in the Vercel Preview environment.",
      code: "DRIVE_NOT_CONFIGURED",
    }, { status: 503 });
  }

  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: clientId,
      client_secret: clientSecret,
      refresh_token: refreshToken,
      grant_type: "refresh_token",
    }),
    cache: "no-store",
  });
  const token = await tokenResponse.json();
  if (!tokenResponse.ok || !token.access_token) {
    return NextResponse.json({ error: "Google Drive authorization failed. Check the OAuth refresh token and consent configuration." }, { status: 502 });
  }

  async function findOrCreateFolder(name: string, parentId: string): Promise<string> {
    const q = `name='${name.replace(/'/g, "\\'")}' and mimeType='application/vnd.google-apps.folder' and '${parentId}' in parents and trashed=false`;
    const listUrl = new URL("https://www.googleapis.com/drive/v3/files");
    listUrl.searchParams.set("q", q);
    listUrl.searchParams.set("fields", "files(id,name)");
    listUrl.searchParams.set("pageSize", "10");
    listUrl.searchParams.set("supportsAllDrives", "true");
    listUrl.searchParams.set("includeItemsFromAllDrives", "true");
    const listed = await fetch(listUrl, {
      headers: { Authorization: `Bearer ${token.access_token}` },
      cache: "no-store",
    });
    const listBody = await listed.json();
    if (!listed.ok) throw new Error(listBody.error?.message || "Could not inspect Drive folders.");
    const existing = (listBody.files || []).find((folder: { name: string }) => folder.name === name);
    if (existing?.id) return existing.id as string;

    const created = await fetch("https://www.googleapis.com/drive/v3/files?supportsAllDrives=true&fields=id", {
      method: "POST",
      headers: { Authorization: `Bearer ${token.access_token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ name, mimeType: "application/vnd.google-apps.folder", parents: [parentId] }),
      cache: "no-store",
    });
    const createdBody = await created.json();
    if (!created.ok || !createdBody.id) throw new Error(createdBody.error?.message || "Could not create Drive folder.");
    return createdBody.id as string;
  }

  const now = new Date();
  const year = new Intl.DateTimeFormat("en", { timeZone: "Asia/Dubai", year: "numeric" }).format(now);
  const month = new Intl.DateTimeFormat("en", { timeZone: "Asia/Dubai", month: "2-digit" }).format(now);
  let uploadFolderId = parentFolderId;
  try {
    uploadFolderId = await findOrCreateFolder(`Branch-${storeId}`, uploadFolderId);
    uploadFolderId = await findOrCreateFolder(year, uploadFolderId);
    uploadFolderId = await findOrCreateFolder(month, uploadFolderId);
    uploadFolderId = await findOrCreateFolder(entityType, uploadFolderId);
  } catch (folderError) {
    return NextResponse.json({
      error: "Could not prepare the private Google Drive folder hierarchy.",
      detail: folderError instanceof Error ? folderError.message : "Unknown Drive folder error.",
    }, { status: 502 });
  }

  const safeName = file.name.replace(/[\\/\\0]/g, "_").slice(0, 180);
  const metadata = {
    name: safeName,
    parents: [uploadFolderId],
    appProperties: { storeId, entityType, entityId, uploadedBy: user.id },
  };
  const uploadForm = new FormData();
  uploadForm.append("metadata", new Blob([JSON.stringify(metadata)], { type: "application/json" }));
  uploadForm.append("file", new Blob([await file.arrayBuffer()], { type: file.type }), safeName);

  const driveResponse = await fetch(
    "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&supportsAllDrives=true&fields=id,name,mimeType,webViewLink",
    {
      method: "POST",
      headers: { Authorization: `Bearer ${token.access_token}` },
      body: uploadForm,
      cache: "no-store",
    }
  );
  const driveFile = await driveResponse.json();
  if (!driveResponse.ok || !driveFile.id) {
    return NextResponse.json({ error: "Google Drive upload failed.", detail: driveFile.error?.message || "Unknown Drive API error." }, { status: 502 });
  }

  const { error: recordError } = await supabase.from("drive_documents").insert({
    store_id: storeId,
    entity_type: entityType,
    entity_id: entityId,
    drive_file_id: driveFile.id,
    file_name: driveFile.name || safeName,
    mime_type: driveFile.mimeType || file.type,
    web_view_link: driveFile.webViewLink || null,
    uploaded_by: user.id,
  });
  if (recordError) {
    // Keep the Drive object private. Return its ID so an administrator can reconcile
    // metadata if the database migration is not yet installed.
    return NextResponse.json({
      error: "File uploaded to Drive, but its ERP document link could not be saved.",
      driveFileId: driveFile.id,
      detail: recordError.message,
    }, { status: 409 });
  }

  return NextResponse.json({
    id: driveFile.id,
    name: driveFile.name,
    webViewLink: driveFile.webViewLink || null,
  });
}
