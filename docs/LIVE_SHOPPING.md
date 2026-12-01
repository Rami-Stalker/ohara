# «بث مباشر» — live shopping

A boutique shows her pieces live, pins one at a time, and can give viewers a
discount code that only works while she is on air. Shoppers watch, comment,
tap the pinned piece, and ask to be reminded of streams that have not started.

## Turning video on

Everything except the picture works without configuration: a boutique can
schedule a stream, pick its pieces and set a live-only discount, and shoppers
can browse and ask for reminders. Starting a stream needs a video provider.

LiveKit is the first provider (LiveKit Cloud or self-hosted). In `backend/.env`:

```
LIVE_VIDEO_PROVIDER=livekit
LIVEKIT_URL=wss://<your-project>.livekit.cloud
LIVEKIT_API_KEY=<api key>
LIVEKIT_API_SECRET=<api secret>
# optional, seconds a join token stays valid (default 4 h)
LIVEKIT_TOKEN_TTL_SECONDS=14400
```

If any of the three LiveKit values is missing, the backend falls back to the
disabled provider: `video_available` is `false` on every stream and
`POST /live/:id/start` answers `503 LIVE_NOT_CONFIGURED`. Nothing else breaks.

## How it fits together

| Piece | Where |
|---|---|
| Streams, products, comments, reminders | `backend/src/modules/live/live.service.ts` (tables `live_streams`, `live_stream_products`, `live_stream_comments`, `live_stream_reminders`) |
| Provider interface | `backend/src/modules/live/video/live-video.provider.ts` |
| LiveKit (token minting, room close) | `backend/src/modules/live/video/livekit.provider.ts` |
| Provider choice | `liveVideoProviderFactory` in `live.module.ts` |
| Forgotten / missed streams | `live.scheduler.ts`, every 10 minutes |
| App: feed, stream, studio | `lib/features/live/` |
| App: video | `lib/features/live/presentation/video/` — `livekit_video_session.dart` is the only file that imports `livekit_client` |

**The platform never relays video.** It mints short-lived join tokens: a
publishing token for the stream's owner, watch-only tokens for everyone else
(guests get a throwaway identity). Comments do not go over the video
provider's data channel (`canPublishData: false`); they go through Ohara, where
they are stored, filtered for phone numbers and links (the same rule as
product Q&A), and can be hidden by the boutique or a moderator.

**The live-only discount is an ordinary coupon.** Creating a stream with
`live_discount_percent` creates a dormant, seller-funded, shop-scoped coupon
(one use per customer). Starting the stream activates it; ending it — by the
boutique or by the sweep — deactivates it. Checkout needs no changes.

## Lifecycle

```
SCHEDULED ──start──▶ LIVE ──end / 6 h sweep──▶ ENDED
    │
    └──end, or 2 h past its time without starting──▶ CANCELLED
```

On the first start, everyone who asked for a reminder and the boutique's
followers get one notification (`reem://live/<id>`), in batches, marketing
category (quiet hours and opt-outs apply). Starting again is a reconnect and
notifies nobody.

## API

| Method | Path | Who |
|---|---|---|
| GET | `/live` | anyone — live now, then upcoming |
| GET | `/live/:id` | anyone |
| GET | `/live/mine` | seller |
| POST | `/live` | seller — `{title, offer_ids[1–20], scheduled_at?, live_discount_percent? 5–70}` |
| POST | `/live/:id/start` · `/end` · `/pin` | the stream's owner |
| POST | `/live/:id/watch` | anyone — watch-only join |
| GET/POST | `/live/:id/comments` | read: anyone (`?after=` cursor); write: signed in, while live |
| DELETE | `/live/:id/comments/:commentId` | the stream's owner |
| DELETE | `/live/admin/comments/:commentId` | moderators |
| POST | `/live/:id/remind` | signed in — toggles |

## Adding another provider

Implement `LiveVideoProvider` on the server and `LiveVideoSession` in the
app, and add one case to `liveVideoProviderFactory` and
`createLiveVideoSession`. The `provider` name in the join response is what the
app switches on.

## Device permissions

The camera and microphone are asked for only when a boutique taps
«ابدئي البث». Android declares `CAMERA` and `MODIFY_AUDIO_SETTINGS` for this;
iOS usage strings mention live streaming.
