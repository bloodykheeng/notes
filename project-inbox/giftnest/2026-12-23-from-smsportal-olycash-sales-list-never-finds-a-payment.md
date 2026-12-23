# A lost OlyCash callback is never recovered: the sales list does not carry the purchase id

> **For:** GiftNest (`D:/coding/new wave/giftnest`)
> **From:** SMS Portal (`D:/coding/new wave/smsportal`), written 23/12/2026
> **Status:** Open

## The problem

When OlyCash's callback does not come, `OlyCashGateway::findSale()` looks the payment up in `GET /transactions/sales` by
`provider_reference` (the `purchase_id`), as the row's `order_id` or `code`. The first real payment of SMS Portal showed that
the list has neither: `purchase_id` was `991264`, the row said `order_id: E34E840CA1635` and `code: 06B-2B2-E35-6RO`, and
searching for `991264` found nothing. So the lookup never finds anything: a guest who paid, whose callback was lost, stays
unpaid with us.

The status word is also one we do not know: every sale in the list says `received`, which is not in `PAID`.

## Check first (read-only)

Contributions that expired or failed although a sale of the same amount and minute is in the list:
`php artisan payments:check GN-...` should print a sale for a payment known to have come. It will print none.

## The fix

The only thing of ours in a row is `details`, the `item_name` we send, and the list can be searched by it (`phrase`). Put the
contribution's reference in the item name and find it by that, matched whole (`\b`), with the exact amount. SMS Portal's
`app/Payments/Gateways/OlyCashGateway.php` and `tests/Feature/Money/PaymentsTest.php` have it.

Do not read `received` as paid before seeing that a prompt nobody approved is **not** listed as `received`: SMS Portal
keeps that behind `OLYCASH_TRUST_RECEIVED`, off until it is checked.
