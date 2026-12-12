# Albalo ordering app: acceptance criteria for version 1

Status: draft for review. Scope approved on 2026-12-11.

## Scope in ten lines

1. Delivery on Tuesday, Thursday and Saturday, 17–19, one window per day. Customers can order for the next three open delivery days. Ordering for a day closes the day before at 12:00, Copenhagen time.
2. Capacity is one portion cap per day across all dishes: Tuesday 10, Thursday 15, Saturday 15. A day with fewer portions left than the minimum order (2) shows "Udsolgt" and can't be selected, and orders placed at the same moment can't oversell it.
3. A fixed menu (name, Danish description, price, allergens, available switch), maintained in a seed file.
4. Delivery only to postcodes 2830 Virum and 2840 Holte. Delivery is free, and an order needs at least 2 portions.
5. Guest checkout: name, phone (required), email (optional), address, an optional note, and consent to a Danish privacy notice.
6. A confirmation page with order number, day, window, total and MobilePay details. Customers can reopen it at `/ordre/<token>`, where the token can't be guessed.
7. Payment is manual MobilePay before delivery. There is no payment provider.
8. `/admin` sits behind one shared password. It shows orders per day, a kitchen summary and a delivery list, and statuses go Ny → Betalt → Leveret, or Annulleret.
9. From the template we keep `orderTotalCents`, `/api/health` and the `orders` table (extended). Prices display as `129 kr.`, the UI is Danish (`lang="da"`), and the title is "cherry".
10. No new external hosts. Done means verified locally, and `pnpm build` and `pnpm start` work. Deployment is out of scope.

## Conventions used in this document

- **Money** is integer cents, meaning øre (1 kr. = 100 cents), in code, the database and APIs. That follows AGENTS.md. Example: `priceCents = 12900` is 129,00 kr.
- **Time** means Europe/Copenhagen local time, including summer time.
- **Business settings** live in one config module in the repo: delivery weekdays, window, caps, cutoff, booking horizon, postcodes, minimum portions, MobilePay number and admin session length (12 hours). Changing them is a code change, not an admin feature.
- **Dishes** live in a seed file that `pnpm db:seed` loads.
- **Commands** run from the repo root inside the dev container, unless a criterion says "on the Mac". Commands that start with `docker compose` run on the Mac, in the cherry-project folder, because the container has no Docker.
- **Fresh dev database** means: run `pnpm db:reset`, then `pnpm db:migrate`
  and `pnpm db:seed`, inside the dev container. `pnpm db:reset` drops every table in the dev database and refuses to run against any database whose name does not end in `_dev`.
- **Admin password**: you set `ADMIN_PASSWORD` and `SESSION_SECRET` in your own `.env`. The agent can't read or write `.env`. `.env.example` lists both names with placeholder values.
- **Order count**: on the Mac, run
  `docker compose exec db psql -U app -d cherry_app_dev -tAc 'select count(*) from orders'`.
  It prints one number. "The order count is unchanged" means it prints the
  same number before and after the step.
- **Table snapshot** of a database `<db>`: on the Mac, run
  `docker compose exec db psql -U app -d <db> -tAc "select table_schema || '.' || table_name, (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', table_schema, table_name), false, true, '')))[1]::text from information_schema.tables where table_schema in ('public', 'drizzle') and table_type = 'BASE TABLE' order by 1"`.
  It prints one line per table, `schema.table|row count`, including the
  migrations table. "Changes nothing" means the snapshot is identical before
  and after the step.
- Where a test file is named, the criterion requires that file to exist, to contain the listed cases, and to pass.
- **Actions are plain functions.** `listMenu`, `listDeliveryDays`, `quoteOrder`, `placeOrder` and `getDaySummary` live in one folder, take typed input and return a typed result. Pages and server actions only call them and hold no rules of their own.

---

## 1. Danish foundation and template clean-up

**AC-1.1 Danish document and title.**
Run `pnpm dev`, open <http://localhost:3000>, and view the page source.
You see `<html lang="da">` and `<title>cherry</title>`.

**AC-1.2 Sample page removed.**
Open <http://localhost:3000>.
The page no longer shows "cherry-app" or "Sample order total". It shows a Danish placeholder heading.

