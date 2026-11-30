# Sign-in

A user signs in to the chat page through the WorkOS AuthKit hosted page and returns to the app signed in, with their email shown. They can sign out and sign in as someone else. The chat API rejects calls without a valid token.

## Sub-features

- `signin-page` signs in through WorkOS and shows the account.
- `signout` clears the page and the session.
- `signin-switch` signs in as a second user in the same browser session.
- `api-no-token` rejects `POST /api/chat` without a token.

## How to get to it (user POV)

- Open `http://localhost:8080` and choose `Sign in with WorkOS`.
- Choose `Sign out` in the header while signed in.
- Call `POST /api/chat` with no `Authorization` header.

## Driving it with chat-as.sh and Playwright MCP

Preconditions:

- `doctor.sh` exits 0.
- A new Playwright MCP session, or `browser_close` first, so the page starts signed out.

- **Open the page.** `browser_navigate` to `http://localhost:8080`. `#signed-out` is visible with the button `Sign in with WorkOS` (`#sign-in`).
- **Sign in (`signin-page`).** Follow steps 1–3 of "Chat page" in SKILL.md with `n=1`. After the password, the URL is `http://localhost:8080/?code=<redacted>` and then `/`, and `#account` shows `<secret>CLAUDE_TEST_USER_1_EMAIL</secret>` and `Sign out`.
- **Proof.** `browser_take_screenshot` with `filename: successful-sign-in-user1-<UTC>.png`.
- **Sign out (`signout`).** `browser_click` target `#sign-out`. The page returns to `#signed-out`, and `#account` is no longer visible.
- **Switch user (`signin-switch`).** Sign in again with `n=2`. `#account` shows `<secret>CLAUDE_TEST_USER_2_EMAIL</secret>`. Save `successful-sign-in-user2-<UTC>.png`.
- **No token (`api-no-token`).** Run `curl -s -o /dev/null -w '%{http_code}\n' -H 'Content-Type: application/json' -d '{"message":"hi"}' http://127.0.0.1:8080/api/chat`. It prints `401`.

## Gotchas

- `#sign-in-error` appears when the WorkOS code exchange fails. Report it with the console log (`browser_console_messages`); don't retry silently.
- About 14 console errors on the WorkOS page are its own Sentry telemetry, blocked by the origin allowlist. They don't mean the sign-in failed.
- A secret that shows up as its literal name in a field (not `<secret>…</secret>`) means `.env.claude` lacks that variable. Run `doctor.sh`.
