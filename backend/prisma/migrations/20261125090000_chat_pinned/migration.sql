-- «تثبيت المحادثة»: held at the top of her inbox until she unpins it.
ALTER TABLE "chat_participants" ADD COLUMN "pinned_at" TIMESTAMP(3);