**AC-1.3 Kroner formatting.**
Run `pnpm test src/domain/order-total.test.ts`.
All tests pass, and the `formatCents` tests assert:
`formatCents(0)` → `"0 kr."`, `formatCents(12900)` → `"129 kr."`, `formatCents(4096)` → `"40,96 kr."`, `formatCents(125000)` → `"1.250 kr."`, `formatCents(-1)` throws `RangeError`.
No asserted string in the test file contains `$`.

**AC-1.4 Order total unchanged.**
In the same run as AC-1.3, every existing `orderTotalCents` test still passes unchanged.

**AC-1.5 Health check kept.**
With the app running, run `curl -s -o /dev/null -w '%{http_code}\n' http://localhost:3000/api/health`.
It prints `200`. On the Mac, stop Postgres with `docker compose stop db`, then run the `curl` again in the dev container. It prints `503`. On the Mac, run `docker compose start db`, and the `curl` prints `200` again.

---

## 2. Delivery days and cutoff

**AC-2.1 Delivery-day rules are unit tested.**
Run `pnpm test src/domain/delivery-days.test.ts`.
All tests pass. The file covers these cases, with "now" given as a fixed instant:

| Now (Copenhagen) | Open delivery days returned |
|---|---|
| Mon 14 Dec 2026, 11:59 | Tue 15 Dec, Thu 17 Dec, Sat 19 Dec |
| Mon 14 Dec 2026, 12:00 | Thu 17 Dec, Sat 19 Dec, Tue 22 Dec |
| Wed 16 Dec 2026, 12:00 | Sat 19 Dec, Tue 22 Dec, Thu 24 Dec |
| Fri 18 Dec 2026, 11:59 | Sat 19 Dec, Tue 22 Dec, Thu 24 Dec |
| Sun 20 Dec 2026, 09:00 | Tue 22 Dec, Thu 24 Dec, Sat 26 Dec |
| Mon 29 Mar 2027, 11:59 CEST (09:59 UTC) | Tue 30 Mar, Thu 1 Apr, Sat 3 Apr |
| Mon 29 Mar 2027, 12:00 CEST (10:00 UTC) | Thu 1 Apr, Sat 3 Apr, Tue 6 Apr |

The last two rows check the first Monday after summer time starts on 28 Mar 2027.

**AC-2.2 Order page shows the open days.**
Open <http://localhost:3000>.
You see exactly three delivery days in Danish, each with weekday, date and window, e.g. "Tirsdag 15. december, kl. 17–19". They match AC-2.1 for the current time. You can't pick any other date.

**AC-2.3 Cutoff is enforced on the server.**
Run `pnpm test:integration tests/integration/place-order.test.ts`.
It passes and includes a case where an order is submitted for a day whose cutoff has passed. The submission is rejected, no order row is written, and the message is Danish, e.g. "Bestilling til denne dag er lukket."

**AC-2.4 Delivery-day rules hold for any instant.**
Run `pnpm test src/domain/delivery-days.property.test.ts`.
It passes. For any generated instant, the function returns exactly three days, all later than that instant, all on a Tuesday, Thursday or Saturday, in ascending order, and every returned day's cutoff (12:00 Copenhagen time the day before) is later than that instant.

---

## 3. Menu

**AC-3.1 The seed loads dishes.**
On a fresh dev database, run `pnpm db:seed`.
It exits with code 0. Open <http://localhost:3000>. Every dish marked available in the seed file is listed with its Danish name, description, price (formatted as in AC-1.3) and a line starting "Allergener:".

**AC-3.2 The seed can run again.**
Run `pnpm db:seed` a second time.
It exits with code 0. The order page shows each dish once, with no duplicates.

**AC-3.3 Unavailable dishes are hidden.**
In the seed file, set one dish to unavailable, run `pnpm db:seed`, and reload <http://localhost:3000>.
That dish is no longer listed. (Orders that already contain it are covered by AC-9.6.)

**AC-3.4 Dish prices are stored in cents.**
On the Mac, run `docker compose exec db psql -U app -d cherry_app_dev -c '\d dishes'`.
The price column is an `integer` named `price_cents`. No column in `dishes` is `numeric`, `real` or `double precision`.

**AC-3.5 Price changes don't rewrite old orders.**
Run `pnpm test:integration tests/integration/place-order.test.ts`.
It includes a case where a dish's price changes after an order is placed. The order's line price and total stay as they were when it was placed.

