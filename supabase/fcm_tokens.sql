-- fcm_tokens — device push tokens for the Student Project App.
--
-- RUN THIS ONCE in the Supabase dashboard SQL Editor.
--   Dashboard -> your project (wrqyamizvkvrkwifcbjv) -> SQL Editor -> New query
--
-- WHY THIS TABLE AND NOT users/{uid}/devices IN FIRESTORE:
-- this app has no Supabase user accounts. Its users are authenticated by
-- FIREBASE Auth, so an RLS policy could never be scoped to the caller's real
-- uid (a Supabase `auth.uid()` is null here). The Edge Functions therefore write
-- the row after verifying the caller's Firebase ID token, and RLS stays locked
-- down so no client can ever read or write it directly.
--
-- RLS IS ENABLED WITH ZERO POLICIES, ON PURPOSE:
--   * `anon` (the public key that ships in the app) gets nothing;
--   * `authenticated` gets nothing;
--   * only the `service_role` key, which is used exclusively by the Edge
--     Functions and bypasses RLS, can read or write.
-- Adding a permissive policy here would let anyone with the publishable key
-- read or overwrite every user's push token. Do not add one.

create table if not exists public.fcm_tokens (
  user_id    text        not null,
  token      text        not null,
  platform   text        not null,
  updated_at timestamptz not null default now(),
  constraint fcm_tokens_pkey primary key (user_id, token)
);

-- Keep RLS on with no policies at all. This is the security boundary.
alter table public.fcm_tokens enable row level security;

-- Belt and braces: drop anything that might exist from an earlier attempt.
-- With RLS enabled and no policies these statements are no-ops.
drop policy if exists "anon can read tokens" on public.fcm_tokens;
drop policy if exists "authenticated can read tokens" on public.fcm_tokens;
drop policy if exists "anon can write tokens" on public.fcm_tokens;
drop policy if exists "authenticated can write tokens" on public.fcm_tokens;

-- Lookups are always "all tokens for this user", which the primary key's leading
-- column already serves. This index is for the retention sweep in
-- register-token (newest-first per user) and is cheap to keep.
create index if not exists fcm_tokens_user_updated_idx
  on public.fcm_tokens (user_id, updated_at desc);

-- Verify after running:
--   * the table exists in Database -> Tables;
--   * Table Editor shows the columns above;
--   * RLS is ON and the Policies tab lists ZERO policies.

-- ---------------------------------------------------------------------------
-- Notes
-- ---------------------------------------------------------------------------
-- * Multiple rows per user are expected: one per logged-in device, capped at 5
--   by the register-token function.
-- * `updated_at` is refreshed on every registration, so the cap keeps the 5
--   most recently active devices rather than 5 arbitrary ones.
-- * A token row is deleted only when FCM itself says the token is dead
--   (UNREGISTERED / 404). Never on 401, 403 or 429.
-- ---------------------------------------------------------------------------