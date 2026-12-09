-- Stores only an application-encrypted Google refresh token. Never expose this table through the client.
create table if not exists public.google_drive_connections (
  id uuid primary key default gen_random_uuid(),
  connection_name text not null unique,
  connected_by uuid not null references public.profiles(id),
  refresh_token_encrypted text not null,
  granted_scope text not null,
  connected_at timestamptz not null default now(),
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.google_drive_connections enable row level security;
revoke all on public.google_drive_connections from public, anon, authenticated;