**AC-3.6 Order money is stored in cents.**
On the Mac, run `docker compose exec db psql -U app -d cherry_app_dev -c '\d orders'` and then the same with `'\d order_lines'`.
Every money column is an `integer` whose name ends in `_cents`. No column in either table is `numeric`, `real` or `double precision`.

**AC-3.7 Seeding again keeps existing orders.**
Run `pnpm test:integration tests/integration/place-order.test.ts`.
It includes a case where an order is placed and the seed then runs again. The order, its lines, their prices and its total are the same before and after.

---

## 4. Capacity

**AC-4.1 Caps per weekday.**
Run `pnpm test src/domain/capacity.test.ts`.
It passes and asserts caps of 10 for Tuesday and 15 for Thursday and Saturday. The remaining portions equal the cap minus the portions in orders that aren't cancelled. A day is sold out when fewer portions are left than the minimum order (2). The file includes a case for a Thursday with 14 portions taken: 1 portion is left and the day is sold out.

**AC-4.2 Remaining portions are visible.**
On a fresh dev database, open <http://localhost:3000>.
Each delivery day with at least 2 portions left shows how many are left, e.g. "10 portioner tilbage" for a Tuesday. A day with fewer than 2 left shows "Udsolgt" instead (AC-4.3).

**AC-4.3 A sold-out day shows "Udsolgt".**
Place orders in the browser for the nearest open Tuesday until 10 portions are taken, e.g. five orders of 2 portions. Reload the page.
That Tuesday shows "Udsolgt" and you can't select it. The other days are still selectable. A day with 1 portion left (fewer than the minimum order of 2) shows "Udsolgt" and can't be selected in the same way.

**AC-4.4 You can't order more than is left.**
Run `pnpm test:integration tests/integration/place-order.test.ts`.
It includes a case where a Tuesday has 7 portions taken (3 left) and an order of 4 portions is submitted. The submission is rejected with the message "Der er kun 3 portioner tilbage til denne dag.", and no order row is written.

**AC-4.5 Simultaneous orders don't oversell.**
Run `pnpm test:integration tests/integration/capacity.test.ts`.
It passes. It sends 10 orders of 2 portions at the same time for a Tuesday with 10 portions free. Exactly 5 succeed, 5 are rejected, and the stored total for that day is 10.

**AC-4.6 Cancelling frees portions.**
In `/admin`, set one 2-portion order on a sold-out day to *Annulleret*. Reload <http://localhost:3000>.
That day is selectable again and shows "2 portioner tilbage".

**AC-4.7 No generated set of orders oversells a day.**
Run `pnpm test:integration tests/integration/capacity.property.test.ts`.
It passes. For any generated set of orders, the stored portions for a day never exceed that day's cap.

**AC-4.8 The order form refuses more than is left.**
On a fresh dev database, place orders in the browser for the nearest open Tuesday totalling 7 portions, e.g. 2, 2 and 3. Reload the page: that Tuesday shows "3 portioner tilbage". Take the order count. Submit an order of 4 portions for that Tuesday.
The form shows "Der er kun 3 portioner tilbage til denne dag.", the order count is unchanged, and the Tuesday still shows "3 portioner tilbage".

---

## 5. Order form and delivery area

**AC-5.1 The form asks for the agreed fields.**
Open <http://localhost:3000>.
The form has a delivery day, a quantity per dish, and the fields *Navn*, *Telefon*, *E-mail (valgfri)*, *Adresse*, *Postnummer*, *By*, *Bemærkning (valgfri)*, plus a consent checkbox linking to `/privatliv`. Every label, button and message is Danish.

**AC-5.2 Only 2830 and 2840.**
Take the order count. Fill in a valid order with postcode `2800` and submit.
The order is rejected with "Vi leverer kun i 2830 Virum og 2840 Holte." and the order count is unchanged. Repeat with `2830` and then `2840`. Both succeed: the form is accepted without an error message, and the order count goes up by one each time.

**AC-5.3 Minimum 2 portions.**
Submit a valid order with 1 portion in total.
It is rejected with "Bestil mindst 2 portioner." 2 portions of one dish, or 1 portion each of two dishes, both succeed as in AC-5.2.

