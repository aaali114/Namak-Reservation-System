# Namak Restaurant — Reservation System

Capacity-aware table reservations for Namak Restaurant. A public booking
page for guests and a PIN/login-protected staff console, backed by Supabase.

## Structure
| File | Purpose |
|------|---------|
| `index.html` | Public booking page (guests) |
| `staff.html` | Staff console — schedule, floor load, settings (login required) |
| `styles.css` | Shared Namak theme |
| `config.js` | **Local only, gitignored** — your Supabase URL + publishable key |
| `config.example.js` | Template showing what `config.js` needs |
| `supabase-schema.sql` | Database schema — run once in Supabase SQL Editor |

## Setup
1. Create a project at [supabase.com](https://supabase.com).
2. In the SQL Editor, run `supabase-schema.sql`.
3. Copy `config.example.js` to `config.js` and fill in your URL + publishable key
   (Supabase → Project Settings → API Keys).
4. Create staff accounts under Authentication → Users.
5. Make an admin:
   ```sql
   insert into admins (user_id)
   select id from auth.users where email = 'owner@namak-restaurant.com';
   ```
6. Deploy the folder (Netlify, Vercel, or your own hosting).

## Key design notes
- Bookings go through a race-proof `book_reservation` DB function — overbooking
  is impossible even under simultaneous requests.
- Cancellations set `status = 'cancelled'`; rows are never deleted, so history
  is preserved for reporting.
- The public (`anon`) role can only read settings and call two functions —
  guest names and phone numbers are never exposed to the booking page.

## Security
Never commit `config.js` or any `sb_secret_...` key. Only the publishable
(`sb_publishable_...`) key belongs in browser-facing files, and it's safe there
because Row Level Security governs what it can do.
