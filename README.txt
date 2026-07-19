NAMAK RESERVATION SYSTEM — deployment folder
=============================================

Files:
  index.html            Public booking page (customers)
  staff.html            Staff console (requires login)
  styles.css            Shared Namak theme
  config.js             <-- PUT YOUR SUPABASE URL + ANON KEY HERE
  supabase-schema.sql   Run ONCE in Supabase SQL Editor

Quick start:
  1. Create a project at supabase.com
  2. SQL Editor -> paste supabase-schema.sql -> Run
  3. Project Settings -> API -> copy URL + anon key into config.js
  4. Authentication -> Users -> create staff accounts
  5. Make one account admin: SQL Editor ->
       insert into admins (user_id)
       select id from auth.users where email = 'owner@namak-restaurant.com';
  6. Upload this folder to your web hosting (e.g. /reservations/)
     or drag-drop it onto netlify.com / vercel.com for free hosting.
  7. Link "Reservations" in your website menu to the page.