**AC-5.4 Phone is required and checked.**
Submit with an empty phone field, and then with `1234`.
The first is rejected with "Skriv dit telefonnummer." and the second with "Skriv et dansk telefonnummer med 8 cifre." Then submit three valid orders with the phone numbers `12 34 56 78`, `+45 12345678` and `004512345678`. All three succeed as in AC-5.2. On the Mac, run `docker compose exec db psql -U app -d cherry_app_dev -tAc 'select phone from orders order by id desc limit 3'`. It prints `12345678` three times.

**AC-5.5 Email is optional but checked.**
Submit with an empty email field. The order succeeds as in AC-5.2. Submit with `abc@`. It is rejected.

**AC-5.6 Consent is required.**
Take the order count. Submit a valid order without ticking the consent box.
It is rejected and the order count is unchanged.

**AC-5.7 Validation runs on the server.**
Run `pnpm test:integration tests/integration/place-order.test.ts`.
It passes and calls the `placeOrder` function directly, not the server action or the browser form. It checks that each rule in AC-5.2 to AC-5.6, the cutoff
(AC-2.3) and the capacity limit (AC-4.4) is rejected there too, and that an unavailable or unknown dish ID is rejected. It also checks that `quoteOrder` rejects the same inputs with the same Danish messages and writes no rows.

**AC-5.8 Errors keep the input.**
Submit a form with one invalid field.
The page shows the error next to that field, and everything else you typed is still filled in.

**AC-5.9 Validation rules are unit tested.**
Run `pnpm test src/domain/order-input.test.ts`.
It passes and covers the postcode, minimum-portion, phone and email rules without the database.

---

## 6. Confirmation and payment

**AC-6.1 The confirmation page.**
Submit a valid order.
You land on `/ordre/<token>`. It shows "Tak for din bestilling", the order number, the delivery day and window (e.g. "Torsdag 17. december, kl. 17–19"), each dish with quantity and line price, the total in kroner, the delivery address, and "Betal med MobilePay til <nummer> før levering" with the configured number and the total.

**AC-6.2 The link works again and can't be guessed.**
Copy the confirmation URL, open it in a private window, and it shows the same order.
The token is at least 22 characters (128 random bits or more) and is not the order number. Change one character of the token and open it. You get a 404 page in Danish.

**AC-6.3 The order number isn't a way in.**
Open `/ordre/1` (or any order number).
You get the 404 page. No order data is shown.

**AC-6.4 New orders start as "Ny".**
After AC-6.1, open `/admin` (section 8).
The order is listed with status *Ny* and is not marked paid.

---

## 7. Privacy

**AC-7.1 The privacy page.**
Open <http://localhost:3000/privatliv>.
A Danish page explains what we store (name, phone, email, address, note, order), why (to deliver and contact you), and how to ask for deletion (contact details). It is linked from the order form and the page footer.

**AC-7.2 Consent is recorded.**
On the Mac, run `docker compose exec db psql -U app -d cherry_app_dev -c 'select id, consent_at from orders order by id desc limit 1'`.
The latest order has a `consent_at` timestamp.

---

## 8. Admin access

**AC-8.1 Admin requires login.**
In a private window, open <http://localhost:3000/admin>.
You are redirected to `/admin/login`. No order data is visible.

**AC-8.2 Wrong password.**
On `/admin/login`, enter a wrong password.
You see "Forkert adgangskode" and stay on the login page.

**AC-8.3 Right password.**
Enter the value of `ADMIN_PASSWORD` from your `.env`.
You reach `/admin`. Your browser's dev tools show the session cookie as `HttpOnly` and `SameSite=Lax` or `Strict`.

**AC-8.4 Logout.**
Click "Log ud" and then open `/admin`.
You are redirected to `/admin/login`.

**AC-8.5 Admin fails closed.**
Remove `ADMIN_PASSWORD` from `.env`, restart `pnpm dev`, and try to log in with any password, including an empty one.
Login is refused and the server log says `ADMIN_PASSWORD` is not set.

**AC-8.6 Admin actions are protected on the server.**
Run `pnpm test:integration tests/integration/admin-auth.test.ts`.
It passes and checks that the status-change action rejects calls without a valid session, with an expired session (older than the 12-hour session length set in the config module), and with a tampered session cookie.

