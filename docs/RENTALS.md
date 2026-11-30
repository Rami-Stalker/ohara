# «تأجير الفساتين والأزياء» — rental shops

Shops that lend pieces by the day — wedding and evening dresses, abayas,
traditional wear, kids' outfits, jewellery, bags, shoes — and the rentals made
from them.

A woman finds a dress, picks her size and her days on the dress's own
calendar, sees exactly what it costs and what deposit she leaves, and sends the
request (or books instantly, if the shop allows). She collects it, wears it,
brings it back. The shop checks it, settles the deposit, and she reviews it —
including how the size ran.

It is built the way salons are (see [SALONS.md](SALONS.md)): owned by a
`SELLER` account, talking through the existing chat, notifying through the
existing notification service, delivering to the existing address book, using
the existing media uploads and exchange rates. What is new is a calendar of
**days**, and its invariant.

---

## Business kinds and the separate apps

`users.business_kind` is `STORE`, `SALON` or `RENTAL`. A woman chooses it on the
business application («شو نوع نشاطكِ؟»), and it decides **which app the client
opens**:

| Kind | App | Tabs |
| --- | --- | --- |
| `STORE` | The boutique workspace (unchanged) | Dashboard · Products · Orders · Analytics · Store |
| `SALON` | The salon app | Today · Bookings · Menu · Reviews · Account |
| `RENTAL` | The rental shop app | Today · Bookings · Wardrobe · Reviews · Account |

It chooses the *experience*, never the permissions. All three are `SELLER`,
hold `salon:manage` and `rental:manage`, and are vetted by the same seller
verification. A boutique can still open a salon or a rental shop from its
profile menu, and the screens are the same ones.

A salon or rental shop is **not** asked for a warehouse, shipping methods, a
return policy, product categories or bank details: nothing ships and no money
reaches them through Ohara. A shop can be built while the application is
pending; it can be **published** only once approved (`BUSINESS_NOT_VERIFIED`
otherwise). Staff can suspend or reinstate a shop or salon
(`PATCH /rentals/admin/:id/status`, `PATCH /salons/admin/:id/status`); a
suspended business cannot publish itself back.

---

## Data

| Table | What it holds |
| --- | --- |
| `rental_shops` | The shop: address, counter days and hours, rules (lead days, min/max days, cleaning days, cancellation hours), instant booking, delivery and fee, alterations, terms, roll-ups. |
| `rental_shop_media` | Its gallery. |
| `rental_closures` | Single days the counter is shut. |
| `rental_items` | A piece: category, colour, designer, price for `base_period_days`, `extra_day_price` (null caps the rental at the base period), deposit, late fee per day, retail value, notes. |
| `rental_item_media` | The piece's photographs. |
| `rental_item_variants` | One size and **how many of it the shop owns**, with optional bust/waist/hips/length. The row the booking lock is taken on. |
| `rental_bookings` | One rental. Local dates `start_date`, `end_date` and `blocked_until` (return + cleaning). Everything she was quoted is frozen on the row. |
| `rental_reviews` | One per completed rental: rating, how the size ran (`small`/`true`/`large`), the shop's reply. |

Code: `backend/src/modules/rentals/` — `rental-dates.ts` (pure day arithmetic and
pricing), `rental-availability.service.ts` (the range check, the per-day peak,
the calendar), `rental-bookings.service.ts` (the invariant and the lifecycle),
`rental-shops.service.ts` (directory, shop, wardrobe, summary, staff),
`rentals.scheduler.ts`.

Client: `lib/features/rentals/`.

---

## The one invariant

**A piece is never lent twice for the same day.**

A booking holds one unit of its size from `start_date` through `blocked_until`
inclusive. Inside a transaction the size row is locked `FOR UPDATE`, the most
units busy on **any single day** of the new range is counted exactly (a sweep
over the overlapping bookings — two short rentals that never meet hold one
unit, not two), and the booking is admitted only if that peak is below the
quantity, re-read under the lock.

