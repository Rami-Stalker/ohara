# «قسّطيها» — instalments

A customer pays a down payment at checkout and the rest in monthly
instalments. No interest, no fees, no late charges: the parts always add up to
the order total exactly.

International buy-now-pay-later providers (Tabby, Tamara, Klarna) do not
operate in Syria, so the platform carries the plan itself. The design keeps
that risk small and keeps the seller out of it entirely.

## The rules

| | Standard | Trusted |
| --- | --- | --- |
| Down payment | 40% | 25% |
| Largest order | 150 USD (converted at today's rate) | 400 USD |
| Instalments | 2, 3 or 4, every 30 days | same |

**Eligible** means: signed in, phone verified, account at least 14 days old,
at least 2 parcels delivered in the last year, fewer than 2 refused parcels,
no open dispute, no overdue instalment, no defaulted plan, fewer than 2 open
plans. **Trusted** adds: 6 or more delivered parcels, no refusals, and no
instalment ever paid late.

Orders under 20 USD are not split. The numbers live in
`backend/src/modules/installments/installment-plan.ts`, beside the unit tests
that pin them.

**The down payment is paid before anything ships** ("conditional delivery").
It is the order's ordinary `Payment`, so it can be the wallet, a bank transfer
or hawala — never cash at the door, which would arrive with the goods it was
meant to protect.

## How the money is booked

The order's `Payment` covers the down payment only. Every existing rail,
confirmation path and refund rule applies to it unchanged.

When it clears, `CheckoutService.confirm` calls `InstallmentsService.activate`
**in the same transaction**. Activation sets the due dates and posts the
advance:

```text
Dr CUSTOMER_INSTALLMENT_RECEIVABLE (her)          financed amount
Cr GATEWAY_RECEIVABLE or PLATFORM_CASH            financed amount
```

The credit goes to the account that settlement will later debit for that rail.
So the order settles exactly as if she had paid the whole total up front:
commission, escrow and the seller's payout are untouched, and **the seller never
waits on an instalment**.

Each instalment then discharges the receivable:

```text
wallet:    Dr CUSTOMER_WALLET (her)   Cr CUSTOMER_INSTALLMENT_RECEIVABLE (her)
transfer:  Dr PLATFORM_CASH           Cr CUSTOMER_INSTALLMENT_RECEIVABLE (her)
```

A transfer is only a claim (`SUBMITTED`) until finance matches it from the
admin queue, exactly as an order transfer is.

## When a sale comes undone

A cancellation, a return or a dispute award on an instalment order goes through
`InstallmentsService.divertRefund` before it is posted:

1. Whatever she has not paid yet is forgiven, taken from the last instalment
   backwards. Those instalments become `WAIVED`.
2. Only the remainder is credited to her wallet.

So she is never refunded money she has not paid. The refund entry credits her
receivable for the forgiven part and her wallet for the rest, in one balanced
entry.

## Reminders and default

`InstallmentsScheduler.sweep` runs hourly. It does three things:

- It reminds her 2 days before the due date, on the day, and 3 and 7 days
  late. Only the latest mark reached is sent, and each is claimed before it is
  sent.
- After 14 days late, it defaults the plan. A defaulted plan still accepts
  payments, but she cannot open a new one. Collection becomes a person's job
  (support), not an automated one.
- It closes plans whose order was cancelled before the down payment.

Every notice deep-links to `reem://installments/<plan id>`. That page has the
pay button for the next instalment due.

## The client

- **Product page:** «أو قسّطيها: X شهرياً بلا فوائد», shown only to a customer
  who would qualify for that price.
- **Checkout:** a «قسّطيها» card under the payment methods. Choosing a split
  hides cash at the door and shows the down payment and the monthly figure.
  The server re-derives the split from the final total.
- **Profile → «أقساطي»:** every plan, and a detail page with the schedule and a
  pay sheet (wallet, bank transfer or hawala with a receipt number).

## Deliberately absent

- **Interest, fees and late charges.**
- **Automatic debits:** she always pays an instalment herself.
- **Instalments on cash-on-delivery orders.**
- **Partial instalments:** each one is paid whole.
