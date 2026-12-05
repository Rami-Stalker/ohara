# Node.js Backend API Contract

Base URL: `<host>/v1` — `AppEnv.apiBaseUrl` in the app (`AppEnv.baseUrl` +
`/v1`). With `API_PREFIX` set on the server it is `<host>/<prefix>/v1`. Paths
below are written without the version.

## Versioning

Every route is served at **both** `/v1/<path>` and the bare `/<path>`
(`backend/src/common/versioning/api-versioning.ts`).

- **The bare path is a compatibility promise.** Builds shipped before
  versioning call it, and it answers exactly as `/v1` does. New builds call
  `/v1` (the Flutter client does as of this change).
- **A shipped version never changes shape.** A breaking change — a field
  removed, renamed or retyped, a status code changed, a list turned into a
  page — ships as a new handler under `@Version('2')`. `/v2/<path>` gets the
  new shape; `/v1/<path>` and the bare path keep the old one. Adding a field
  is not breaking and needs no new version.
- **Retiring a version** is decided from traffic, not from a calendar:
  `GET /health/api-versions` (super admin / admin) counts requests per version
  since the process started, and only requests that reached a handler —
  health probes, media downloads and unknown paths are not counted. The bare
  paths can be withdrawn once that count for `unversioned` has been at zero
  through a full release cycle; a version likewise. `GET /health/version`
  publishes `api.current` and `api.supported` to anyone.
- **Not versioned:** stored media URLs (`/media/files/...`, mounted outside
  the API so saved URLs never break), the chat WebSocket (`/ws/chats`), and
  links meant for a browser (share pages, the driver link).
- **Code that reasons about paths** — permissions, required idempotency keys,
  audit categories — must compare `canonicalPath(...)`, which strips the
  prefix and the version. Comparing the raw path made `/v1` deny every shop
  team member and let a client skip a required idempotency key.

### Minimum app version

Every request from the app carries `X-App-Version` (its real version, read
with `package_info_plus` at startup) and `X-App-Platform` (`android`, `ios`,
`web`, …). With `MIN_APP_VERSION` set, an older build is answered **426**,
before rate limiting or authentication can answer it with something it would
misread:

```json
{ "statusCode": 426, "error": "Upgrade Required", "code": "UPGRADE_REQUIRED",
  "message": "…", "details": { "min_version": "1.2.0", "store_url": "https://…" } }
```

The app covers itself with an update screen (`UpdateRequiredGate`), with a
button to `APP_STORE_URL_ANDROID` / `APP_STORE_URL_IOS` for its platform (only
`https` links are opened). Versions compare numerically (`1.10.0` is newer
than `1.9.0`); a build suffix (`+7`) is ignored.

Deliberately not refused: requests with no version header (every build from
before the header existed, and anything that is not the app — for those
builds the lever is retiring the bare paths), a header that is not a
version, and `/health`. `MIN_APP_VERSION` unset enforces nothing; set to
something that is not a version, the server refuses to start.
`GET /health/version` publishes `api.min_app_version`.

**To retire a build:** ship the new version, wait until it is in the
stores, then set `MIN_APP_VERSION` to it and restart.

All JSON fields use **snake_case**. Authenticated routes expect:

```
Authorization: Bearer <access_token>
```

## Auth (`/auth`)

| Method | Path | Body | Response |
|--------|------|------|----------|
| POST | `/auth/login` | `{ email, password }` | `{ user, tokens: { access_token, refresh_token } }` |
| POST | `/auth/register` | `{ name, email, password }` | same as login |
| POST | `/auth/refresh-token` | `{ refresh_token }` | same as login |
| GET | `/auth/me` | — | `user` object or `{ user: {...} }` |
| POST | `/auth/forgot-password` | `{ email }` | `{ message }` |

## Users

| Method | Path | Notes |
|--------|------|-------|
| GET/PATCH | `/users/me` | Profile read/update |

## Social

| Method | Path | Notes |
|--------|------|-------|
| GET | `/posts/feed` | List of posts (author, product embedded) |
| POST | `/posts` | Create post |
| POST | `/posts/:id/like` | Toggle like |
| GET | `/stories` | Active stories |
| GET | `/content/:id` | One piece — post, reel or story. `@OptionalAuth`; what a shared link opens. Declared last among the GETs on that controller, since `:id` would otherwise shadow `feed`, `reels`, `stories`, `saved` and `muted`. |

## Shareable links

HTML rather than JSON, and unauthenticated. Full account in
[SHARE_LINKS.md](SHARE_LINKS.md).

| Method | Path | Notes |
|--------|------|-------|
| GET | `/product/:id` | Product landing page, with Open Graph tags |
| GET | `/p/:id` | Post, reel or story |
| GET | `/user/:id`, `/u/:id` | Profile |
| GET | `/user/:id/products` | Storefront |
| GET | `/collection/:key` | A shelf of the catalogue |
| GET | `/rooms/join/:slug` | Room invite. Distinct from `POST /rooms/join/:slug`, which admits her |
| GET | `/invite/:code` | Referral. Web only — the app deliberately does not claim it |
| GET | `/` | The bare origin, which used to answer a JSON 404 |
| GET | `/.well-known/assetlinks.json` | Android App Links association |
| GET | `/.well-known/apple-app-site-association` | iOS Universal Links association |

