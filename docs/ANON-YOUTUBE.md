# Anonymous YouTube without the bot wall

Research note, 28 November 2026. Answers one question: *is there another way to
play YouTube anonymously that does not hit "Sign in to confirm you're not a bot"?*

Everything below was measured from this machine on 2026-11-28, not quoted from a
blog. Scripts are checked in: `pot_probe/*.py` (raw HTTP probes) and
`orintube/test/live_visitor_test.dart` (the real resolve path, tagged `live`).

---

## Short answer

1. **The wall is an identify-yourself check, not an IP ban and not a client-identity
   problem.** A request that carries no visitor identity is refused; the same
   request with a valid one is accepted. Measured: **1/12 videos playable without
   a visitor, 12/12 with one**, same IP, same client, same second.
2. **So no alternative frontend is needed.** Orin already sends a visitor and
   resolves 12/12 through the existing visionOS client at 42–102 ms per video.
   Nothing about the shipped path needs replacing to stay account-free.
3. **Anonymous and un-blocked are different goals.** Staying un-blocked needs a
   valid visitor per session (already shipped) and, for a network Google has
   flagged, an egress IP Google likes — that is the only lever a proxy buys. PO
   tokens and self-hosted frontends do not make you anonymous; they only make a
   request look more like a browser, and neither was needed here.

---

## 1. What was actually measured

### 1.1 Client identity is not the variable

Same video set, four client shapes, one variable changed at a time
(`pot_probe/ab.py`): our shipped visionOS identity, yt-dlp's visionOS identity
(Safari user-agent, `RealityDevice17,1`, visionOS 26.5), our identity with only
the user-agent swapped, our identity with only the device ids swapped.

| variant | zoo | rickroll | gangnam | despacito | sintel | big buck bunny |
|---|---|---|---|---|---|---|
| ours: mobile UA, 14,1, visionOS 25.6 | wall | **OK/19** | wall | wall | wall | wall |
| yt-dlp: Safari UA, 17,1, visionOS 26.5 | wall | **OK/27** | wall | wall | wall | wall |
| Safari UA only | wall | **OK/19** | wall | wall | wall | wall |
| New device ids only | wall | **OK/27** | wall | wall | wall | wall |

Identical outcome in every column. Chasing newer client versions, user-agents or
device models cannot move this wall — which is the same conclusion the client
ladder reached the hard way in r4, now with the mechanism visible.

### 1.2 The visitor identity *is* the variable

Same 12 videos, requested twice each — once with no `visitorData`, once with a
48-character visitor minted from `POST /youtubei/v1/visitor_id` with a WEB client
(`pot_probe/matrix.py`):

| | playable |
|---|---|
| no visitor identity | **1 / 12** |
| visitor identity | **12 / 12** |

The one that played without a visitor (Rick Astley) is the same outlier in every
run; everything else returns `LOGIN_REQUIRED` with the exact sentence users see.

Supporting checks (`pot_probe/stress.py`):

| probe | result |
|---|---|
| garbage visitor string | wall |
| truncated real visitor (first 20 chars) | wall |
| real visitor | OK |
| no visitor at all | wall |
| 24 rapid player calls, 1 visitor, 3 videos | **24/24 OK**, 47 ms/call, no rate limit |
| wall forced with a garbage visitor, then a freshly minted one | **recovers to OK** |

Two things follow. An identity must be **issued by YouTube** — a made-up or
truncated one is worse than none, so a failed mint must never be papered over with
a placeholder. And **a walled session is recoverable** by discarding the identity
and minting a new one, which is what the shipped ladder already does on retry.

### 1.3 The shipped path, live

`flutter test test/live_visitor_test.dart --tags live`, running the real
`InnertubeClient.getStreams()` — no fakes:

- bootstrap: WEB client version `2.20261125.00.00`, scraped visitor 450 chars
- per-client visitors minted for VISIONOS and IOS, distinct from the WEB one
- **12/12 videos resolved, all via visionOS, 42–102 ms**, 5–14 video + 5–10 audio
  renditions each
- same video resolved three times in a row: **OK each time** (37–63 ms)

So the intermittent per-video wall reported from real use is not reproducible
from this IP today. Given 1.1, the mechanism that would produce it is a request
that reaches YouTube **without a usable visitor** — either a mint that failed and
fell back to a bootstrap scrape that returned nothing (an EU/UK consent-page
response does exactly that), or a cached player response being replayed after its
URLs expired. Both are fixable in our code; neither is fixed by another client.

---