Review item (not a test): the password comparison uses a constant-time
function such as `crypto.timingSafeEqual`. The reviewing agent confirms this
by reading the login code and names the file and line.

**AC-8.7 The env names are documented.**
Run `grep -E '^(ADMIN_PASSWORD|SESSION_SECRET)=' .env.example`.
Both names are printed with placeholder values, not real secrets.

---

## 9. Admin: orders and statuses

**AC-9.1 Orders per delivery day.**
Log in and open `/admin`.
You see every delivery day from today onward that is open for ordering or has orders, including days past their cutoff that are not yet delivered. For example, on a Monday at 13:00, Tuesday is listed even though customers can no longer order for it. Each day shows "x / cap portioner" (e.g. "8 / 10 portioner") and a link to `/admin/dag/YYYY-MM-DD`.

**AC-9.2 The day view.**
Open a day that has orders.
Each order shows order number, time placed, name, phone, email (if given), address, postcode, note, dishes with quantities, total in kroner and status.

**AC-9.3 Allowed status changes.**
On one order, change *Ny* → *Betalt* → *Leveret*. On another, change *Ny* → *Annulleret*. On a third, change *Betalt* → *Annulleret*.
Each change is saved and still shown after a reload.

**AC-9.4 Blocked status changes.**
Run `pnpm test src/domain/order-status.test.ts`.
It passes and asserts that *Leveret* and *Annulleret* are final: no change away from them is allowed. *Ny* → *Leveret* (skipping *Betalt*) is also rejected.
Then, in `/admin`, open the day view for an order with status *Leveret* and for one with status *Annulleret* (e.g. those from AC-9.3). Neither order shows any status buttons.

**AC-9.5 Cancelled orders stay visible.**
After AC-9.3, the cancelled orders are still listed on the day view but marked *Annulleret*. They don't count in the portion total from AC-9.1.

**AC-9.6 Unavailable dishes stay on old orders.**
Place an order that contains a dish. In the seed file, set that dish to unavailable, run `pnpm db:seed`, and open the order's day view in `/admin`.
The order still lists that dish with its quantity and line price, and its total is unchanged.

---

## 10. Admin: kitchen summary and delivery list

**AC-10.1 Kitchen summary.**
On `/admin/dag/YYYY-MM-DD` for a day with orders, the "Køkken" section lists each dish with the total portions to cook, e.g. "Ghormeh sabzi: 6". Cancelled orders are not counted. The sum equals the day's portion total.

**AC-10.2 Delivery list.**
The "Levering" section on the same page lists orders that aren't cancelled, sorted by postcode and then address. Each line shows name, address, phone, note, and whether the order is paid.

**AC-10.3 Printable.**
Use the browser's print preview on the day page.
On A4, no content is cut off at the page edge, navigation and buttons are hidden, and each order stays on one page (no order is split across a page break).

**AC-10.4 Summary logic is tested.**
Run `pnpm test src/domain/kitchen-summary.test.ts`.
It passes and covers summing quantities across orders, leaving out cancelled orders, and sorting by postcode.

---

## 11. Quality gates and readiness

**AC-11.1 The fast gate is green.**
Run `pnpm verify`.
It exits with code 0 (lint, typecheck, unit tests). No unit test needs Postgres or the network: on the Mac, stop the database with `docker compose stop db`, run `pnpm verify` in the dev container, and it still exits with code 0. Then start the database again with `docker compose start db`.

**AC-11.2 Integration tests are green.**
Run `pnpm test:integration`.
It exits with code 0, including the new files named above. The template's sample insert test has been replaced by real order-flow tests.

**AC-11.3a Migrations apply cleanly.**
On a fresh dev database, run `pnpm db:migrate` and then `pnpm db:seed`.
Both exit with code 0. Take a table snapshot of `cherry_app_dev`, run `pnpm db:migrate` again, and take the snapshot again. It exits with code 0 and changes nothing: both snapshots are identical.

**AC-11.3b Reset is safe.**
Run `pnpm db:reset`, then `pnpm db:migrate` and `pnpm db:seed`.
All three exit with code 0 and the order page lists the dishes with no orders.
Take a table snapshot of `cherry_app_test`. Run `DATABASE_URL=$TEST_DATABASE_URL pnpm db:reset`.
It exits with a non-zero code, prints that the database name must end in
`_dev`, and changes nothing: a second snapshot of `cherry_app_test` is
identical to the first.