## Products

| Method | Path | Notes |
|--------|------|-------|
| GET | `/products` | Paginated list |
| GET | `/products/trending` | Trending products |
| GET | `/products/:id` | Product detail |

## Commerce

| Method | Path | Notes |
|--------|------|-------|
| GET | `/orders` | User orders |
| GET/POST/DELETE | `/favorites` | Wishlist |

## Chat

| Method | Path | Notes |
|--------|------|-------|
| GET | `/chats` | Conversation threads (`?q=` searches names and messages) |
| POST | `/chats` | Open or reopen a thread: `{ product_id, seller_id? }`, `{ order_id }` or `{ participant_id }` |
| GET | `/chats/:id` | One thread's header, with its unread count, and for the buyer `peer_response_hours` — the seller's median first reply over 60 days (null under 3 answered threads) |
| GET | `/chats/:id/messages` | Newest page, oldest first. `?before=<sent_at>&limit=` pages back |
| POST | `/chats/:id/messages` | `{ content, kind?, client_id?, attachments? }` — a repeated `client_id` returns the stored message instead of a duplicate |
| PATCH | `/chats/:id/read` | `{ message_id? }` — read up to that message (or the end); never moves backwards. Also clears «تعليم كغير مقروءة» |
| POST | `/chats/:id/offers` | «عرض خاص» (the thread's seller only): `{ product_id, discount_percent (5–70), valid_hours (1–168) }` — creates a single-use coupon for this buyer on this product, funded by the seller, and sends it as a message (`metadata.offer`) |
| GET/PUT | `/seller/chat-auto-reply` | «الرد التلقائي» (sellers): `{ enabled, message }` — sent once per thread per 12 h to a customer's message while the seller is offline; marked `metadata.auto_reply` and excluded from response-time figures |
| PATCH | `/chats/:id/pin` | «تثبيت المحادثة»: `{ pinned }` — her side only, at most 3; pinned threads lead `GET /chats` (`pinned_at` on the thread) |
| PATCH | `/chats/:id/unread` | «تعليم كغير مقروءة» — her side only (`marked_unread: true` on the thread); the other side's receipts are untouched |
| GET | `/chats/:id/scheduled` | Her messages in this thread still waiting to be sent, soonest first |
| POST | `/chats/:id/scheduled` | «جدولة الرسالة»: `{ content, send_at }` — text only, 1 minute to 1 year ahead, at most 20 waiting per thread |
| POST | `/chats/:id/scheduled/:scheduledId/send` | Send a scheduled message now |
| DELETE | `/chats/:id/scheduled/:scheduledId` | Cancel a scheduled message before it goes |
| POST/DELETE | `/chats/blocks/:userId` | Block / unblock |
| POST | `/chats/:id/reports` | Report the other participant |

The socket at `/ws/chats` (bearer token as the `reem.auth.bearer`
subprotocol) pushes `message.created` (with `is_mine` answered per
recipient), `messages.delivered` (`message_ids`), `messages.read`
(`user_id`, `up_to`), `typing` and `presence.changed`. A message is
delivered the moment the recipient's open socket receives it. Errors carry
`source_event` and the `client_id` of the send that failed.

## Store advertising (`/ads`)

Seller-only. Plans, quotes, smart suggestions, campaigns and their results.
Full account in [STORE_ADS.md](STORE_ADS.md).

| Method | Path | Notes |
|--------|------|-------|
| GET | `/ads/plans` | Her plan and credit, every plan, a recommendation |
| POST | `/ads/plans/subscribe` | `{ tier }` — paid from earnings; send `Idempotency-Key` |
| POST | `/ads/quote` | `{ offer_id, placement, days, audience? }` → price, reach, share of voice |
| GET | `/ads/suggestions` | Which pieces to promote, and why |
| GET | `/ads/overview` | Spend, reach, taps, attributed orders and sales |
| GET | `/ads/audience/governorates` | Targetable governorates with shopper counts |
| GET/POST | `/ads/campaigns` | List / create-and-launch (send `Idempotency-Key`) |
| PATCH | `/ads/campaigns/:id/status` | Pause or resume |

## Salons and appointments (`/salons`, `/appointments`)

«الصالونات والجمال». The directory and a salon's page are public — a shared
salon link has to open for somebody who has not signed in. Everything else is
authenticated, and the owner's routes demand `salon:manage`.

Availability is **never** computed by a client: `/salons/:id/availability`
returns the free start times and a booking sends one of those instants back
untouched. See [SALONS.md](SALONS.md) for the booking invariant.

| Method | Path | Notes |
|--------|------|-------|
| GET | `/salons` | Directory. `q`, `governorate`, `city`, `category`, `min_price`, `max_price`, `min_rating`, `home_service`, `sort` (`rating` default, `reviews`, `newest`, `price_asc`, `price_desc` — price is the cheapest bookable service, in SYP) |
| GET | `/salons/categories` | Service categories with live counts |
| GET | `/salons/areas` | Localities that actually have salons |
| GET | `/salons/mine` | The caller's own salon, or `null` |
| GET | `/salons/:id` | By id **or slug**. Lists only bookable services: a home-only service is hidden while the salon has home visits off |
| GET | `/salons/:id/reviews` | Paginated |
| GET | `/salons/:id/availability` | `service_id`, `date` (`YYYY-MM-DD`) → free slots |
| GET | `/salons/:id/open-days` | `service_id`, `days` → slot counts per day |
| POST | `/salons/:id/appointments` | `{ service_id, starts_at, at_home?, address_id?, note? }`. Refused (403) for the salon's own owner |
| PUT | `/salons` | Upsert the caller's salon. Replaces the row: send every field. `status` moves between `DRAFT` and `ACTIVE` only |
| POST | `/salons/services` | Add a service |
| PATCH | `/salons/services/:serviceId` | Edit one of **her own** services (another salon's is 404). Replaces the row: send every field |
| DELETE | `/salons/services/:serviceId` | Soft-close it — never deleted, because appointments reference it |
| PUT | `/salons/hours` | Replaces the whole week at once |
| POST/DELETE | `/salons/closures[/:date]` | Single closed dates |
| GET | `/salons/:id/queue` | The owner's queue. `filter` = `pending` / `upcoming` / `past` |
| POST | `/salons/reviews/:reviewId/reply` | The salon's answer to a review |
| GET | `/appointments` | Hers. `filter` = `upcoming` / `past` |
| GET | `/appointments/:id` | Either side; the salon's copy carries the customer block |
| POST | `/appointments/:id/cancel` | `{ reason? }`. Late cancellation is recorded, not refused |
| POST | `/appointments/:id/review` | `{ rating, body? }`, once, after `COMPLETED` |
| POST | `/appointments/:id/confirm` | Salon only |
| POST | `/appointments/:id/complete` | Salon only |
| POST | `/appointments/:id/no-show` | Salon only |

Every appointment payload carries `can_cancel` and `can_review`, decided by the
server, so a client can never offer a button the API would refuse. It also
carries `travel_fee` (frozen at booking, like `price`) and its salon's owner,
contact details and `cancellation_hours`.

Salons and appointments carry `utc_offset_minutes` (from
`SALON_UTC_OFFSET_MINUTES`, default `180`): clients print every time on the
salon's clock, not the device's.

## Fit reviews (`/fit-profile`, `/reputation/products/:id/…`)

«تقييمات من بمقاسي».

| Method | Path | Notes |
|--------|------|-------|
| GET | `/fit-profile` | Hers alone, with the sizes the picker offers |
| PUT | `/fit-profile` | `{ height_cm?, usual_size?, share_on_reviews? }`; `null` clears |
| GET | `/reputation/products/:id/reviews` | `filter` = `near_me` / `photos` (optional) |
| GET | `/reputation/products/:id/fit` | Fit tally overall and for women her size, suggested size, photo count |

`POST /reputation/products/:id/reviews` also takes `fit`, `photo_urls` (≤ 4,
her own `review` uploads) and `share_fit`. See [FIT_REVIEWS.md](FIT_REVIEWS.md).

## Occasions (`/occasions`)

«مناسباتي». Every route is authenticated and scoped to the caller.

| Method | Path | Notes |
|--------|------|-------|
| GET | `/occasions` | `scope` = `upcoming` (default) / `past` |
| GET | `/occasions/:id` | Includes `repeats` — where the same people saw this outfit |
| POST | `/occasions` | `{ title, kind, date, starts_at_time?, location?, circle?, note?, look_id?, appointment_id?, reminders_enabled? }` |
| PATCH | `/occasions/:id` | Any of the above; `null` clears or unlinks |
| PUT | `/occasions/:id/steps/:key` | `{ done }` — only `gift` can be ticked by hand |
| DELETE | `/occasions/:id` | |

`steps`, `progress`, `next_step` and `days_left` are the server's. See
[OCCASIONS.md](OCCASIONS.md).

## Review summary and complete the look

«ملخص المراجعات»: from three approved reviews, a summary computed by rules —
average, the fit-vote split («المقاس صغير شوي» at 40%+), and aspects (quality,
size, colour, delivery, price, comfort, scent) praised or criticised by at
least two agreeing reviews. Cached per product and recomputed when the review
count changes. When `REVIEW_SUMMARY_PROVIDER=anthropic` and a key are set, a
nightly job asks Claude (`claude-opus-5-5`, low effort, server-side refusal
fallback) to rephrase it; the sentence is kept only if it is Arabic and quotes
no number the digest did not contain, and the app labels it «ملخّص آلي».

«أكملي الإطلالة»: the commerce graph's complements and bought-together pairs,
then live co-purchases from the last 180 days, then the same boutique's best
sellers — never the same department.

«خلص عندكِ؟»: one reminder 45–75 days after a beauty product is delivered,
unless she has bought it again (MARKETING category).

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/products/:id/review-summary` | Public. `{ summary: null \| { summary, generated_by, reviews_count, average, fit, praised[], criticised[] } }` |
| GET | `/products/:id/complete-the-look` | Public. `limit` ≤ 20. `{ products[] }` |

## Product Q&A «أسئلة وأجوبة»

Public questions on a product. Anyone signed in may ask (10 a day). Only a
boutique that lists the piece (`seller`) or a woman who received it
(`buyer`) may answer, and the badge says which; the boutique's answer is
shown first, then the most helpful. Phone numbers, messenger handles and
links are refused (`CONTACT_DETAILS_NOT_ALLOWED`). Listing boutiques are
told of a new question; the asker is told of each answer.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/products/:id/questions` | Public. `page`, `limit` ≤ 30. `{ total, can_answer, questions[] }` |
| POST | `/products/:id/questions` | `{ text }` 5–300 characters |
| POST | `/questions/:id/answers` | `{ text }` 2–600 characters; `NOT_ALLOWED_TO_ANSWER` |
| POST | `/answers/:id/helpful` | Toggles «مفيد»; not on her own answer |
| DELETE | `/questions/:id` | Withdraw her own question |
| DELETE | `/admin/questions/:id`, `/admin/answers/:id` | Moderators: hide |

## Team prices «اشتري مع صديقاتك»

A boutique sets a team price and size (2–5, at least 5% off) on an offer. A
shopper starts a team and shares `/team/:code`; when the last seat fills,
every member may buy at the team price for 48 hours. Joining costs nothing,
so an unfilled team (24 h) needs no refund. Checkout applies the price like a
flash-sale price and spends the seat in the order's transaction (a race for
one seat fails the second order); a cancelled order gives the seat back
while the window is open.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/products/:id/teams` | Public. The team offers, open teams, and hers |
| GET | `/teams/:code` | Public. One team — members by first name only |
| GET | `/teams/mine` | |
| POST | `/offers/:id/teams` | Start (returns her existing one if any) |
| POST | `/teams/:code/join` | `TEAM_FULL`, `TEAM_EXPIRED`, `ALREADY_IN_A_TEAM` |
| PUT | `/seller/offers/:id/team` | `{ team_price \| null, team_size? }` — her own offer |
| GET | `/team/:code` | Share landing page (app link) |

## Saved searches «بحث محفوظ»

A saved search is the search endpoint's own parameters (`q` plus `category`,
`min_price`, `max_price`, `rating`), so opening one replays it exactly. A
daily digest — at most one per search per 20 hours, MARKETING category so it
respects quiet hours — counts what was listed or relisted since the last one,
asked through `SearchService.newMatchesSince`, the search screen's own
matching and early-access gate.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/saved-searches` | With `new_count` since she last opened each |
| POST | `/saved-searches` | `{ q?, filters?, name?, notify? }` — words or filters required; the same search is not saved twice; max 20 |
| PATCH | `/saved-searches/:id` | `{ name?, notify? }` |
| POST | `/saved-searches/:id/opened` | Resets the badge |
| DELETE | `/saved-searches/:id` | |

## Price history and alerts

«سجل السعر»: one row per product per Damascus day with the lowest and highest
price of any live, in-stock offer, in SYP — sampled hourly and on every price
cut. «نبّهيني إذا نزل السعر»: rings once when the cheapest offer reaches her
target, then is spent until set again.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/products/:id/price-history` | Public. `days` 7–180 (default 30). `{ current, lowest, highest, is_lowest, below_high_percent, days_tracked, suggested_targets[], points[] }` |
| GET | `/price-alerts` | Her alerts with the current price |
| PUT | `/price-alerts/:productId` | `{ target_price }` in SYP, below the current price; re-arms a spent alert |
| DELETE | `/price-alerts/:productId` | |

## Gift links «هدية برابط»

A gift sent without knowing the address. Checkout takes `gift: {
recipient_fills_address: true, recipient_name, recipient_phone, governorate,
district?, is_rural? }` and no `shipping`; the order is priced on that
governorate and must be prepaid. The response carries `gift_link: { url,
status, recipient_name, expires_at }`. The recipient claims within 7 days,
proving it is her with the phone the buyer gave; until then the parcel can be
prepared but `SellerOrderWorkflowService.move` refuses `READY_TO_SHIP` and
later. Unclaimed links are cancelled and refunded by `GiftClaimsScheduler`.
The buyer never sees the address.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/orders/:id/gift-link` | The buyer's link and its status |
| GET | `/gifts/:token` | Public. Who it is from, the card and the items — never prices |
| POST | `/gifts/:token/claim` | Public. `{ phone, city, address_line, district?, landmark?, latitude?, longitude? }` |
| GET / POST | `/gift/:token` | Public HTML page with a plain form, for a recipient without the app; no script, `form-action 'self'`, never cached |

## Close friends and story stickers

«المقرّبات» is a private list; a story published to it (`audience:
close_friends` on `POST /seller/stories`) is visible to the author and the
people on the list only — enforced by the content platform's one visibility
rule (`CLOSE_FRIENDS` in `content-feed.service.ts`). Nobody is told they were
added. A close-friends story is not announced to followers.

`POST /seller/stories` also takes `stickers[]` (at most 3): `{ kind: poll,
question, options[2..4] }`, `{ kind: question, prompt }`, `{ kind: countdown,
title, ends_at }`, each with optional `x`, `y` in 0–1. `GET /stories` returns
`audience` and `stickers` with the viewer's state.

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/close-friends` | Her list |
| GET | `/close-friends/suggestions` | `q?` — people she follows, mutual first; a search reaches everyone |
| PUT | `/close-friends/:userId` | Add |
| DELETE | `/close-friends/:userId` | Remove |
| POST | `/stories/:id/stickers/:stickerId` | `{ option_index }` \| `{ text }` \| `{ remind }` — returns the sticker as she now sees it; a poll's tally appears once she has voted, and a vote stands |
| GET | `/seller/stories/:id/stickers` | Author only: tallies, who voted what, every question, reminder count |

## Instalments (`/installments`)

«قسّطيها» — a down payment at checkout, the rest in monthly instalments, no
interest or fees. Checkout takes `installment_count` (2, 3 or 4) beside
`payment_method`; the method pays the down payment and must not be cash at the
door. See [INSTALLMENTS.md](INSTALLMENTS.md).

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/installments/quote` | `amount`, `currency`. Open to a guest. `{ eligible, reason, reason_code, tier, max_total, plans[] }` |
| GET | `/installments` | Her plans |
| GET | `/installments/:id` | One plan with its schedule |
| POST | `/installments/installment/:id/pay` | `{ method: PLATFORM_WALLET \| BANK_TRANSFER \| HAWALA, reference? }` |
| GET | `/installments/admin/transfers` | Finance: instalment transfers waiting to be matched |
| POST | `/installments/admin/transfers/:id/confirm` | `{ note? }` |
| POST | `/installments/admin/transfers/:id/reject` | `{ reason }` — shown to her |
| GET | `/installments/admin/plans` | `status?` |

## Ohara AI Stylist (`/ai/stylist`)

The conversational shopping assistant. Every route is authenticated: a stylist
thread records what someone told an assistant about her body, her budget and
her occasions, and that is not a thing to hang off an anonymous session.

The pipeline behind these routes is fixed — understand, retrieve, rank,
assemble, persist, phrase — and **phrasing comes last, after the products are
already chosen and written down**. A language model, when one is configured at
all, reads sentences and writes sentences; it never selects a product, a price
or a stock level. With `AI_STYLIST_PROVIDER` unset the whole feature runs
deterministically, which is also the mode the tests run in.

| Method | Path | Notes |
|--------|------|-------|
| GET | `/ai/stylist/bootstrap` | Opening prompts, recent threads, stored preferences, and the closed vocabularies the client's chips are drawn from |
| GET | `/ai/stylist/conversations` | Her active threads |
| POST | `/ai/stylist/conversations` | `{ title?, message? }` — a message opens and answers in one round trip |
| GET | `/ai/stylist/conversations/:id` | Transcript, with each turn's cards and look attached to the turn that produced them |
| DELETE | `/ai/stylist/conversations/:id` | Archives |
| POST | `/ai/stylist/conversations/:id/messages` | `{ content, modality? }` → the turn. Throttled to 20/min |
| POST | `/ai/stylist/outfits` | Builds a look from a brief posted as controls rather than typed |
| GET | `/ai/stylist/outfits` | `?status=SUGGESTED\|SAVED\|DISMISSED` |
| GET | `/ai/stylist/outfits/:id` | One look |
| PATCH | `/ai/stylist/outfits/:id` | `{ status }` — saving a look |
| GET | `/ai/stylist/recommendations` | Her card history |
| POST | `/ai/stylist/recommendations/:id/feedback` | `{ feedback }` — `LIKED`, `SAVED`, `DISMISSED`, `ADDED_TO_CART`, `PURCHASED` |
| GET | `/ai/stylist/preferences` | Stated taste plus what her behaviour says |
| PATCH | `/ai/stylist/preferences` | Partial: modesty, personas, colours, sizes, budget band |
| POST | `/ai/stylist/preferences/refresh` | Recomputes the behaviour-derived half |

### A turn

`POST /ai/stylist/conversations/:id/messages` answers with the exchange, the
cards, and the brief it was answered against:

```jsonc
{
  "conversation": { "id": "…", "brief": { … } },
  "user_message": { "role": "USER", "content": "بدي فستان سهرة بميزانية 900 ألف" },
  "message": {
    "role": "ASSISTANT",
    "content": "لقيتلك 6 خيارات فستان بتناسب سهرة، كلها متوفرة حاليًا. …",
    "engine": "reem-stylist-rules-v1",   // or the model id, when one answered
    "recommendations": [
      {
        "id": "…",
        "product": { … },                // the ordinary catalogue product shape
        "reason": "اخترتلك هالقطعة لأنها ضمن ميزانيتك (341 ألف ل.س) ومحتشم متل ما بتحبّي.",
        "reason_codes": ["BUDGET_FIT", "MODESTY_MATCH"],
        "quoted_price": { "amount": "341000.0000", "currency": "SYP" },
        "feedback": "NONE"
      }
    ],
    "outfit": null,                      // populated when she asked for a look
    "follow_ups": ["رتّبيلي إطلالة كاملة", "وريني أرخص"]
  },
  "brief": { "occasion": "evening", "budget_max": 900000, "chips": [ … ] }
}
```

Two fields carry the guarantees:

- **`reason_codes`** is the machine-readable version of `reason`. The sentence
  is rendered *from* the codes, so a card can never claim a match the ranker
  did not actually make.
- **`quoted_price`** is frozen when the card is produced, so a later price
  change cannot rewrite what she was shown.

Products travel through the same serializer the catalogue, search and discovery
use, so a stylist card is the *same* object as a search result and the client
renders it with the widget it already has.

### When nothing matches

A fully specified brief — black, size M, under 500k, modest, by Thursday — can
easily match nothing, and answering a paragraph with "لا يوجد" fails at the one
thing the feature exists for. Constraints are therefore dropped in a fixed
order (keywords, colour, size, budget headroom, budget entirely, then
neighbouring categories) and **every drop is reported in the reply**. Being
shown things over budget is acceptable; being shown them silently is not.

## Ohara Trend Engine (`/trends`)

Market analysis, trend scoring, demand forecasting and Arabic insights, built
on the tables the platform already writes. There is no separate analytics
service: the engine is a module inside this API, sharing the Prisma client, the
guards and `PricingModule`.

**The load-bearing rule: every number is arithmetic over rows.** A language
model is allowed to read a finished finding and rewrite the sentence around it.
It never decides what is trending, never computes a figure, and never sees a
customer. With `TREND_LLM_PROVIDER` unset — the default — Arabic templates do
the phrasing and nothing about the numbers changes.

### The pipeline

Runs nightly at 02:15 UTC (`TRENDS_SCHEDULER_ENABLED=true`), in one order,
because each stage consumes the previous one:

```
collect → score → forecast → search intelligence → insights → prune
```

| Stage | Writes | What it does |
| --- | --- | --- |
| Collect | `product_demand_daily`, `seller_demand_daily`, `category_demand_daily`, `trend_attribute_daily`, `search_term_daily` | One row per subject per day, from orders, offers, favourites, reviews and analytics events. Idempotent per day; the last three days are re-read every night because facts settle late. |
| Score | `product_trend_scores`, `category_trend_scores` | The deterministic 0–100 kernel over 7/14/30-day windows, with its nine components and a confidence stored beside the total. |
| Forecast | `trend_forecasts` | Holt's damped trend with a half-strength weekday index, per seller-product, per product and platform-wide, over 7/14/30-day horizons. |
| Search | `unmet_demand_signals` | Normalised queries, facet extraction, and the two kinds of miss: nothing came back, or something did and nobody wanted it. |
| Insights | `trend_insights` | Rules fire on the scores; Arabic templates phrase them; a model, if configured, phrases them better. |
| Prune | — | Deletes raw `analytics_events` past `RAW_EVENT_RETENTION_DAYS`. |

Every stage records a `trend_engine_runs` row: what it covered, how long it
took, how many rows it wrote, and why it failed.

### Trend Score

0–100 from nine weighted components, and **sales are only 17% of it** — that is
the point. A product being viewed, searched for and added to carts at an
accelerating rate outscores a steady seller, which is the moment a merchandiser
can still act.

| Component | Weight | | Component | Weight |
| --- | --- | --- | --- | --- |
| Sales velocity | 0.17 | | Acceleration | 0.11 |
| View growth | 0.13 | | Engagement | 0.10 |
| Conversion | 0.13 | | Search growth | 0.10 |
| Cart growth | 0.12 | | Quality (Wilson) | 0.08 |
| | | | Availability | 0.06 |

Each score carries a `stage` — `EMERGING`, `RISING`, `PEAKING`, `STEADY`,
`COOLING`, `DECLINING`, `DORMANT` — and a `confidence` from its exposure.
`EMERGING` is the one the engine exists for: steep, accelerating growth on a
product that has not sold much yet.

### Seller routes

Always scoped to the caller. No route accepts a seller id, and none would
honour one; the id comes from the token.

| Method | Path | Returns |
| --- | --- | --- |
| GET | `/trends/seller/overview?window=D7` | Headline, demand signals, trending, emerging, low-conversion alerts, stock opportunities, forecast, series, recommended actions |
| GET | `/trends/seller/products?window=&stage=&limit=` | Her products, scored |
| GET | `/trends/seller/products/:id?window=` | One product with its score history and daily facts |
| GET | `/trends/seller/forecast?horizon_days=14` | Her sales forecast |
| GET | `/trends/seller/insights` | Her recommended actions |
| PATCH | `/trends/seller/insights/:id` | `{ status }` — acknowledge, action or dismiss |

### Admin routes

`analytics:read` to read; `trends:manage` to act.

| Method | Path | Returns |
| --- | --- | --- |
| GET | `/trends/admin/overview?window=D7` | Everything below, in one payload |
| GET | `/trends/admin/categories?window=` | Category trends with in-stock coverage |
| GET | `/trends/admin/colors?days=&limit=` | Colour demand, with share now against a window ago |
| GET | `/trends/admin/prices?days=&limit=` | Price-band demand |
| GET | `/trends/admin/attributes?dimension=&scope_id=` | Any facet: colour, price band, brand, size |
| GET | `/trends/admin/products?window=&stage=&category_id=` | The leaderboard; `stage=EMERGING` and `stage=DECLINING` are the two ends |
| GET | `/trends/admin/products/:id?window=` | One product, 90 days of score history and daily facts |
| GET | `/trends/admin/search?days=&rising=` | Search terms with their miss rates |
| GET | `/trends/admin/unmet-demand?status=` | Questions the catalogue could not answer |
| GET | `/trends/admin/unmet-demand/:termKey/matches` | What would answer one today |
| PATCH | `/trends/admin/unmet-demand/:id` | `{ status, note }` — the buyer's sourcing workflow |
| GET | `/trends/admin/forecast?horizon_days=30` | Platform demand forecast |
| GET | `/trends/admin/sellers?days=&limit=` | Seller performance, with cancellation and return rates beside the growth |
| GET | `/trends/admin/opportunities?window=` | Category gaps, unmet searches and price-band gaps, ranked together |
| GET | `/trends/admin/insights` | Market insights |
| PATCH | `/trends/admin/insights/:id` | `{ status }` |
| GET | `/trends/admin/runs` | The last twenty pipeline runs |
| POST | `/trends/admin/recompute` | `{ lookback_days, rollup_only }` — refused while a run is in flight |

### Privacy

Enforced at the collection boundary, which is the last point the engine can see
a person at all.

- The fact tables carry counts and money. No user id, no session id, no query
  attributable to anyone.
- Distinct-viewer counts are k-anonymised at write time: below five they are
  written as zero, because a "1 viewer" beside a date is a person.
- Raw `analytics_events` — the only rows carrying an identity — are aggregated
  and then deleted on a 90-day retention clock.
- A model is sent a kind, a subject label and a bag of already-rounded figures.
  Never a customer, an order, or the catalogue.

### Where machine learning attaches

Three seams, all already load-bearing rather than aspirational:

- **Ranking.** `product_trend_scores.method` records which kernel wrote a row.
  A learned ranker becomes a second writer with a different `method`, and the
  two can be compared on the same days before anything is switched.
- **Forecasting.** `TrendForecastMethod.MODEL` already exists. A predictor
  implements `ForecastResult` and nothing downstream cares which arithmetic
  produced the points.
- **Narration.** The `TREND_LLM` provider seam, which takes findings and
  returns prose, and never the other way round.

## Settings

| Method | Path | Notes |
|--------|------|-------|
| GET/POST | `/addresses` | Shipping addresses |
| GET | `/coupons`, `/rewards`, `/notifications` | |
| GET/POST | `/payment-methods` | |

## Admin console

Reachable by every staff role — `SUPER_ADMIN`, `ADMIN`, `OPERATIONS_ADMIN`,
`SUPPORT_ADMIN`, `FINANCE_ADMIN`, `CONTENT_MODERATOR`, `SUPPORT` — and by no
other role. Which routes a given member of staff may call is decided per route
by the permission named below, resolved from `defaultPermissionsForRole` plus
any `UserRoleAssignment` rows. The role list is the outer fence; the permission
is the actual narrowing.

`/auth/me` returns the caller's resolved permission set alongside the user, so
the client can draw only the destinations that person can open. That is for
presentation; the server judges every request on its own.

### Lists

Every list below accepts `?page=&limit=&q=&status=` and answers with the same
envelope, so a console can page and say how much it is not showing:

```json
{ "items": [], "page": 1, "limit": 25, "total": 0, "has_more": false }
```

`q` and `status` are applied in the database, never to the page already in
hand. Some lists add one scalar beside the envelope — `pending` on seller
applications, `open` on the support, moderation and report queues.

| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/admin/stats` | `admin:dashboard` | Platform counters and 30-day trends |
| GET | `/admin/search` | `account:read` | `?q=` (3+ characters in the console). Accounts, orders, products and tickets at once, 5 of each, each kind only for a seat that may open its section. Phone numbers match however they are typed (`0944 123…` finds `+963944123…`). Each hit names the `query` its section should open on |
| GET | `/admin/orders` | `order:read` | Searchable by number, recipient, phone |
| POST | `/admin/orders/:id/cancel` | `order:manage` | `{ reason (10+), on_behalf: customer\|seller }`. Cancels every parcel that can still be cancelled (not yet handed to a courier, or delivery failed), returns stock, cancels an uncollected shipment, refunds what was paid, tells each boutique. Parcels already on the road are left alone |
| POST | `/admin/orders/:id/refund` | `finance:write` | Finishes refunds owed on cancelled or refused parcels of a paid order. Idempotent: a second call finds nothing owed |
| GET | `/admin/products` | `product:manage` | Searchable by title, slug, GTIN |
| PATCH | `/admin/products/:id` | `product:manage` | `{ status?, is_featured?, show_in_feed?, reason? }` |
| GET | `/admin/users` | `user:manage` | Rows carry `is_disabled` / `disabled_at` |
| PATCH | `/admin/users/:id` | `user:manage` | `{ role?, disabled?, disabled_for_days? (1–365, with `disabled: true`), reason? }`; a timed suspension is lifted by the admin scheduler within five minutes of its end (`disabled_until` on the row); refuses self-administration, and reaches only accounts and roles ranked below the actor. Granting a staff role by anyone but `SUPER_ADMIN` is held: answers `{ approval_required: true, request }` |
| GET | `/admin/sellers` | `seller_verification:review` | Sellers with verification status |
| GET | `/admin/seller-applications` | `seller_verification:review` | Pending first; `pending` count included |
| GET | `/admin/seller-applications/:id` | `seller_verification:review` | Full application + review history |
| PATCH | `/admin/seller-applications/:id/review` | `seller_verification:review` | `{ status, reason, rejection_reason? }`; reason is required |
| GET | `/admin/analytics` | `analytics:read` | 30-day series |
| GET | `/admin/financials` | `finance:read` | Gross, refunds, net, payments, recent ledger |
| GET | `/admin/commissions` | `finance:read` | Rules and ledger entries as one list, each row tagged `kind` |
| POST | `/admin/commissions/rules` | `finance:write` | `{ name, rate_bps, category?, seller_tier? }` |
| PATCH | `/admin/commissions/:id` | `finance:write` | `{ status }` on a ledger entry. `PAID` by anyone but `SUPER_ADMIN` is held for approval |
| GET | `/admin/support` | `support:read` | Priority first, then longest wait. Rows carry `assigned_to`, `assigned_name`, `waiting_since` |
| PATCH | `/admin/support/:id` | `support:write` | `{ status?, priority?, reply?, claim? }`. `claim: true` takes the ticket (409 `TICKET_ALREADY_CLAIMED` if another agent owns it; a lead may take over), `false` releases it |
| GET | `/admin/moderation` | `content:moderate` | |
| PATCH | `/admin/moderation/:id` | `content:moderate` | `{ status, resolution? }`. `APPROVED` upholds the report and takes the target down (content removed, comment hidden, product archived); `REJECTED` dismisses it. Both need a `resolution` of 10+ characters. A decided case answers 409 `CASE_ALREADY_DECIDED` |
| GET | `/admin/reports` | `support:read` | |
| PATCH | `/admin/reports/:id` | `support:write` | `{ status }` |
| GET | `/admin/audit-logs` | `audit:read` | Filters: `status` (severity), `category`, `actor_id`, `target_id`, `from`, `to`, `q`. Rows carry `chain_seq` and `row_hash` |
| GET | `/admin/audit-logs/verify` | `audit:read` | Walks the hash chain: `{ intact, lines, pruned, altered_at, broken_at, unexplained_removal_at, head_seq, head_hash }`. Record `head_hash` outside the database to prove later the chain was not rewritten |
| GET | `/admin/audit-logs/export` | `audit:read` | CSV (UTF-8 with BOM), same filters, up to 10,000 lines with hashes. The export itself is audited |
| GET | `/admin/system-settings` | `authorization:manage` | A sensitive setting lists with `value: null` |
| POST | `/admin/system-settings` | `authorization:manage` | `{ key, value, sensitive? }`. A sensitive value written by anyone but `SUPER_ADMIN` is held for approval |
| GET | `/admin/system-settings/:key/history` | `authorization:manage` | Every value the setting has held, newest first (50); a sensitive version lists with `value: null` |
| POST | `/admin/system-settings/:key/rollback` | `authorization:manage` | `{ version_id }`. Writes that version's stored value back as a new version (`restored_from`). A sensitive rollback by anyone but `SUPER_ADMIN` is held for approval |
| GET | `/admin/approvals` | `audit:read` | Changes held for a second person. `status` filter; `pending` count beside the page. The payload is never returned |
| POST | `/admin/approvals/:id/approve` | `audit:read` | Carries the change out as the approver, who must hold the permission the change demands and must not be its author. `{ note? }` |
| POST | `/admin/approvals/:id/reject` | `audit:read` | Refuses it; its author withdraws it with the same call. `{ note? }` |

### The audit trail

Every write above records an `AuditLog` row in category `admin` naming the
actor, the subject, and what changed from what to what. The entries that an
incident review looks for — suspending an account, granting a privileged role,
deciding a moderation case, marking commission paid, changing a system setting
— are filed at `WARNING`. A sensitive setting's value is deliberately absent
from its audit entry: the log is read by more people than the setting is.

## Error format

```json
{
  "message": "Human-readable error",
  "error": "Optional code"
}
```

HTTP status: `401` unauthorized, `422` validation, `404` not found, `5xx` server.

## Suggested Node.js layout

```
src/
  modules/
    auth/
    users/
    posts/
    stories/
    products/
    orders/
    favorites/
    chats/
    addresses/
    admin/
  middleware/
    auth.middleware.ts
    error.middleware.ts
  app.ts
```

Use JWT access + refresh tokens; store refresh tokens securely; validate payloads with Zod or class-validator.

---

## Implemented server

A full reference implementation lives in [`backend/`](../backend/README.md).

```bash
cd backend && docker compose up -d && npm install && npm run db:push && npm run db:seed && npm run dev
```

Demo login: `sara@reem.shop` / `Password123!`
