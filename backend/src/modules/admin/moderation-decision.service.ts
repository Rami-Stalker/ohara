import {
  BadRequestException,
  ConflictException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { ModerationStatus, ProductStatus } from '@prisma/client';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { ContentModerationService } from '../commerce-content/moderation/content-moderation.service';
import { NotificationsService } from '../notifications/notifications.service';
import { AdminService } from './admin.service';
import { UpdateModerationCaseDto } from './dto/admin.dto';

/** What a decision did to the thing the case is about. */
export type ModerationEnforcement =
  | 'content_removed'
  | 'comment_removed'
  | 'product_archived'
  | 'reports_dismissed'
  | 'target_already_gone'
  | 'none';

/** A reason the author will read has to say something. */
const MIN_RESOLUTION = 10;

const DECIDED: ModerationStatus[] = [
  ModerationStatus.APPROVED,
  ModerationStatus.REJECTED,
];

/**
 * A moderation decision that does what it says.
 *
 * The queue at `/admin/moderation` used to change a case's status and nothing
 * else: a moderator marked a report «مقبول», the case left the queue, and the
 * post it was about stayed exactly where it was. The takedown lived on a
 * different screen with a different endpoint, so the two could — and did —
 * disagree: a closed case over live content, with an audit entry saying the
 * matter was handled.
 *
 * The vocabulary is the one `ContentModerationService` already writes:
 * `APPROVED` upholds the report (the target comes down), `REJECTED` dismisses
 * it (the target stays). `ESCALATED` and `OPEN` move the case and touch
 * nothing. Enforcement goes through the services that own each target, so a
 * takedown from here is the same takedown — same action row, same audit
 * entry, same notice to the author — as one from the content desk.
 */
@Injectable()
export class ModerationDecisionService {
  private readonly logger = new Logger(ModerationDecisionService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly admin: AdminService,
    private readonly content: ContentModerationService,
    private readonly notifications: NotificationsService,
  ) {}

  async decide(user: AuthUser, id: string, dto: UpdateModerationCaseDto) {
    const before = await this.prisma.moderationCase.findUnique({
      where: { id },
      select: { status: true, targetType: true, targetId: true },
    });
    if (!before) throw new NotFoundException('Moderation case not found');

    // A decided case is closed. Flipping it would either leave removed
    // content under a "dismissed" case or re-run a takedown; undoing a
    // takedown is `reinstate`, on the content desk, with its own reason.
    if (DECIDED.includes(before.status) && dto.status !== before.status) {
      throw new ConflictException({
        code: 'CASE_ALREADY_DECIDED',
        message: 'This case has already been decided',
      });
    }

    const resolution = dto.resolution?.trim() ?? '';
    const deciding = DECIDED.includes(dto.status);
    if (deciding && resolution.length < MIN_RESOLUTION) {
      throw new BadRequestException({
        code: 'RESOLUTION_REQUIRED',
        message: `Give a reason of at least ${MIN_RESOLUTION} characters`,
      });
    }

    let enforcement: ModerationEnforcement = 'none';
    if (deciding && !DECIDED.includes(before.status)) {
      enforcement =
        dto.status === ModerationStatus.APPROVED
          ? await this.uphold(user, before.targetType, before.targetId, resolution)
          : await this.dismiss(user, before.targetType, before.targetId, resolution);
    }

    // Last, and always: the owning services close only the OPEN cases about a
    // target, and this one may have been ESCALATED.
    return this.admin.updateModeration(
      user.id,
      id,
      { status: dto.status, resolution: resolution || undefined },
      enforcement,
    );
  }

  /** The report was right: the target comes down. */
  private async uphold(
    user: AuthUser,
    targetType: string,
    targetId: string,
    reason: string,
  ): Promise<ModerationEnforcement> {
    switch (targetType) {
      case 'commerce_content':
        return this.tolerateGone(async () => {
          await this.content.remove(user, targetId, reason);
          return 'content_removed';
        });
      case 'commerce_content_comment':
        return this.tolerateGone(async () => {
          const result = await this.content.removeComment(user, targetId, reason);
          return result.already ? 'target_already_gone' : 'comment_removed';
        });
      case 'product':
        return this.archiveProduct(user, targetId, reason);
      default:
        return 'none';
    }
  }

  /** The report was wrong: the target stays, and its other reports close. */
  private async dismiss(
    user: AuthUser,
    targetType: string,
    targetId: string,
    note: string,
  ): Promise<ModerationEnforcement> {
    if (targetType === 'commerce_content') {
      return this.tolerateGone(async () => {
        await this.content.dismissReports(user, targetId, note);
        return 'reports_dismissed';
      });
    }
    // Twenty reports of one product are one question; answer them together.
    await this.prisma.moderationCase.updateMany({
      where: { targetType, targetId, status: ModerationStatus.OPEN },
      data: {
        status: ModerationStatus.REJECTED,
        resolution: note,
        assignedTo: user.id,
      },
    });
    return 'reports_dismissed';
  }

  private async archiveProduct(
    user: AuthUser,
    productId: string,
    reason: string,
  ): Promise<ModerationEnforcement> {
    const product = await this.prisma.product.findUnique({
      where: { id: productId },
      select: { status: true, title: true, createdBySellerId: true },
    });
    if (!product || product.status === ProductStatus.ARCHIVED) {
      await this.closeSiblings(user, 'product', productId, reason);
      return 'target_already_gone';
    }

    // Through the console's own product write, so the audit entry is the one
    // an archive from the catalogue screen would have left.
    await this.admin.updateProduct(user.id, productId, {
      status: ProductStatus.ARCHIVED,
      reason: `moderation: ${reason}`,
    });
    await this.closeSiblings(user, 'product', productId, reason);

    // No silent removal: whoever listed it is told, with the reason.
    if (product.createdBySellerId) {
      try {
        await this.notifications.notifyAccount({
          userId: product.createdBySellerId,
          title: 'تم إيقاف عرض منتج',
          body: `«${product.title}» أُوقف بقرار من فريق الإشراف: ${reason}`,
          data: { product_id: productId, kind: 'product_moderated' },
        });
      } catch (error) {
        this.logger.warn(
          `Product moderation notice failed: ${(error as Error).message}`,
        );
      }
    }
    return 'product_archived';
  }

  private closeSiblings(
    user: AuthUser,
    targetType: string,
    targetId: string,
    resolution: string,
  ) {
    return this.prisma.moderationCase.updateMany({
      where: { targetType, targetId, status: ModerationStatus.OPEN },
      data: {
        status: ModerationStatus.APPROVED,
        resolution,
        assignedTo: user.id,
      },
    });
  }

  /**
   * The target may have left on its own — deleted by its author, or taken
   * down from the content desk a minute ago. That is not a reason to refuse
   * the decision: the case still needs closing, and it closes as "already
   * gone" rather than claiming a removal that did not happen here.
   */
  private async tolerateGone(
    act: () => Promise<ModerationEnforcement>,
  ): Promise<ModerationEnforcement> {
    try {
      return await act();
    } catch (error) {
      if (error instanceof NotFoundException) return 'target_already_gone';
      if (error instanceof BadRequestException) {
        const message = String(error.message);
        if (
          message.includes('ALREADY_REMOVED') ||
          message.includes('ALREADY_DELETED_BY_AUTHOR')
        ) {
          return 'target_already_gone';
        }
      }
      throw error;
    }
  }
}