**AC-11.4 Production build.**
Run `pnpm build` and then `pnpm start`, and open <http://localhost:3000>.
The build succeeds with no errors. The order page works as in AC-5 against the dev database.

**AC-11.5 No new external hosts.**
With the app running inside the dev container, place an order and use `/admin`.
Everything works. Fonts are local or system fonts: the browser dev tools' Network tab shows no requests to hosts other than `localhost`.

**AC-11.6 Dependencies are justified.**
Run `git diff main -- package.json`.
Either no runtime or dev dependencies were added, or each one added is explained in the commit message that added it. `fast-check` is an expected dev dependency, for the property tests in AC-2.4 and AC-4.7.

**AC-11.7 The README describes Albalo.**
Open `README.md`.
It explains how to set `ADMIN_PASSWORD` and `SESSION_SECRET`, run `pnpm db:seed`, edit dishes in the seed file, and change business settings in the config module.

---

## Out of scope for version 1

- Online payment (Stripe, MobilePay API, QuickPay, Reepay) and refunds. This is the first candidate for version 2.
- Email or SMS notifications, to you or to customers.
- Customer accounts, login, order history and saved addresses.
- Customers cancelling or changing an order themselves. For now they contact you and you set *Annulleret*.
- Per-day menus, dish options or sizes (rice, tahdig, extras), and per-dish portion caps.
- A menu editor or business-settings editor in `/admin`. Dishes change through the seed file, and settings through the config module.
- Address lookup or autocomplete (DAWA, Google), distance-based delivery areas, and route planning.
- Customer-chosen time slots within 17–19.
- Blocking single dates (holidays, sick days). For now, adjust the cap or weekdays in config.
- Delivery fees, discounts, vouchers and gift cards.
- Pickup.
- Multiple admin users, roles, and login rate limiting.
- Automatic data deletion or retention jobs. Deletion requests are handled by hand.
- Deployment, hosting, a production database, a domain, HTTPS and backups.
- Integration with the existing website beyond a "Bestil mad" link.
- An English interface.

## Proposed order of slices (one pull request each)

1. **Danish foundation.** `lang="da"`, title "cherry", kroner `formatCents`, remove the sample page, local fonts. Covers AC-1.1 to AC-1.5.
2. **Business config and delivery days.** The config module, plus pure functions for open delivery days, cutoff and caps, with unit and property tests. No UI. Covers AC-2.1, AC-2.4 and AC-4.1.
3. **Dishes and seed.** `dishes` table migration, seed file, `pnpm db:seed`, `pnpm db:reset`, and a read-only menu on the order page. Covers AC-3.1 to AC-3.4 and AC-11.3b.
4. **Order schema and order action.** Extend `orders` and add `order_lines`. `quoteOrder` and `placeOrder` validate the input, and the server action only calls `placeOrder`. `placeOrder` enforces the cutoff and checks capacity in a transaction, with integration tests. Covers AC-2.3, AC-3.5, AC-3.6, AC-3.7, AC-4.4, AC-4.5, AC-4.7, AC-5.7, AC-5.9 and AC-11.3a.
5. **Order form and day picker.** The form, Danish errors, remaining portions and "Udsolgt". Covers AC-2.2, AC-4.2, AC-4.3, AC-4.8 and AC-5.1 to AC-5.6, plus AC-5.8.
6. **Confirmation page and privacy.** The token page, 404 page, MobilePay instructions, `/privatliv` and consent recording. Covers AC-6.1 to AC-6.3, AC-7.1 and AC-7.2.
7. **Admin login.** Shared password, session cookie, logout, failing closed and `.env.example`. Covers AC-8.1 to AC-8.7.
8. **Admin orders and statuses.** Day overview, day view and status changes. Covers AC-4.6, AC-6.4 and AC-9.1 to AC-9.6.
9. **Kitchen summary and delivery list.** Summary, sorted delivery list and print styles. Covers AC-10.1 to AC-10.4.
10. **Readiness.** README for Albalo, a production build check and a no-external-requests check. Covers AC-11.1, AC-11.2 and AC-11.4 to AC-11.7.
