-- Phone notifications on by default.
--
-- The phone's own permission is the real gate: no handset is registered
-- until the operating system has asked her and she said yes. This column is
-- only ever meant to say "she turned them off here". It defaulted to false,
-- so the first time she saved *any* notification setting — muting offers,
-- say — a row was created with push off, and every phone notification she
-- had agreed to was silently filtered out afterwards.
ALTER TABLE "notification_preferences" ALTER COLUMN "push" SET DEFAULT true;

-- No build before this release carried a Firebase project, so no handset
-- could ever register and no stored "off" was a choice made against a
-- working switch. Reset them; she can still turn it off in settings.
UPDATE "notification_preferences" SET "push" = true WHERE "push" = false;
