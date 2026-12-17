# Droid HUD write audit

Checked against Factory's public [OpenAPI spec](https://docs.factory.com/openapi.json). Droid HUD changes things in Factory through exactly three endpoints. Everything else it does is a read (GET, plus message search, which is a POST that changes nothing).

| What you do in the HUD | Endpoint | Documented | What happens if Factory refuses |
| --- | --- | --- | --- |
| Allow / deny a permission prompt | `POST /api/v0/sessions/{sessionId}/elicitations/{requestId}` with `selectedOption` | Yes | 403 or 409: the HUD explains and opens the session in Factory |
| Answer or dismiss a question | the same endpoint, with `answers` (one per question) or `cancelled: true` | Yes | same as above |
| Reply to a droid | `POST /api/v0/sessions/{sessionId}/messages` with `text` | Yes, but only for selected orgs | 403: "Sending messages through the API isn't enabled for this account", then opens the session in Factory |
| Interrupt a droid | `POST /api/v0/sessions/{sessionId}/interrupt`, no body | Yes, but only for selected orgs | same as above |

What the audit changed:

- **Option filtering.** The API doesn't accept persistent "always" options, `proceed_edit` or `proceed_new_session*`, so the HUD no longer shows them as buttons. When a prompt has options the HUD can't send, it shows **More in Factory…**. The demo world and the mockups used to offer "Always allow this command"; they now show only options the API accepts.
- **Deny feedback.** The API drops a `comment` sent with `cancel`, so feedback on a denial is sent as a separate message.
- **Reply links.** A `droidhud://reply` link carrying text used to send it immediately. Any web page can open such a link, so the app now asks before sending.
- **Interrupt body.** Interrupt now sends no request body, matching the spec.
- **Demo checks.** Demo mode rejects bad answers with a 400, the same way the spec says the real API does.
- **CLI.** The CLI uses the same rules. Multi-question answers are separated with `|`.

Not verified yet: none of these writes has been run against live sessions, so FEATURES.md marks them **partial**. The test suite checks that every write action exists in the spec (`Tests/DroidHUDCoreTests/WriteActionTests.swift`).
