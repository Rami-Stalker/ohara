/**
 * The video half of «بث مباشر», behind one interface so the provider can be
 * swapped (LiveKit today; Agora, Mux or a self-hosted SFU tomorrow) without
 * touching streams, products, comments or the app's screens.
 *
 * The platform never relays video itself. It only mints short-lived join
 * credentials — a publishing one for the boutique, a watch-only one for a
 * viewer — and closes the room when the stream ends.
 */
export interface LiveJoin {
  /** Which provider the app should connect with, e.g. `livekit`. */
  readonly provider: string;
  /** Where the app connects, e.g. `wss://live.example.com`. */
  readonly url: string;
  readonly token: string;
  readonly room: string;
  readonly canPublish: boolean;
}

export interface LiveVideoProvider {
  readonly name: string;
  /** False when no credentials are configured: streams can be scheduled and
   *  stocked, but not started. */
  readonly enabled: boolean;
  join(input: {
    room: string;
    identity: string;
    displayName: string;
    canPublish: boolean;
  }): LiveJoin;
  /** Disconnects everyone and frees the room. Best-effort. */
  closeRoom(room: string): Promise<void>;
}

export const LIVE_VIDEO_PROVIDER = Symbol('LIVE_VIDEO_PROVIDER');

/** No provider configured. */
export class DisabledLiveVideoProvider implements LiveVideoProvider {
  readonly name = 'none';
  readonly enabled = false;

  join(): LiveJoin {
    throw new Error('Live video is not configured');
  }

  async closeRoom(): Promise<void> {}
}
