-- A suspension with an end.
--
-- Every suspension used to be indefinite: «أسبوع للتهدئة» meant an operator
-- remembering to come back in a week. `disabled_until` is when it lifts on its
-- own; the admin scheduler clears `disabled_at` once it has passed.
ALTER TABLE "users" ADD COLUMN "disabled_until" TIMESTAMP(3);

-- Only suspended accounts carry an end, and the sweep reads exactly those.
CREATE INDEX "users_disabled_until_idx" ON "users"("disabled_until")
    WHERE "disabled_until" IS NOT NULL;
