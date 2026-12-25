# A dashboard sidebar people can scan: groups, folders, one lit row

How the SDS and GiftNest sidebars are built, and how NICE's was regrouped to match (09/11/2026). Use it for any
Laravel + Next.js dashboard whose menu has grown past a screen.

## The problem it solves

NICE's menu had sixteen root rows: Dashboard, Statistics, Reports, Maps, Sell In, Sell Out, Products, Surveys, My
Surveys, Notifications, Expenses, Days Off, Users, Targets, Settings, User Manual. Folded, it still ran past a
laptop screen, related pages sat apart (Surveys beside My Surveys only by luck, Users far from Targets), and the
one "MAIN MENU" heading said nothing.

## The rules

1. **A few small headings, each over pages that share a purpose.** SDS: Work, Administration. GiftNest: Money,
   Administration. NICE: Insights (Statistics, Reports, Maps), Operations (Sell In, Sell Out, Products, Staff,
   Surveys), Administration (Notifications, Settings, User Manual). No heading over Dashboard: it is the way in.
2. **A heading never repeats the folder under it.** SDS once printed "LOCATIONS" over "Locations". If a group would
   hold one folder with the same name, drop the heading and put the folder in a neighbouring group.
3. **Fold related pages under one parent** with the domain's own word: NICE's Staff holds Users, Targets, Expenses
   and Days Off (the project's word for the people, whatever their role); Surveys holds Surveys and My Surveys. A
   folder holding one page is not a folder: NICE's Statistics > Sell-in Statistics > Sell-in Charts became
   Statistics > Sell-in Charts.
4. **Children hang off a guide line with a dot**, not a second column of icons: `border-l` on the child list, a
   `h-1.5 w-1.5 rounded-full` dot per row, the dot in the brand colour on the active path. Root rows keep their
   icons. Deeper folders (Settings > Location > Administrative > Routes) nest the same way.
5. **One row is lit.** The page you are on is filled (`bg-brand-50 text-brand-500`); a parent holding it only takes
   the brand colour. Filling the parent too lights three rows for one page.
6. **The active page keeps its folders open** after a navigation (expand the active chain on every pathname
   change); a click toggles a folder; nothing closes on its own.
7. **Gates drop what is empty.** Build each page entry behind its permission (`when("view expenses", {...})`), then
   prune: a parent with no children left disappears, and a group with no items left takes its heading with it. The
   route list in `proxy.ts` (deny-by-default) must list every link, or the link opens the 404.
8. **The collapsed icon rail shows root icons only**, centred, with the name as a `title`; children never render
   there (dots with no labels mean nothing). A line between groups stands in for the headings. Hovering widens the
   rail, and then the folders open. **Tapping a folder's icon on a docked rail opens the sidebar with that folder
   out**: there is nowhere else to show its pages, and a tap that does nothing visible reads as broken (Kheengz,
   10 Dec 2026). On the rail the folder holding the page is the one filled row, since its page row is hidden.
   No two root icons one reader sees may look alike (Kheengz had Vendors and Users both as people).
9. **Page names and links do not change** when you regroup. People, the manual and the e2e specs know them; only
   where they sit moves. Update the user manual's "modules" section to name the groups.
10. **Stand alone what is opened every day; fold what is opened now and then.** Kheengz (10 Dec 2026): Vendors,
    Shops, Orders and Users stand alone; Money (Overview, Payments, Payouts, Refunds), Catalogue, Setup and System
    fold. The Admin's 16 rows became 9 and fit a 686 px window. Mark the page's row `aria-current="page"`: it is
    the lit row for screen readers and the handle the e2e spec checks.
11. **Read this note before adding a page to the menu.** Menus grow one flat row per feature unless each new page
    is placed in a group or folder when it is added (Kheengz reached 16 rows in six steps).
12. **The lit row is always in sight.** The menu keeps its own scroll, and pages are opened from cards, notices, links
    and the address bar, not only from the menu. Lighting a row nobody can see tells nobody where they are (SMS Portal,
    25 Dec 2026). See "Bring the lit row into view" below.

## The shape of the data

```tsx
export interface SidebarItem { icon: React.ReactNode; name: string; path?: string; subItems?: SidebarItem[] }
export interface MenuCategory { category: string; menu?: string /* the heading */; items: SidebarItem[] }

const pruneItems = (items: SidebarItem[]): SidebarItem[] =>
  items
    .map((i) => (i.subItems ? { ...i, subItems: pruneItems(i.subItems) } : i))
    .filter((i) => i.path || (i.subItems && i.subItems.length > 0));

// in getMenuItems(user):
const can = (p: string) => (user?.permissions ?? []).includes(p);
const when = (p: string, item: SidebarItem): SidebarItem[] => (can(p) ? [item] : []);
// { name: "Staff", subItems: [...when("view users", {...}), ...when("view expenses", {...})] }
return categories.map((c) => ({ ...c, items: pruneItems(c.items) })).filter((c) => c.items.length > 0);
```

SDS and GiftNest keep the menu as data with `permission` / `capability` keys and filter in the sidebar component
(`lib/sdsMenuItems.ts`, `components/dashboard/layout/AppSidebar/`); NICE builds it in a function
(`layout/MenuItems.tsx`) and renders it in `layout/AppSidebar.tsx`. Same rules either way.

## Bring the lit row into view

What I said: *"When I click from my dashboard to this section, the sidebar doesn't bring it in view."* I pressed a card on
the Overview, landed on `/dashboard/organisations/<id>`, and Organisations lit up below the edge of the menu.

```ts
import { useEffect, useRef } from "react";

/**
 * Brings the lit row of the menu into view, when it is out of it, by scrolling the menu alone.
 *
 * A page is often opened from somewhere else (a card on the Overview, a notice, a link, the address bar), and the menu
 * keeps its own scroll: the lit row can then sit above or below what is seen. On the row itself, not once for the menu:
 * a row in a closed folder is only drawn after the folder has opened, and the effect runs when it is.
 *
 * Not `scrollIntoView`: it scrolls everything around the row too, the page with it.
 */
export function useKeepInView<T extends HTMLElement>(lit: boolean, ...again: unknown[]) {
  const row = useRef<T>(null);
  useEffect(() => {
    const menu = lit ? row.current?.closest("nav") : null;
    if (!menu || !row.current) return;
    const box = menu.getBoundingClientRect();
    const at = row.current.getBoundingClientRect();
    // In view already: it stays where the person left it.
    if (at.top >= box.top && at.bottom <= box.bottom) return;
    menu.scrollTo({
      // To the middle, so that its neighbours are seen too.
      top: menu.scrollTop + at.top - box.top - (menu.clientHeight - at.height) / 2,
      behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth",
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- `again` is what else moves the row: the page, the rail, a menu that grew
  }, [lit, ...again]);
  return row;
}
```

```tsx
// in the menu's row component
const link = useKeepInView<HTMLAnchorElement>(active && !hasChildren, pathname, isExpanded, size);
const folder = useKeepInView<HTMLButtonElement>(active && hasChildren && isCollapsed, pathname, size); // the icon rail
<Link ref={link} aria-current={active ? "page" : undefined} ...>
```

What goes wrong otherwise:

- **One effect on the whole menu, on `pathname`,** runs before the folder has opened, so a page inside a folder has no row
  to scroll to yet. Put it on the row: it runs when the row is drawn.
- **A menu that grows after the profile loads.** Rows that need no permission (User manual) are drawn first and are in sight;
  then the rest arrives above and pushes them out. Our own test caught it on a reload. So `size`, the number of entries, is
  a dependency too. Not a ResizeObserver: it would also pull the menu back when somebody opens a folder to look around.
- **`element.scrollIntoView()`** also scrolls every scrolling box around it. Scroll the menu's own box.
- **Always centring** makes the menu jump under the pointer when somebody clicks in it. In sight already means do nothing.
- **Active by prefix** (`/organisations/<id>` lights Organisations), or there is no row to bring into view.
- **The rail** shows no page rows: bring the folder's icon into view there.

Flutter has the same trap with another cause (a lazy `ListView` never builds the row):
[flutter-phones-dialogs-navigation-lessons.md](../flutter/flutter-phones-dialogs-navigation-lessons.md), section 5.
Checked 25 Dec 2026: the web menus of **NICE and Letshego do not do this yet**. Add it when you next work there.

## Prove it in a browser

A Playwright spec at a laptop viewport (1366 x 768), signed in as the user who sees the most:

- the headings are there; the folders report `aria-expanded="false"`; a folded page has no link on screen;
- the last root row's `boundingBox()` bottom is within 768 (fits without scrolling);
- open a folder, click a page: the URL changes, the folder stays open, the page's row has the active class and the
  folder does not;
- open a three-level folder and see its deepest link;
- screenshots in light and dark, and LOOK at them.

NICE's: `nice-next-js-phase-two/e2e/admin/sidebar.spec.ts`. Kheengz's (`kheengz-nextjs/e2e/admin/sidebar.spec.ts`)
adds: the nav has no scroll (`scrollHeight - clientHeight <= 0`), a folder opens itself when the page is opened from
the address bar, and docked, a folder's icon opens the sidebar with its pages. SMS Portal's (`e2e/app/sidebar.spec.ts`), in
a window low enough that the menu does not fit (and it asserts that, or it proves nothing): open a record from an Overview
card and the lit row is `toBeInViewport({ ratio: 1 })`; the same for a page in a folder from the address bar; click a row
that is in sight and `scrollTop` has not changed. Take the hook out once and see it fail.
