# Enums in the models, and migrations people can read

For an AI agent writing Laravel models and migrations. Binding on Alpha (`docs/enums-and-statuses.md`) and, since
06/11/2026, NICE (`docs/enums-and-statuses.md`, `docs/migration-conventions.md`). Both came from the user correcting an
agent's work.

## 1. Every fixed list of values is an enum

A status, type, mode, outcome, frequency, module: a PHP **string-backed enum** in `app/Enums`, **cast on the model**,
validated with `Rule::enum(...)`, mirrored on the web in `lib/enums/*.ts`. Never string constants on a model
(`const STATUS_APPLIED = 'Applied'`), never bare strings in code.

- The column is a plain `string` (indexed when filtered), never `$table->enum()`: a new value is a new case, no
  migration. Its `comment()` **lists the values and names the enum**: `'Staff or Schedule (App\Enums\JourneyPlanSource)'`.
- Behaviour lives on the enum (`ScheduleFrequency::weeks()`, `label()`, `fromSheet()`); lists of cases are constants on
  it (`ScheduleUploadStatus::BUSY`).
- Once cast, the attribute is an object: compare with `=== Enum::Case`; pass the case to queries; use `->value` in
  messages, array keys, `countBy`/`groupBy` callbacks and raw SQL or `DB::table()` rows; convert request input once
  (`Enum::from($validated['mode'])`, `tryFrom` for an optional filter). JSON serialises to the value.
- Before casting an existing column, read its distinct values: one outside the enum throws on read.
- Name values in the business's words, one vocabulary end to end. NICE renamed `source` "User" to **"Staff"** and
  every "associate" to "staff" because anyone (a Regional Manager too) can be on the schedule.
- A heading names the column it shows. An agent headed an upload's `result` column "Does" / "Did" (by tense), then
  "Change to the schedule"; the user: "in the back end it's result, call it result". Short, the stored name, the
  same before and after an action; the values can still read as sentences ("New customer", "No change").
- Keep a "not yet cast" list in the docs for old columns, and cast them when their module is next changed.

## 2. A migration is read more than it is run

- **Every column written out.** No `foreach` making columns (the user: "loops look cool but are confusing"): six
  weekday booleans are six lines. Loops are for data migrations.
- **Group related columns**, each group under a one-line comment, a blank line between groups: keys, then the field
  groups, then audit columns and timestamps, then indexes, then foreign keys.
- **Explanations above the column**, `comment()` short: the values, the enum, the format with an example
  (`'e.g. "Mon", "Mon, Thu"'`), or what moment a UTC `dateTime` holds.
- **A day by nature is a plain `date`; a moment is a UTC `dateTime`.** A date of birth or a shop's "in business since" is
  like a name: no clock, never moved through a zone. "Paid at", "approved at" are moments. (Kheengz, 21 Dec 2026; this
  line used to say "no `date` columns", Letshego's older rule, which still holds inside projects built on it. The
  reasons: [dates-and-timezones-with-an-ai-agent.md](dates-and-timezones-with-an-ai-agent.md) rule 7.)
- **Text columns take the default length:** `$table->string('name')` (255), never `string('name', 60)`. A shorter
  column saves nothing and turns a longer name into a database error; how long a value may be is a validation rule
  (`max:60`), shown under the box, and changed without a migration. Only lengths over 255 are written out (a URL,
  2048), plus the ones Laravel ships (Sanctum's `token` 64, the session's `ip_address` 45). (Kheengz, 15 Dec 2026:
  "most of these strings you don't need to limit, just leave them, by default they give them 255".)
- **Foreign keys** at the bottom, `->onDelete('restrict')` for references and audit columns, `cascade` only for parts,
  `set null` only with a comment saying why (and ask whether the key should exist at all).
- **The file name says what it does now**; rename a migration whose job changed before the deploy.
- **Before any deploy, edit in place** (rebuild local tables with a one-off script, re-apply local data through the
  app's services). **After a deploy, never**: write a new migration.

## 3. Design the tables before writing them (Kheengz, 22 Dec 2026)

The database is the layer everything else copies, so it gets the most thought. The user, reading an agent's migrations:
"why don't you move these migrations near to their migrations ... for reviews don't we only need one table called
reviews that can have product and shop like you've done on comments ... be professional when doing the database, it's a
crucial layer". The agent had made `product_reviews`, beside a `shop_reviews` that meant something else.

Answer these for every new table, before writing it:

1. **What is the thing, without its owner's name in it?** One kind of thing is one table. A review of a product and a
   review of a shop are both reviews: `reviews`, with `shop_id` always and `product_id` when it is about one. Two
   tables with the same columns, or a name like `product_x` when a `shop_x` could follow, is the warning sign.
2. **Can the next request fit without a new table?** `product_reviews` with `product_id` required could never hold a
   review of a shop. Say what else people will want to attach the same thing to, and make that parent nullable now.
3. **Does the name already mean something here?** List the tables first. `shop_reviews` held the platform's decisions on
   a shop (approved, suspended), so nobody could tell the two apart. It is `shop_decisions` now. Name a table for what a
   row **is**, in the business's words.
4. **Where does the file belong?** Before a deploy, a new table's migration is dated **beside the tables it belongs
   with**, as early as its foreign keys allow, not today's date at the bottom. `reviews` points at an order, so it sits
   right after the orders. Someone reading the folder top to bottom meets related tables together. (After a deploy, the
   date is the day it is written: servers have already run the ones before it.)
5. **Does "only once" really hold?** A unique index **ignores rows where one of its columns is empty**, on MySQL,
   PostgreSQL and SQLite alike. `unique(parent_id, name)` lets two top-level categories share a name, and
   `unique(product_id, buyer_id)` lets a buyer review a shop twice. Give it a column that is never empty, worked out by
   the database:

   ```php
   // The product, or the shop when there is none.
   $table->ulid('subject_id')->storedAs('coalesce(product_id, shop_id)');
   $table->unique(['subject_id', 'buyer_id']);

   // The name at the top level only; empty (and so ignored) below it, where unique(parent_id, name) works.
   $table->string('top_name')->nullable()->storedAs('case when parent_id is null then name end');
   $table->unique('top_name');
   ```

   Works on MySQL 8 and SQLite; on MySQL the foreign key under it must be `restrict`. Check existing rows for
   duplicates before adding it, and write a test that saves the second row and expects the database to refuse.
6. **When one is wrong, look for the same mistake everywhere.** Print every table's columns, indexes and keys in short
   form and read them in one go. That reading found the badly named table and three "only once" rules that did not hold,
   weeks after they were written.

A child that hangs off one of several parents (a photo on a review or on a comment) has **one nullable foreign key per
parent**, not a `type` + `id` pair: the database then still protects it.

## 4. Mistakes an agent made doing this (NICE, 06/11/2026)

- Added a JSON `summary` column to hold per-person counts; the user asked whether it was an escape hatch. It was: the
  counts were a GROUP BY over rows already stored, plus one small table for what had no row. Ask that question of
  every JSON column.
- Kept string constants for statuses after Alpha had already made enums binding: read the reference project's
  conventions doc before writing models.
- Ran the formatter on whole folders (`pint app/Models app/Jobs ...`) and reformatted fifty files nobody had touched,
  then had to check and restore each. **Format only the files you changed**:
  `pint $(git status --porcelain | awk '{print $NF}' | grep '\.php$')`.
- Left a queue worker running code from before the enum change; four browser specs failed together. Restart the
  worker after changing anything a job touches, and read its output first when queue-backed tests fail at once.