## 2. The alternatives people recommend, and what they actually buy

| option | works with no account? | does it clear this wall? | what it really costs |
|---|---|---|---|
| **Visitor identity + visionOS ladder** (shipped) | **yes** | **yes, 12/12 measured** | nothing; anonymous to the degree a browser is |
| **PO token minted locally (BotGuard)** — FreeTube, Vidi | yes | not needed today; required only for WEB/SABR clients | must run Google's obfuscated JS in a sandbox (FreeTube: offscreen Electron view; Vidi: hidden WebView; Flutter equivalent: WebView + youtubei.js, or a sidecar) |
| **bgutil PO-token provider** (sidecar on `127.0.0.1:4416`) | yes | no — its own README says it does not bypass IP-based blocks | extra process, Node ≥22 or Deno, ~6 h token cache |
| **Signed-in cookies** (shipped in r5) | no | yes, but with an account | full session visible to Google |
| **Rotating / residential egress IP** | yes | yes, and it is the **only** lever for a network Google has already scored | proxy or VPN cost; still no account |
| **Self-hosted Invidious/Piped** | yes | only with its CompanionJS minting tokens, on a non-obvious VPS range | a server, and Hetzner/Vultr ranges are pre-blocked |
| **Public Invidious/Piped instances** | mostly | unreliable: captcha-gated, age-restricted fails, instances die | someone else sees every request you make |
| **yt-dlp sidecar** (`-J`, 2026.11.23) | yes | yes, via the same visionOS client — same mechanism, not a different one | a Python dependency in the user's PATH; no gain over our own path |
| **FreeTube / Grayjay / Tubular** | yes | yes | a different application instead of Orin |

Worth stating plainly: **yt-dlp's success and ours have the same cause.** A fresh
`yt-dlp 2026.11.23` resolved everything here with "PO Token Providers: none",
because it fetches a page, keeps the visitor id and presents it. It is evidence
for the diagnosis, not an alternative architecture.

---

## 3. Recommendation

**Keep the anonymous guest path. Do not add PO tokens, a proxy, a sidecar or a
third-party instance.** Then close the two gaps that can still produce the wall
in the field:

1. **Never request a player without a visitor.** In `visitorFor()`, if the
   per-client mint fails, fall back to a WEB-client mint before falling back to
   the bootstrap scrape; if every mint fails, retry once rather than sending a
   request with `visitorData: null` — per 1.2 that request is *guaranteed* to be
   walled, so it wastes a ladder round and teaches the user the app is broken.
2. **Make the bootstrap scrape survive a consent page.** A watch-page response
   without `VISITOR_DATA` (EU/UK) currently leaves the fallback null. Send
   `SOCS=CAI` on the bootstrap fetch, and treat "scraped value missing" as normal.
3. **Fix the `botWalled` gate** in `lib/data/orin_api.dart` so only a genuine
   wall (status `LOGIN_REQUIRED` with that reason) triggers the WebView fallback
   and the sign-in prompt — not any failure.
4. **Re-validate cached `StreamInfo` before replay.** A cached answer's URLs
   expire; replaying them surfaces as a playback error the user reads as "bot".

Optional, only if a user's whole network is flagged: a **Proxy/VPN setting** is
the honest answer, and it is the one thing that changes the score without an
account. It does not belong in the default path.

If PO-token support is ever added, it is for the WEB/SABR client specifically —
that is the client that needs it — and it should be opt-in, because it means
executing Google-supplied JavaScript inside the app.

---

## 4. Anonymity, honestly

- Orin with a visitor identity looks to Google like an anonymous browser session:
  a stable per-session identifier, no account, no cookies unless imported. That
  identifier is the same category of thing as a `VISITOR_INFO1_LIVE` cookie.
- Google still sees the egress IP and the video ids requested. A visitor identity
  does not hide either. Only a proxy/VPN does, and it shifts trust to that proxy.
- PO tokens do not improve anonymity; they prove a browser ran. They make sense
  when YouTube demands one, which is for the WEB/SABR client and for
  `googlevideo` requests on some networks.
- Self-hosted instances are anonymous from Google's point of view only in the
  sense that the instance operator takes your place — and sees your traffic.

---

## Reproduce

```bash
# raw HTTP, no app involved
cd pot_probe && python3 matrix.py     # 1/12 vs 12/12
python3 stress.py                     # bad identity, storm, recovery
python3 ab.py                         # client identity is not the variable

# the real resolve path
cd orintube && flutter test test/live_visitor_test.dart --tags live
```
