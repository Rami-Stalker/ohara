import { Logger } from '@nestjs/common';
import { EventEmitter2 } from '@nestjs/event-emitter';
import { OrderStatus } from '@prisma/client';

import {
  AppEvent,
  OrderStatusChangedPayload,
} from '../../../common/events/app-events';

/**
 * The parent statuses the customer is told about from the parcel workflow.
 *
 * `PENDING_PAYMENT` and `CONFIRMED` are left out on purpose: checkout and the
 * payment rail already announce those at the moment they happen, and saying
 * them twice is how one order rings a phone twice.
 */
export const ANNOUNCED_ORDER_STATUSES: ReadonlySet<OrderStatus> = new Set([
  OrderStatus.PARTIALLY_SHIPPED,
  OrderStatus.SHIPPED,
  OrderStatus.PARTIALLY_DELIVERED,
  OrderStatus.DELIVERED,
  OrderStatus.PARTIALLY_CANCELLED,
  OrderStatus.CANCELLED,
]);

/** How long to wait, in turn, for the caller's transaction to commit. */
export const COMMIT_WAITS_MS: readonly number[] = [150, 500, 1500, 4000, 10000];

/** Reads the committed status — outside any transaction. */
export type CommittedStatusReader = (orderId: string) => Promise<OrderStatus | null>;

/**
 * Tells the rest of the platform that an order changed status — once its
 * transaction has committed.
 *
 * The workflow moves parcels inside a transaction the *caller* owns, and
 * Prisma offers no after-commit hook. Emitting inside it would announce
 * changes that may still roll back, and would hand listeners (the inbox, the
 * closet intake) an order they cannot yet see as delivered. So the event waits
 * until the committed row says what the transaction said; a rollback never
 * matches, and nothing is announced.
 *
 * If the order has already moved on by the time we look (shipped, then
 * delivered a moment later) only the newer status is announced — which is the
 * one worth showing anyway, and the push collapses per order regardless.
 */
export class OrderStatusAnnouncer {
  private readonly logger = new Logger(OrderStatusAnnouncer.name);

  constructor(
    private readonly events: Pick<EventEmitter2, 'emit'>,
    private readonly readCommitted: CommittedStatusReader,
    private readonly waits: readonly number[] = COMMIT_WAITS_MS,
    private readonly sleep: (ms: number) => Promise<void> = (ms) =>
      new Promise((resolve) => setTimeout(resolve, ms).unref?.()),
  ) {}

  /** Fire-and-forget: never delays or fails the move that caused it. */
  afterCommit(payload: OrderStatusChangedPayload & { status: OrderStatus }): void {
    void this.announce(payload).catch((error) =>
      this.logger.warn(
        `Order ${payload.orderId} status announcement failed: ${String(error)}`,
      ),
    );
  }

  /** Resolves true when the event was emitted. Exposed for tests. */
  async announce(
    payload: OrderStatusChangedPayload & { status: OrderStatus },
  ): Promise<boolean> {
    for (const wait of this.waits) {
      await this.sleep(wait);
      const committed = await this.readCommitted(payload.orderId);
      if (committed === payload.status) {
        this.events.emit(AppEvent.OrderStatusChanged, payload);
        return true;
      }
    }
    // Rolled back, or overtaken by a newer status that is announced itself.
    return false;
  }
}
