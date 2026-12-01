import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { NotificationsModule } from '../notifications/notifications.module';
import { LiveController } from './live.controller';
import { LiveScheduler } from './live.scheduler';
import { LiveService } from './live.service';
import {
  DisabledLiveVideoProvider,
  LIVE_VIDEO_PROVIDER,
  LiveVideoProvider,
} from './video/live-video.provider';
import { LiveKitProvider } from './video/livekit.provider';

/**
 * Picks the video provider from `LIVE_VIDEO_PROVIDER`. Adding another
 * provider is one class implementing `LiveVideoProvider` and one case here.
 */
export function liveVideoProviderFactory(config: ConfigService): LiveVideoProvider {
  const live = config.get('live') as
    | { provider: string; url?: string; apiKey?: string; apiSecret?: string; tokenTtlSeconds: number }
    | undefined;
  if (live?.provider === 'livekit' && live.url && live.apiKey && live.apiSecret) {
    return new LiveKitProvider({
      url: live.url,
      apiKey: live.apiKey,
      apiSecret: live.apiSecret,
      tokenTtlSeconds: Number(live.tokenTtlSeconds) || 14_400,
    });
  }
  return new DisabledLiveVideoProvider();
}

/** «بث مباشر». */
@Module({
  imports: [NotificationsModule],
  controllers: [LiveController],
  providers: [
    LiveService,
    LiveScheduler,
    { provide: LIVE_VIDEO_PROVIDER, useFactory: liveVideoProviderFactory, inject: [ConfigService] },
  ],
})
export class LiveModule {}
