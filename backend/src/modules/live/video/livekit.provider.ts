import { Logger } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { LiveJoin, LiveVideoProvider } from './live-video.provider';

export interface LiveKitConfig {
  /** `wss://…` — what the app connects to. */
  url: string;
  apiKey: string;
  apiSecret: string;
  /** How long a join token stays valid. A viewer reconnecting needs a new one. */
  tokenTtlSeconds: number;
}

/**
 * LiveKit, through its documented token format and room API.
 *
 * A join token is a JWT signed HS256 with the API secret, issued by the API
 * key, whose `video` grant names the room and what the holder may do. Rooms
 * are created by the first join, so nothing is called to open one; closing
 * uses the RoomService `DeleteRoom` endpoint with a `roomAdmin` token.
 */
export class LiveKitProvider implements LiveVideoProvider {
  readonly name = 'livekit';
  private readonly logger = new Logger(LiveKitProvider.name);
  private readonly jwt = new JwtService();

  constructor(private readonly config: LiveKitConfig) {}

  get enabled(): boolean {
    return Boolean(this.config.url && this.config.apiKey && this.config.apiSecret);
  }

  join(input: {
    room: string;
    identity: string;
    displayName: string;
    canPublish: boolean;
  }): LiveJoin {
    const token = this.sign(input.identity, {
      room: input.room,
      roomJoin: true,
      canSubscribe: true,
      canPublish: input.canPublish,
      // Comments go through Ohara, where they are stored and moderated.
      canPublishData: false,
    }, input.displayName);
    return {
      provider: this.name,
      url: this.config.url,
      token,
      room: input.room,
      canPublish: input.canPublish,
    };
  }

  async closeRoom(room: string): Promise<void> {
    if (!this.enabled) return;
    const base = this.config.url.replace(/^wss:/, 'https:').replace(/^ws:/, 'http:');
    try {
      const response = await fetch(`${base.replace(/\/+$/, '')}/twirp/livekit.RoomService/DeleteRoom`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${this.sign('ohara-server', { room, roomAdmin: true })}`,
        },
        body: JSON.stringify({ room }),
      });
      if (!response.ok && response.status !== 404) {
        this.logger.warn(`LiveKit DeleteRoom returned ${response.status}`);
      }
    } catch (error) {
      this.logger.warn(`LiveKit DeleteRoom failed: ${(error as Error).message}`);
    }
  }

  /** Exposed for tests: the claims a token carries. */
  sign(identity: string, video: Record<string, unknown>, name?: string): string {
    return this.jwt.sign(
      { video, ...(name ? { name } : {}) },
      {
        secret: this.config.apiSecret,
        algorithm: 'HS256',
        issuer: this.config.apiKey,
        subject: identity,
        jwtid: identity,
        expiresIn: this.config.tokenTtlSeconds,
        notBefore: 0,
      },
    );
  }
}