`rentals.integration.spec.ts` races five bookings for one and for two units.
**Both cases fail if the `FOR UPDATE` line is removed** — checked when the test
was written. If you touch `book()` or `reschedule()`, delete the lock and watch
them go red before putting it back.

A shop cannot lower a size's quantity, or retire a size, below what is already
promised for some future day (`RENTAL_SIZE_COMMITTED`); a size left out of an
edit is retired, never deleted, because bookings point at it with `RESTRICT`.

---

## Dates, not instants

Rentals are reckoned in the shop's local calendar dates (`YYYY-MM-DD`),
`config.rentals.utcOffsetMinutes` (Damascus, +180). Pickup and return both
count: Thursday to Saturday is three days. Ranges are inclusive at both ends.
"Today" is computed in one place, `todayLocal`. The client never turns a rental
date into a `DateTime` with a time zone in it.

A range is refused, with a stable code and an Arabic message, when it is
invalid, too soon (`lead_days`), beyond the horizon, too short or too long, past
a capped base period, when pickup or return falls on a closed weekday or a
closure, or when the size is taken (`RENTAL_UNAVAILABLE`, 409).

---

## Lifecycle

```
REQUESTED ─confirm─▶ CONFIRMED ─picked-up─▶ PICKED_UP ─returned─▶ RETURNED ─complete─▶ COMPLETED ─▶ review
    │                    │
    ├─decline─▶ DECLINED ├─no-show─▶ NO_SHOW
    └────cancel──────────┴─▶ CANCELLED
```

* An instant-booking shop's rentals start `CONFIRMED`.
* Every move is a conditional update on the status it was checked in, so a
  customer cancelling in the same second as the shop confirms is told to
  reload rather than overwritten.
* Picked up / no-show are refused before the pickup day.
* Returned records `late_days` and `late_fee` (from the frozen per-day fee).
* Complete settles the deposit: a deduction cannot exceed it and needs a
  reason she will read; the shop may waive the late fee.
* Rescheduling moves both dates under the same lock, releasing the old days
  and holding the new ones in one step. Hers goes back to `REQUESTED` (unless
  the shop books instantly) and is limited (`rentals.maxReschedules`); the
  shop's is confirmed by the act.
* Cancelling inside `cancellation_hours` of the counter opening on pickup day
  is recorded as late, not refused.

## Scheduled jobs (all idempotent)

| Job | Does |
| --- | --- |
| `expireRequests` (30 min) | Withdraws requests unanswered for `requestExpiryHours` or whose pickup day came. |
| `remind` (hourly) | «استلام بكرا» and «الإرجاع بكرا», once each, claimed before sending. |
| `overdue` (2 h) | One late notice per day to her and the shop (`overdue_notified_on`); marks confirmed rentals whose whole range passed uncollected as `NO_SHOW`. |

## Money

Price, delivery fee, deposit, late fee and deductions are **recorded and
settled at the counter**. No ledger entry, escrow or commission — for the same
reason as appointments: the financial kernel is written for parcels that ship.
A deposit taken through the platform would be a `Payment` against the booking
released on `COMPLETED`; nothing above would change.

## Links

`/rentals/<slug>` (shop) and `/rental-items/<id>` (piece) are share links with
WhatsApp previews and App Links. Because `/rentals/:id` is also the JSON API
path, `share-negotiation.ts` sends browsers and preview crawlers to the landing
page and leaves the app's JSON requests alone — the same fix now applies to
`/salons/<slug>`, which until now returned raw JSON to a browser or WhatsApp.

## Testing

```bash
cd backend && node --test --require ./scripts/test-database-guard.js \
  --require ts-node/register --require tsconfig-paths/register \
  "src/modules/rentals/**/*.spec.ts"      # 9 unit + 13 integration
flutter test test/rentals_test.dart
```
