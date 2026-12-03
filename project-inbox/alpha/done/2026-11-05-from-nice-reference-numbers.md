# For the Alpha project: two problems in how reference numbers are issued

> **For:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`)
> **From:** NICE phase two (`D:\coding\new wave\nice phase two\nice-system-workspace`), written 05/11/2026
> **Status:** Resolved in Alpha on 12/11/2026 (details below; also applied in Letshego on 16/11/2026)
> Inbox rules: [../../README.md](../../README.md). Kept in `done/` for reference; never delete it.
> Moved here on 03/12/2026 from `D:\coding\new wave\nice phase two\nice-system-workspace\notes-for-alpha`.

> **RESOLVED in Alpha, 12/11/2026.** Both findings were real and are fixed in `alpha-fund-laravel` (built and tested;
> commit and deploy follow with the rest of that round):
>
> 1. **UTC month:** `HasReferenceNumber` and `InvestmentAccount::generateAccountNumber` now take the month from
>    `SerialCounter::monthStem()` (`BusinessDate::today()`, Kampala). `ContractNoteService` was already given a Kampala
>    date (`BusinessDate::dayOf`) and statements their business period, so nothing changed there.
> 2. **Reused newest number:** Alpha now has NICE's counter table. `serial_counters` is keyed by
>    `table_name + column_name + stem` (not the stem alone: an account stem is a free-text product code that can spell
>    another series' stem). `SerialCounter::take($query, $column, $stem, $pad)` replaces `next()` for every series.
>    **Decision:** issued documents follow the same rule, a deleted or regenerated document takes a new serial.
>
> Tests: `tests/Feature/SerialNumbersTest.php` (7; four fail with the old code). Docs: Alpha's `docs/reference-numbers.md`.
> Plan of record: Alpha workspace `.claude/plans/2026-11-12-numbers-loading-crashes-from-nice.md`. Section 3 below
> (dates not checked) stays as it was: Alpha's date casts differ, nothing to change. Nothing further is needed from NICE.
>
> **Also checked in Letshego, 16/11/2026** (it copied Alpha's helper): finding 1 did not apply (its month was
> already Kampala's); finding 2 held for client numbers and is fixed with Alpha's `take()` and a `serial_counters`
> table (`letshego-laravel/tests/Feature/Api/ReferenceNumbersTest.php`, proved failing with "highest + 1"; commit
> `c95e8cc` on `letshegoapi` `farouk`).

**From:** the NICE project, 05/11/2026, while building NICE's numbers on Alpha's pattern.
**For:** the agent or developer working on `alpha-fund-laravel`.
**Ask:** verify both findings in the code, then decide and fix. Nothing in Alpha has been changed.

Alpha's design is good (one helper, unique index, retry on a clash, never id order, never a count).
NICE copied it and found two gaps.

---

## 1. The month in a number is the UTC month, not the Kampala month

**Where:**
- `app/Traits/HasReferenceNumber.php:94`: `$stem = static::referenceNumberPrefix().now()->format('mY');`
- `app/Models/InvestmentAccount.php:481`: `$stem = $prefix.now()->format('mY');`

`config/app.php:81` sets `'timezone' => 'UTC'`, and line 99 sets `business_timezone` = `Africa/Kampala`.
So `now()` is UTC.

**Effect:** anything created between 00:00 and 02:59 Kampala time on the 1st of a month takes the
**previous** month's stem. For example, a transaction at 01:30 on 1 December is `TX112026…`, not `TX122026…`,
while every report counts it in December. Each month's first three hours of numbers are filed under the month
before.

**Fix:** `now(config('app.business_timezone'))->format('mY')` in both places. Also check that
`ContractNoteService.php:99` (`$valueDate->format('Ym')`) is given a Kampala calendar date, not a UTC instant.

**Test:** freeze the clock at `2026-11-30 22:00:00 UTC` (01:00 on 1 December in Kampala). A new transaction's
number must start `TX122026`.

## 2. Deleting the newest record gives its number to the next one

**Where:** `app/Support/SerialCounter.php`, `next()`: "one more than the highest counter already used under
the stem". This reads the records that still exist.

Numbered records are **hard-deleted** (none of these models uses `SoftDeletes`):
- `TransactionController::destroy` (`$transaction->delete()`), plus the bulk `Transaction::deleteManyOrFail`;
- `MandateController::destroy`;
- `ProofOfDepositController::destroy`;
- `UserController::destroy` (`User::destroy`).

**Effect:** create `TX1120265`, delete it, and the next transaction is `TX1120265` again. The unique index
doesn't help, because the old row is gone. A number already on an emailed contract note, statement or
WhatsApp message now points at a different record. `docs/reference-numbers.md` §3 covers deleting a
**middle** record (where highest + 1 is right) but not deleting the **newest** one.

**Why it matters when the column is unique anyway.** The database stays clean: only one row holds the number
at a time. The harm is in the copies that already left the database:
- a contract note or statement emailed to an investor names `TX1120265`, which is now someone else's transaction;
- an approval notification, an export or a WhatsApp message names the old record;
- the audit trail holds "TX1120265 deleted" and "TX1120265 created" for two different transactions;
- deleting a transaction and entering a different one under the same number looks like an edit of the
  original. A number that is never reused leaves a visible gap that the audit trail explains (who deleted it
  and when), which is what an auditor or regulator expects of a fund's records.

The rule: **a number, once anyone has seen it, means one record forever.** A unique index only guarantees one
record at a time.

**How NICE proved it** (same logic, NICE's old order number): the old function, run on real data inside a
rolled-back transaction. Order A got `…-0001`, order B got `…-0002`, B was deleted, and the next order (a new
id) got `…-0002`.

**Fix NICE used:** a counter table that never goes back.

```php
Schema::create('serial_counters', function (Blueprint $table) {
    $table->string('stem', 50)->primary();     // e.g. TX112026
    $table->string('table_name', 64);          // readable: which table and column the numbers live in
    $table->string('column_name', 64);
    $table->unsignedBigInteger('last_value');  // the last counter handed out
    $table->timestamps();
});
```

`take()`, inside `DB::transaction`:
1. `SELECT ... FOR UPDATE` the stem's row. If there is none, seed it with `insertOrIgnore` from the highest
   counter already in the table, then lock it.
2. Add one, skipping any number already present (`exists()` on the unique column).
3. Write `last_value`.

When this runs inside the caller's transaction, the lock holds until that transaction commits, and a
rollback gives the number back. The unique index stays as the last guard, and the retry in
`HasReferenceNumber::save()` can stay.

NICE source to copy: `nice-laravel-api-pase-two/app/Support/SerialCounter.php`,
`app/Traits/HasSerialNumber.php`, `database/migrations/2026_11_05_120000_create_serial_counters_table.php`,
`tests/Feature/SerialNumbersTest.php`, `docs/reference-numbers.md`.

**Test:** create two, delete the newest, create one more. It must take the third number, not the second.
Prove the test by temporarily putting "highest + 1" back: the test must fail.

**A decision to make first:** issued documents (statements, contract notes) can be deleted and regenerated.
Decide whether a regenerated document should get a **new** serial (counter behaviour) or **reuse** the
deleted one (today's behaviour). For transactions, mandates and users, a reused number is almost certainly
wrong.

## 3. Not checked

How Alpha displays dates. Alpha uses its own cast classes (for example `Moment::class` on
`transaction_date`), so NICE's other bug from the same day, a Laravel `date` cast on a datetime column
sending midnight UTC, doesn't apply in the same form.
