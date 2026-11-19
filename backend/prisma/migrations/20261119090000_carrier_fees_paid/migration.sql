-- Paying a carrier the delivery fees accrued against it (COURIER_PAYABLE).
-- Until now the payable only ever grew: there was no entry type to discharge it.
ALTER TYPE "JournalEntryType" ADD VALUE 'CARRIER_FEES_PAID';
