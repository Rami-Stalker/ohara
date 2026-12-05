-- Staff accounts sign in from one phone: the device key the first full staff
-- sign-in proved. Cleared only by scripts/staff-access.mjs unbind.
ALTER TABLE "users" ADD COLUMN "staff_device_key_id" UUID;
