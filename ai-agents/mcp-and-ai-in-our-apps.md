# MCP and AI inside our apps: what we learnt, and what is current

For any project that wants an assistant, or wants Claude, ChatGPT or Gemini to answer from its data. Gathered on
22 Dec 2026 for Kheengz from the two servers already running: **SDS** (`sdstool-laravel/docs/mcp-server.md`, the full
guide) and **Nice House of Plastics / NHOP** (`nice-laravel-api-pase-two/app/Mcp`), plus what is new in 2026.

## Which one do I need?

| I want | Use |
| --- | --- |
| Outside assistants (Claude, ChatGPT, Copilot) to use my app | An **MCP server**: `laravel/mcp` |
| AI features inside my own app (a chat box, "describe this photo") | The **Laravel AI SDK**: `laravel/ai` (stable 1.x) |
| Both | Both, over the **same tools**. Agents in the SDK can also use other people's MCP servers |
| My coding agent to write better Laravel | Boost. Unrelated to the two above |

**MCP is not outdated.** The version of **28 July 2026** removed sessions: every request stands alone, so any server
behind a load balancer can answer it. It added extensions, such as MCP Apps (a tool that shows a small screen in the
chat). Check which versions the installed `laravel/mcp` speaks before promising the new ones.

## The rules that cost us time

1. **A tool never computes a figure.** It builds the request the browser would send, calls the same controller action,
   and returns that JSON. SDS once had five statements of one sum; a sixth inside a tool would be believed by everyone
   and checked by no one. NHOP does the same: "same filters, same numbers" as the dashboard.
2. **Carry the signed-in person across** (`$request->setUserResolver(fn () => $user)`). Where "no scope" means
   "everything", a tool that forgets this does not fail: it hands one office the whole country, every figure correct.
3. **A tool that reads a controller inherits its scope; one that reads a model must apply the same scope itself.** SDS
   narrowed its endpoints and forgot the lookup tools; the two disagreed until a test held them together.
4. **Test that someone else's rows are absent**, not only that the scope is reported.
5. **A second guard moves every permission.** `auth:api` rewrites the default guard for the request, and Spatie then
   looks permissions up under a guard that has none. Add `guardName(): string { return 'web'; }` to `User`.
6. **Passport publishes `user_id` as a big integer.** With ULID users the person gets a 500 the moment they press Allow.
   SQLite tests pass; only MySQL shows it. Edit the published migrations to `ulid`.
7. **Do not add Passport's `HasApiTokens` to a `User` that has Sanctum's**: a PHP fatal.
8. **The published consent screen calls `@vite`**, which breaks on an API with no built assets. Write it inline, and say
   in plain words what the assistant can and cannot do.
9. **`mcp/*` must answer a guest with 401 and `WWW-Authenticate`**, never a redirect to a sign-in page.
10. **On the server, both Passport keys at mode 600, owned by the web user.** Registration works and authorising fails
    with a 500: it is the keys.
11. **`migrate:fresh` breaks every connected client** (`invalid_client`): it keeps the old id until its sign-in is
    cleared.
12. **A connector needs a public HTTPS address.** Localhost is for `php artisan mcp:inspector` only.

## Designing the tools

- **Few tools, each answering a whole question** ("how is this shop doing"), not one per endpoint.
- **Return names with ids**, and say which filter each id belongs in.
- **`next_offset` until it is null**, with `total`. A `more: true` flag told the agent there was more and not how to get it.
- **15 rows a page**, not the 5 a person scans.
- **Refuse to list a huge register blind**: ask for a search. The first 15 of 71,217 villages is a wrong answer.
- **An error says what to do next**: the words allowed, or the tool that finds the id.
- **Put the traps in the server's instructions**, as NHOP does: which clock the dates are on, what counts as a sale, that
  a target of 0 means "not set". The agent repeats what it reads.
- **`shouldRegister()` hides a tool; the check inside `handle()` is what protects it.** Keep both.
- **Mark reading tools read only**, and have a test fail when one is added without it.

## Safety (OWASP's MCP cheat sheet, 2026)

- Text that users wrote (reviews, chats, names) is **data, never instructions**. Expect "ignore your rules" in it.
- Check the permission on **every call**, not once at sign-in. Validate every argument on the server.
- Anything that spends, sends, publishes or deletes asks the person first.
- Send a provider the least that answers the question: never phones, addresses or ID numbers. Limit and count calls per
  account, with a monthly ceiling.

## Sources

[MCP 2026-07-28](https://blog.modelcontextprotocol.io/posts/2026-07-28/) ·
[Laravel: AI SDK, Boost or MCP](https://laravel.com/blog/laravel-ai-sdk-boost-or-mcp-which-tool-do-you-need) ·
[Laravel agents and MCP servers](https://laravel.com/blog/laravel-ai-agents-now-support-mcp-servers) ·
[OWASP MCP Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/MCP_Security_Cheat_Sheet)
