-- «الرد التلقائي»: a boutique's away message, sent once per conversation
-- while she is not connected.
CREATE TABLE "seller_auto_replies" (
    "seller_id" UUID NOT NULL,
    "enabled" BOOLEAN NOT NULL DEFAULT false,
    "message" TEXT NOT NULL,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "seller_auto_replies_pkey" PRIMARY KEY ("seller_id")
);

ALTER TABLE "seller_auto_replies" ADD CONSTRAINT "seller_auto_replies_seller_id_fkey" FOREIGN KEY ("seller_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- The responsiveness median joins a seller's messages per chat; an automatic
-- answer must not count as her reply. Nothing to index: the filter reads
-- metadata on rows the join already fetched.
