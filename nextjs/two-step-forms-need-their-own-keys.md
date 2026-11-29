# Two-step forms need their own keys (React reuses the elements)

Letshego's sign-in, 29 Nov 2026. The page shows step one (username, password, Sign in) or step two (the emailed
code, Sign in, "Use a different account"), chosen by state: `if (pending) return <form>…</form>; return <form>…</form>;`.

**The bug:** on the code step, "Use a different account" (`type="button"`, `onClick` clears `pending`) sent the
password again: "Checking…", then the code step once more.

**Why:** both returns are a `<form>` at the same place, so React keeps the same DOM form and matches children by
position and type. "Use a different account" was the 6th child of step two; step one's 6th child was its submit
button. The click's state update re-rendered **during the click**, React turned that same `<button>` into
`type="submit"`, and the browser then ran the click's default action on a submit button: the form submitted, with
the values react-hook-form still held.

**The fix:** give each step its own key, so React replaces the form instead of patching it:

```tsx
if (pending) return <form key="code" …>…</form>;
return <form key="credentials" …>…</form>;
```

Going back to "a different account" also clears what was typed (`reset({ email: "", password: "" })`).

**Check other places:** any component that returns one of two similar trees by state (wizard steps, view/edit
toggles, a dialog's two modes) where a button in one tree sits where a submit button is in the other. Steps that are
different components (`<Step1Form/>` / `<Step2Form/>`) are safe: different types never reuse each other's elements.

**Test it:** a Playwright step that clicks the back button and asserts no POST was sent:

```ts
const posts: string[] = [];
page.on("request", (r) => { if (r.method() === "POST" && r.url().includes("/login")) posts.push(r.url()); });
await page.getByRole("button", { name: "Use a different account" }).click();
expect(posts).toEqual([]);
```
