import {
  BadRequestException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  AuditSeverity,
  PaymentStatus,
  SellerOrderStatus,
  ShipmentStatus,
} from '@prisma/client';
import { canTransition } from '../../common/money/order-status';
import { OrderEventCopy } from '../../common/orders/order-event-copy';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { CustomerRefundsService } from '../finance/customer-refunds.service';
import { NotificationsService } from '../notifications/notifications.service';
import { SellerOrderWorkflowService } from '../orders/workflow/seller-order-workflow.service';
import { AdminCancelOrderDto } from './dto/admin.dto';

/** The parcel endings a refund may still be owed on. */
const REFUND_OWED: readonly SellerOrderStatus[] = [
  SellerOrderStatus.CANCELLED_BY_CUSTOMER,
  SellerOrderStatus.CANCELLED_BY_SELLER,
  SellerOrderStatus.REJECTED_ON_DELIVERY,
  SellerOrderStatus.REFUND_PENDING,
];

/** A shipment nobody has picked up yet, so cancelling it strands nothing. */
const UNCOLLECTED: readonly ShipmentStatus[] = [
  ShipmentStatus.CREATED,
  ShipmentStatus.ASSIGNED,
];

/**
 * Support stepping into an order (Q70 «التدخل بالطلبات»).
 *
 * The orders screen was read-only: an operator on the phone with a customer
 * whose parcel would never ship could see the order and do nothing about it
 * except ask the seller to. These are the two things she needs, done the
 * way the rest of the platform already does them:
 *
 *  - **Cancel** walks every parcel that can still be called off through the
 *    workflow — the transition table decides which, with `ADMIN` as the actor
 *    — returns the stock, takes an uncollected shipment off the courier's
 *    round, and refunds what was paid. The same steps, in the same order, as
 *    a cancellation by the customer or the seller; only who is named differs.
 *  - **Refund** finishes refunds that are owed and stuck. Cancelling queues a
 *    refund outside its transaction so a busy ledger cannot refuse the
 *    cancellation; when that refund fails the hourly sweep retries it. This
 *    is the same retry, now, for the customer who is waiting on the phone.
 *
 * Neither moves money by hand. Both go through `CustomerRefundsService`,
 * which is idempotent on its ledger reference — pressing twice pays once.
 */
@Injectable()
export class OrderInterventionService {
  private readonly logger = new Logger(OrderInterventionService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly workflow: SellerOrderWorkflowService,
    private readonly refunds: CustomerRefundsService,
    private readonly audit: AuditService,
    private readonly notifications: NotificationsService,
  ) {}

  async cancel(actorId: string, orderId: string, dto: AdminCancelOrderDto) {
    const reason = dto.reason.trim();
    if (reason.length < 10) {
      throw new BadRequestException({
        code: 'CANCELLATION_REASON_REQUIRED',
        message: 'Give a reason of at least 10 characters',
      });
    }
    const target =
      dto.on_behalf === 'seller'
        ? SellerOrderStatus.CANCELLED_BY_SELLER
        : SellerOrderStatus.CANCELLED_BY_CUSTOMER;

    const order = await this.load(orderId);
    const cancellable = order.sellerOrders.filter((parcel) =>
      canTransition(parcel.status, target, 'ADMIN'),
    );
    if (cancellable.length === 0) {
      throw new BadRequestException({
        code: 'NOTHING_CANCELLABLE',
        message:
          'No parcel in this order can be cancelled any more — it has shipped, arrived, or already ended',
      });
    }
    const wasPaid = order.payment?.status === PaymentStatus.PAID;

    const cancelled: string[] = [];
    for (const parcel of cancellable) {
      try {
        await this.prisma.$transaction(async (tx) => {
          await this.workflow.move(
            tx,
            parcel.id,
            target,
            { id: actorId, role: 'ADMIN' },
            {
              title: OrderEventCopy.cancelledBySupport,
              description: reason,
              data: { cancellationReason: reason },
            },
          );
          await this.workflow.restock(tx, parcel.id);
          if (parcel.shipment && UNCOLLECTED.includes(parcel.shipment.status)) {
            await tx.shipment.update({
              where: { id: parcel.shipment.id },
              data: { status: ShipmentStatus.CANCELLED },
            });
            await tx.shipmentEvent.create({
              data: {
                shipmentId: parcel.shipment.id,
                status: ShipmentStatus.CANCELLED,
                note: reason,
                actorId,
              },
            });
          }
        });
        cancelled.push(parcel.id);
      } catch (error) {
        // The parcel moved between the read and the write — a courier
        // collected it a second ago. The others still go; this one is
        // reported rather than failing the whole request.
        this.logger.warn(
          `Could not cancel ${parcel.number}: ${(error as Error).message}`,
        );
      }
    }
    if (cancelled.length === 0) {
      throw new BadRequestException({
        code: 'NOTHING_CANCELLABLE',
        message: 'The order changed while it was being cancelled — reload it',
      });
    }

    const refundFailures = wasPaid
      ? await this.refundEach(cancelled, actorId)
      : [];

    await this.audit.record({
      actorId,
      action: 'order_cancelled_by_support',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.WARNING,
      metadata: {
        order_id: order.id,
        order_number: order.number,
        on_behalf: dto.on_behalf,
        reason,
        parcels: cancelled,
        refund_failed: refundFailures,
      },
    });

    // The customer hears from the workflow's own announcement. The boutique
    // hears from nobody unless told: her parcel left her queue without her.
    for (const parcel of cancellable.filter((p) => cancelled.includes(p.id))) {
      await this.tell(parcel.sellerId, {
        title: 'أُلغي طلب من فريق الدعم',
        body: `${parcel.number}: ${reason}`,
        data: { seller_order_id: parcel.id, kind: 'seller_order_cancelled' },
      });
    }

    return this.summary(order.id, {
      cancelled: cancelled.length,
      skipped: cancellable.length - cancelled.length,
      refund_failed: refundFailures.length,
    });
  }

