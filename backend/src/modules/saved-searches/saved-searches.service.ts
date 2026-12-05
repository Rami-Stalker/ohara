import {
  BadRequestException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  Prisma,
  SavedSearch,
} from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { ProductSearchDto } from '../search/dto/search-query.dto';
import { SearchService } from '../search/search.service';

/** A list worth keeping, not a second search history. */
export const MAX_SAVED_SEARCHES = 20;

/** One digest per search per day at most — a nudge, never a stream. */
export const DIGEST_EVERY_HOURS = 20;

/** The filters a saved search keeps, in the search endpoint's own names. */
export interface SavedSearchFilters {
  category?: string;
  min_price?: number;
  max_price?: number;
  rating?: number;
}

/**
 * «بحث محفوظ» — a search she wants to come back to, and to hear about.
 *
 * Stored as the search endpoint's own parameters, so opening one replays
 * exactly what she saved, and the digest asks `SearchService` the same
 * question the search screen does — phrase matching, filters and the early
 * access gate included.
 *
 * The digest is one notification per saved search per day, counting what was
 * listed (or relisted) since the last one: «٣ قطع جديدة لـ "فستان سهرة أسود"».
 */
@Injectable()
export class SavedSearchesService {
  private readonly logger = new Logger(SavedSearchesService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly search: SearchService,
    private readonly notifications: NotificationsService,
  ) {}

  async list(userId: string) {
    const rows = await this.prisma.savedSearch.findMany({
      where: { userId },
      orderBy: { createdAt: 'desc' },
      take: MAX_SAVED_SEARCHES,
    });
    // The badge: what is new since she last opened each one.
    const counts = await Promise.all(
      rows.map((row) =>
        this.search
          .newMatchesSince(this.dtoOf(row), row.lastOpenedAt, userId, 0)
          .then((result) => result.total)
          .catch(() => 0),
      ),
    );
    return rows.map((row, index) => this.serialize(row, counts[index]));
  }

  async create(
    userId: string,
    input: { q?: string; filters?: SavedSearchFilters; name?: string; notify?: boolean },
  ) {
    const query = input.q?.trim() ?? '';
    const filters = this.clean(input.filters);
    if (!query && Object.keys(filters).length === 0) {
      throw new BadRequestException('Save a search with words or filters');
    }
    const existing = await this.prisma.savedSearch.findFirst({
      where: { userId, query, filters: { equals: filters as Prisma.InputJsonValue } },
    });
    if (existing) return this.serialize(existing, 0);
    const count = await this.prisma.savedSearch.count({ where: { userId } });
    if (count >= MAX_SAVED_SEARCHES) {
      throw new BadRequestException({
        code: 'TOO_MANY_SAVED_SEARCHES',
        message: `عندكِ ${MAX_SAVED_SEARCHES} بحث محفوظ — احذفي واحد لتحفظي غيره.`,
      });
    }
    const row = await this.prisma.savedSearch.create({
      data: {
        userId,
        query,
        filters: filters as Prisma.InputJsonValue,
        name: input.name?.trim() || query || null,
        notify: input.notify ?? true,
      },
    });
    return this.serialize(row, 0);
  }

  async update(userId: string, id: string, input: { name?: string; notify?: boolean }) {
    const row = await this.owned(userId, id);
    const updated = await this.prisma.savedSearch.update({
      where: { id: row.id },
      data: {
        ...(input.name !== undefined ? { name: input.name.trim() || row.query || null } : {}),
        ...(input.notify !== undefined ? { notify: input.notify } : {}),
      },
    });
    return this.serialize(updated, 0);
  }

  /** She opened it: what was new is now seen. */
  async opened(userId: string, id: string) {
    const row = await this.owned(userId, id);
    await this.prisma.savedSearch.update({
      where: { id: row.id },
      data: { lastOpenedAt: new Date() },
    });
    return { id, new_count: 0 };
  }

  async remove(userId: string, id: string) {
    await this.prisma.savedSearch.deleteMany({ where: { id, userId } });
    return { id, removed: true };
  }

  /**
   * The daily digest. Each search is claimed by moving `lastNotifiedAt`
   * before anything is sent, so overlapping passes never ring twice.
   */
  async sendDigests(now = new Date()): Promise<number> {
    const cutoff = new Date(now.getTime() - DIGEST_EVERY_HOURS * 3_600_000);
    const due = await this.prisma.savedSearch.findMany({
      where: { notify: true, lastNotifiedAt: { lt: cutoff } },
      orderBy: { lastNotifiedAt: 'asc' },
      take: 500,
    });
    let sent = 0;
    for (const row of due) {
      const claimed = await this.prisma.savedSearch.updateMany({
        where: { id: row.id, lastNotifiedAt: row.lastNotifiedAt },
        data: { lastNotifiedAt: now },
      });
      if (claimed.count === 0) continue;
      let found: { total: number; titles: string[] };
      try {
        found = await this.search.newMatchesSince(
          this.dtoOf(row),
          row.lastNotifiedAt,
          row.userId,
        );
      } catch (error) {
        this.logger.warn(`Saved search ${row.id} failed: ${(error as Error).message}`);
        continue;
      }
      if (found.total === 0) continue;
      const label = row.name || row.query || 'بحثكِ المحفوظ';
      try {
        await this.notifications.dispatch(row.userId, {
          user_ids: [row.userId],
          channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
          type: NotificationType.promo,
          title:
            found.total === 1
              ? `قطعة جديدة لـ «${label}»`
              : `${found.total} قطع جديدة لـ «${label}»`,
          body: found.titles.join('، '),
          payload: {
            saved_search_id: row.id,
            deepLink: `reem://saved-searches/${row.id}`,
          },
          // She asked for this one, but it is still a nudge to shop: it
          // respects quiet hours and her marketing opt-out.
          category: NotificationCategory.MARKETING,
        });
        sent += 1;
      } catch (error) {
        this.logger.warn(`Saved search digest failed: ${(error as Error).message}`);
      }
    }
    return sent;
  }

  dtoOf(row: Pick<SavedSearch, 'query' | 'filters'>): ProductSearchDto {
    const filters = (row.filters ?? {}) as SavedSearchFilters;
    return Object.assign(new ProductSearchDto(), {
      q: row.query || undefined,
      category: filters.category,
      min_price: filters.min_price,
      max_price: filters.max_price,
      rating: filters.rating,
    });
  }

  private clean(filters?: SavedSearchFilters): SavedSearchFilters {
    const out: SavedSearchFilters = {};
    if (!filters) return out;
    if (filters.category?.trim()) out.category = filters.category.trim().toLowerCase();
    if (Number.isFinite(filters.min_price) && filters.min_price! >= 0) out.min_price = filters.min_price;
    if (Number.isFinite(filters.max_price) && filters.max_price! > 0) out.max_price = filters.max_price;
    if (Number.isFinite(filters.rating) && filters.rating! > 0) out.rating = filters.rating;
    return out;
  }

  private async owned(userId: string, id: string) {
    const row = await this.prisma.savedSearch.findFirst({ where: { id, userId } });
    if (!row) throw new NotFoundException('Saved search not found');
    return row;
  }

  private serialize(row: SavedSearch, newCount: number) {
    return {
      id: row.id,
      name: row.name ?? row.query,
      q: row.query,
      filters: row.filters ?? {},
      notify: row.notify,
      new_count: newCount,
      created_at: row.createdAt.toISOString(),
    };
  }
}
