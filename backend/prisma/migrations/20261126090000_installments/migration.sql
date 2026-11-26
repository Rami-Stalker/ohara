-- «قسّطيها»: down payment at checkout, the rest in interest-free instalments.
-- See the InstallmentPlan model for how the advance is booked.
-- CreateEnum
CREATE TYPE "InstallmentPlanStatus" AS ENUM ('AWAITING_DOWN_PAYMENT', 'ACTIVE', 'COMPLETED', 'DEFAULTED', 'CANCELLED');

-- CreateEnum
CREATE TYPE "InstallmentStatus" AS ENUM ('DUE', 'SUBMITTED', 'PAID', 'WAIVED');

-- AlterEnum


ALTER TYPE "JournalEntryType" ADD VALUE 'INSTALLMENT_FINANCED';
ALTER TYPE "JournalEntryType" ADD VALUE 'INSTALLMENT_COLLECTED';

-- AlterEnum
ALTER TYPE "LedgerAccountCode" ADD VALUE 'CUSTOMER_INSTALLMENT_RECEIVABLE';

-- CreateTable
CREATE TABLE "installment_plans" (
    "id" UUID NOT NULL,
    "order_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "status" "InstallmentPlanStatus" NOT NULL DEFAULT 'AWAITING_DOWN_PAYMENT',
    "currency" "Currency" NOT NULL,
    "total_amount" DECIMAL(18,4) NOT NULL,
    "down_payment_amount" DECIMAL(18,4) NOT NULL,
    "financed_amount" DECIMAL(18,4) NOT NULL,
    "installment_count" INTEGER NOT NULL,
    "interval_days" INTEGER NOT NULL,
    "activated_at" TIMESTAMP(3),
    "completed_at" TIMESTAMP(3),
    "defaulted_at" TIMESTAMP(3),
    "cancelled_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "installment_plans_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "installments" (
    "id" UUID NOT NULL,
    "plan_id" UUID NOT NULL,
    "sequence" INTEGER NOT NULL,
    "amount" DECIMAL(18,4) NOT NULL,
    "due_at" TIMESTAMP(3),
    "status" "InstallmentStatus" NOT NULL DEFAULT 'DUE',
    "method" "PaymentMethodType",
    "reference" TEXT,
    "submitted_at" TIMESTAMP(3),
    "rejection_reason" TEXT,
    "paid_at" TIMESTAMP(3),
    "reviewed_by_id" UUID,
    "last_reminder_day" INTEGER,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "installments_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "installment_plans_order_id_key" ON "installment_plans"("order_id");

-- CreateIndex
CREATE INDEX "installment_plans_user_id_status_idx" ON "installment_plans"("user_id", "status");

-- CreateIndex
CREATE INDEX "installment_plans_status_idx" ON "installment_plans"("status");

-- CreateIndex
CREATE INDEX "installments_status_due_at_idx" ON "installments"("status", "due_at");

-- CreateIndex
CREATE UNIQUE INDEX "installments_plan_id_sequence_key" ON "installments"("plan_id", "sequence");

-- CreateIndex
CREATE UNIQUE INDEX "installments_method_reference_key" ON "installments"("method", "reference");

-- AddForeignKey
ALTER TABLE "installment_plans" ADD CONSTRAINT "installment_plans_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "orders"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "installment_plans" ADD CONSTRAINT "installment_plans_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "installments" ADD CONSTRAINT "installments_plan_id_fkey" FOREIGN KEY ("plan_id") REFERENCES "installment_plans"("id") ON DELETE CASCADE ON UPDATE CASCADE;

