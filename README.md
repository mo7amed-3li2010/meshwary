# مشواري (Meshwary)

Arabic RTL neighborhood-delivery MVP built with React, Vite, TypeScript and Supabase.

## Included
- Arabic RTL interface with Cairo font and responsive mobile layout.
- Customer signup/login by email or phone OTP (Supabase Auth).
- Courier application with private National ID upload, walking/bicycle choice, adult-only declaration and review state.
- Customer delivery requests with a 15 EGP minimum fee.
- Courier availability toggle, live waiting-order feed, atomic order acceptance, delivery status progression and completed-fee summary.
- Admin review queue, temporary signed ID links, approve/reject actions and active order overview.
- Supabase SQL schema, RLS policies, private storage bucket and realtime order updates.

## Age and safety rule
Courier onboarding is restricted to adults aged **18+**. The platform does not onboard minors for delivery work. Couriers may use walking or a non-motorized bicycle only; cars and motorbikes are prohibited.

## Setup
1. Create a Supabase project.
2. Open **SQL Editor** and run `supabase/schema.sql`.
3. In project settings, copy the Project URL and anon/public key.
4. Copy `.env.example` to `.env` and fill in:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY`
5. Install and run:
   ```bash
   npm install
   npm run dev
   ```
6. In Supabase Authentication, configure email and/or SMS OTP providers and allowed redirect URLs for local and production domains.
7. Create the first admin account through normal signup. Find its user UUID in Authentication > Users, then run:
   ```sql
   update public.profiles set role='admin' where id='YOUR_AUTH_USER_UUID';
   ```
8. When approving a courier in the admin panel, also promote their profile role:
   ```sql
   update public.profiles set role='courier' where id='COURIER_AUTH_USER_UUID';
   ```
   The application status and profile role are separate by design; only trusted admins should run this SQL.

## Important production work before launch
This is a functional starter/MVP, **not a certified production deployment**. Before accepting real customers:
- Add a trusted server-side admin approval function/Edge Function that atomically changes both application status and profile role. Do not expose the service-role key in the browser.
- Add verified phone/email requirements, OTP rate limits, CAPTCHA, abuse prevention and account recovery.
- Have Egyptian counsel review courier classification, consumer protection, privacy, e-commerce, tax, labor and transport requirements. Do not assume an ID card alone satisfies all legal requirements.
- Add clear privacy notice, retention/deletion schedule, access audit log and secure support process for National ID data. Limit staff access and delete ID files when no longer legally needed.
- Implement map/geocoding, neighborhood geofencing, distance validation, customer/courier contact masking and emergency/support workflow.
- Implement payment/cash reconciliation, commission configuration, refunds, cancellation/dispute handling and immutable ledger entries. Current wallet is a gross total of completed delivery fees, not net earnings.
- Add automated tests, monitoring, backups, error reporting, load testing and a security review of all RLS policies.
- Set production redirect URLs, HTTPS domain, SMTP/SMS provider and operational alerts.

## Notes
- Only use the Supabase **anon** key in this client. Never commit `.env`.
- National ID images are stored in a private bucket with owner/admin-only access. Signed viewing URLs expire after 60 seconds.
- The UI does not perform OCR or display extracted ID numbers.
- Order feed currently lists waiting requests available to approved couriers; geographic proximity filtering requires the geolocation/geofencing module listed above.
- Platform commission is not calculated until a commission rate and ledger are configured.
