# Workshop 4 - Supabase Realtime Waiting Room

A small Flutter app that manages a live waiting-room queue backed by Supabase.

## Features

- Anonymous Supabase authentication on startup.
- Load the queue from `public.clients`.
- Add, delete, and advance clients.
- Realtime INSERT/DELETE updates through Supabase Realtime.
- Per-action loading states, duplicate-action guards, and detailed PostgREST errors.
- Widget and provider tests that run without a live Supabase project.

## Requirements

- Flutter 3.47+ / Dart 3.13+
- A Supabase project
- Anonymous sign-ins enabled in Supabase Auth

## Configuration

Create a `.env` file at the project root:

```env
SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

Use the publishable/anon key only. Never commit `.env` or expose a service-role key in a Flutter app.

`.env.example` documents the expected keys without secrets.

## Supabase Setup

The app expects a table named `public.clients` with these columns:

```sql
create table if not exists public.clients (
  id uuid primary key,
  name text not null,
  created_at timestamptz not null default now()
);
```

The Flutter client inserts `id`, `name`, and `created_at` explicitly.

### Grants

The app signs in anonymously, so requests use the `authenticated` role. Grant table access to that role:

```sql
grant usage on schema public to authenticated;
grant select, insert, delete on table public.clients to authenticated;
```

If you see `permission denied for table clients` with code `42501`, a grant or policy is missing. Check grants first.

### Row Level Security

Enable RLS and add policies for the operations used by the app. The examples below are suitable for a local workshop only; tighten them before production.

```sql
alter table public.clients enable row level security;

create policy "authenticated can read clients"
on public.clients for select
to authenticated
using (true);

create policy "authenticated can insert clients"
on public.clients for insert
to authenticated
with check (true);

create policy "authenticated can delete clients"
on public.clients for delete
to authenticated
using (true);
```

### Realtime

Add the table to the Realtime publication:

```sql
alter publication supabase_realtime add table public.clients;
```

The app's DELETE handler only needs the deleted row's `id`, which is available with the default replica identity in the verified setup. If DELETE events are not delivered in your project with RLS enabled, use full replica identity:

```sql
alter table public.clients replica identity full;
```

You can also configure the publication from the Supabase Dashboard under Database > Publications.

## Run

```powershell
flutter pub get
flutter run -d edge
```

## Verify

```powershell
flutter analyze --no-pub
flutter test --no-pub
```

The test suite uses an in-memory store, so it does not read from or write to Supabase.

## Project Structure

- `lib/main.dart` - environment loading, Supabase initialization, anonymous sign-in.
- `lib/models/client.dart` - queue item model and JSON mapping.
- `lib/providers/queue_provider.dart` - queue state, CRUD operations, Realtime subscriptions, and the Supabase store implementation.
- `lib/screens/waiting_room_screen.dart` - waiting-room UI and action states.
- `test/queue_provider_test.dart` - provider behavior, errors, duplicate guards, and Realtime callbacks.
- `test/waiting_room_screen_test.dart` - widget behavior for empty state, add/delete/next, and failures.
- `test/fake_queue_store.dart` - in-memory test double.

## Troubleshooting

- `permission denied for table clients` / `42501`: grant SELECT, INSERT, and DELETE to `authenticated`, then verify RLS policies.
- Queue loads as empty even though rows exist: check the SELECT policy and grants.
- Add fails: check INSERT policy, grants, and the browser/network response in DevTools.
- Realtime INSERT does not update the UI: confirm `public.clients` is in the `supabase_realtime` publication.
- Realtime DELETE does not update the UI: verify the DELETE policy, then try `alter table public.clients replica identity full;` if your project does not deliver DELETE events.
- Anonymous sign-in fails: enable Anonymous Sign-Ins in Supabase Auth.
