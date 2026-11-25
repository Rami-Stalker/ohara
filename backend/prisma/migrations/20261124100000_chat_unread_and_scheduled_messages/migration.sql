-- «تعليم كغير مقروءة»: a per-participant flag the inbox counts as unread
-- until she opens the conversation again.
ALTER TABLE "chat_participants" ADD COLUMN "marked_unread_at" TIMESTAMP(3);

-- «جدولة الرسالة»: text written now, sent by the scheduler at send_at.
CREATE TABLE "scheduled_messages" (
    "id" UUID NOT NULL,
    "chat_id" UUID NOT NULL,
    "sender_id" UUID NOT NULL,
    "content" TEXT NOT NULL,
    "send_at" TIMESTAMP(3) NOT NULL,
    "sent_at" TIMESTAMP(3),
    "message_id" UUID,
    "failed_at" TIMESTAMP(3),
    "failure_reason" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "scheduled_messages_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "scheduled_messages_pending_idx" ON "scheduled_messages"("send_at");
CREATE INDEX "scheduled_messages_chat_id_sender_id_idx" ON "scheduled_messages"("chat_id", "sender_id");

ALTER TABLE "scheduled_messages" ADD CONSTRAINT "scheduled_messages_chat_id_fkey" FOREIGN KEY ("chat_id") REFERENCES "chats"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "scheduled_messages" ADD CONSTRAINT "scheduled_messages_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
