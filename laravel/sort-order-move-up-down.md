# A position on setup lists: sort_order with Up / Down

Settled in Letshego on 30 Nov 2026 (from GiftNest's gift list). For any list whose order a person should choose:
loan products and purposes, branches, territories, routes, categories, statuses. Dropdowns, tables and the mobile app
then all show it in that order.

## The model (Laravel)

- Column on the **create migration** (dev: edit it, `migrate:fresh`): `$table->unsignedInteger('sort_order')->default(0)->index();`
  right under `name`.
- A trait, `App\Models\Concerns\HasSortOrder`:
  - `creating`: a new row goes **last** (`max(sort_order) + 1` among its siblings).
  - `sortSiblings()`: the rows it is ordered among; default the whole table. **Override for a child list**: territories
    within their branch (`where('branch_id', ...)`), routes within their territory.
  - `scopeOrdered()`: `orderBy(sort_order)->orderBy(name)`.
  - `moveInOrder('up'|'down')`: in a transaction, `lockForUpdate` the siblings, **renumber them 1..n first** (ties from
    old rows can never block a swap), then swap with the neighbour. Works on a paged list (5 a page) because it swaps
    across the whole list, not the page.
- Controller: `POST {list}/{id}/move {direction}` (validated `in:up,down`), audit-logged, then tells live screens.
- **Every** read of the list sorts by it: Spatie QueryBuilder `->allowedSorts(..., 'sort_order')->defaultSort('sort_order', 'name')`,
  including the side endpoints (capture pickers, "offered" lists). Grep `defaultSort('name')` to find them, and leave
  lists of people alone (users have no position).
- Resource returns `sort_order`.
- Tests: new rows last, move up/down changes the list's order, already-first does nothing, a bad direction is 422, a
  child moves only among its siblings.

## The dashboard (Next / PrimeReact)

- `components/dashboard/tables/OrderColumn.tsx`: `orderColumn({ path, resource, rows, first, total, inOrder })` gives an
  "Order" column with Up / Down (disabled at the ends of the **whole** list: `first + index`, `total`). Shown only to
  managers and only while the list is in its own order (`inOrder: !sort`): arrows on a list sorted by name would move
  things the reader cannot see.
- After a move: `invalidateResource(queryClient, resource)` (dropdowns refresh too).

## The mobile app

- The lookup tables gain `sort_order` (a schema version), the models read it, and the lookup controllers read
  `orderBy: 'sort_order ASC, name ASC'`. Any in-memory sort uses it first.
