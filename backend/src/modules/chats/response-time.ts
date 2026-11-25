import { Prisma } from '@prisma/client';
import { utcTimestamp } from '../../common/sql/utc-timestamp';

/**
 * How long a buyer waits for a boutique's first reply, as the median over
 * conversations a buyer opened since [since] — one measurement per
 * conversation, unanswered ones left out (see `SellerHealthService`).
 *
 * An automatic answer («الرد التلقائي», `metadata.auto_reply`) is not her
 * reply: counting it would let a shop buy a "replies in a minute" badge by
 * switching the away message on.
 */
export function firstReplyMedianSql(sellerId: string, since: Date) {
  return Prisma.sql`
    WITH first_reply AS (
      SELECT
        c.id AS chat_id,
        min(buyer.created_at) AS asked_at,
        min(seller.created_at) FILTER (
          WHERE seller.created_at > (
            SELECT min(b2.created_at)
            FROM messages b2
            WHERE b2.chat_id = c.id AND b2.sender_id = c.buyer_id
          )
          AND COALESCE(seller.metadata->>'auto_reply', 'false') <> 'true'
        ) AS answered_at
      FROM chats c
      JOIN messages buyer
        ON buyer.chat_id = c.id AND buyer.sender_id = c.buyer_id
      LEFT JOIN messages seller
        ON seller.chat_id = c.id AND seller.sender_id = c.seller_id
      WHERE c.seller_id = ${sellerId}::uuid
        AND c.buyer_id IS NOT NULL
        AND buyer.created_at >= ${utcTimestamp(since)}
      GROUP BY c.id
    )
    SELECT
      percentile_cont(0.5) WITHIN GROUP (
        ORDER BY EXTRACT(EPOCH FROM (answered_at - asked_at)) / 3600.0
      ) AS hours,
      count(*) AS sample
    FROM first_reply
    WHERE answered_at IS NOT NULL
  `;
}