  async refund(actorId: string, orderId: string) {
    const order = await this.load(orderId);
    const owed = order.sellerOrders.filter((parcel) =>
      REFUND_OWED.includes(parcel.status),
    );
    if (owed.length === 0) {
      throw new BadRequestException({
        code: 'NO_REFUND_OWED',
        message: 'No parcel in this order is waiting on a refund',
      });
    }
    if (order.payment?.status !== PaymentStatus.PAID) {
      throw new BadRequestException({
        code: 'NOTHING_PAID',
        message: 'This order was never paid, so there is nothing to refund',
      });
    }

    const failures = await this.refundEach(
      owed.map((parcel) => parcel.id),
      actorId,
    );
    await this.audit.record({
      actorId,
      action: 'order_refund_retried',
      category: 'admin',
      outcome: failures.length === 0 ? 'success' : 'failure',
      severity: AuditSeverity.WARNING,
      metadata: {
        order_id: order.id,
        order_number: order.number,
        parcels: owed.map((parcel) => parcel.id),
        refund_failed: failures,
      },
    });
    if (failures.length === owed.length) {
      throw new BadRequestException({
        code: 'REFUND_FAILED',
        message:
          'The refund could not be completed — the hourly sweep will keep trying',
      });
    }
    return this.summary(order.id, {
      refunded: owed.length - failures.length,
      refund_failed: failures.length,
    });
  }

  // ── Internals ─────────────────────────────────────────────────────────

  private async load(orderId: string) {
    const order = await this.prisma.order.findUnique({
      where: { id: orderId },
      select: {
        id: true,
        number: true,
        payment: { select: { status: true } },
        sellerOrders: {
          select: {
            id: true,
            number: true,
            status: true,
            sellerId: true,
            shipment: { select: { id: true, status: true } },
          },
        },
      },
    });
    if (!order) throw new NotFoundException('Order not found');
    return order;
  }

  /** Each parcel on its own: one ledger refusal must not strand the rest. */
  private async refundEach(parcelIds: string[], actorId: string) {
    const failed: string[] = [];
    for (const id of parcelIds) {
      try {
        await this.refunds.refundUndeliveredParcel(id, actorId);
      } catch (error) {
        failed.push(id);
        this.logger.error(
          `Refund of ${id} failed — the sweep will retry: ${(error as Error).message}`,
        );
      }
    }
    return failed;
  }

  private async tell(
    userId: string,
    notice: { title: string; body: string; data: Record<string, string> },
  ) {
    try {
      await this.notifications.notifyAccount({ userId, ...notice });
    } catch (error) {
      this.logger.warn(`Seller notice failed: ${(error as Error).message}`);
    }
  }

  private async summary<O extends Record<string, number>>(
    orderId: string,
    outcome: O,
  ) {
    const order = await this.prisma.order.findUniqueOrThrow({
      where: { id: orderId },
      select: {
        id: true,
        number: true,
        status: true,
        sellerOrders: { select: { id: true, number: true, status: true } },
      },
    });
    return {
      id: order.id,
      number: order.number,
      status: order.status.toLowerCase(),
      seller_orders: order.sellerOrders.map((parcel) => ({
        id: parcel.id,
        number: parcel.number,
        status: parcel.status.toLowerCase(),
      })),
      ...outcome,
    };
  }
}
