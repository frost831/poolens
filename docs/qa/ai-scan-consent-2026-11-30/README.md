# Explicit sharing choice before optional AI analysis

Each PartSnap, Error Scan, or Strip Scan request now asks whether to send the scan image through Cloudflare to Anthropic. The recipient and data flow match the existing scanner implementation and public privacy policy. Reading the policy does not approve sharing. Not now, Escape, or changing tasks before agreement prevents image encoding and the scan POST. Each later request asks again; no standing agreement is stored.

The initial keyboard focus is **Not now**. Tab stays within the dialog, Shift+Tab wraps, and Enter without changing the initial choice declines. All three actions have at least 44-pixel touch height. Manual tools remain available when a scan is declined. No provider, authentication contract, billing, native capability, policy content, or retention promise changes.

## Candidate qualification: GO

- All 508 app tests passed, with zero failures or skips. Nine new checks cover all three scan modes, affirmative versus declined transmission, reading the policy, task changes, repeated scans, and recipient consistency with the backend and policy.
- Existing provider-failure and authentication-retry tests explicitly stub an affirmative choice; the new boundary tests exercise the real consent helper.
- Desktop, phone, compact-phone, landscape, and wide-mobile browser checks passed. They exercise the real `callAIScan` consent boundary with a synthetic canvas and intercept the scan endpoint locally. No photo reaches a real backend or AI provider in these tests.
- The browser checks prove zero scan requests before agreement and after Escape, initial Enter, Not now, or reading the policy. An explicit Agree and analyze permits exactly one intercepted synthetic request.
- Actual public privacy pages opened from the dialog, and the decision remained pending afterward. Mobile, compact, and landscape screenshots were inspected for readable recipient text, reachable actions and clipping.
- The shell app-script query and service-worker cache were advanced together to `20261130-ai-sharing-consent` / `splashlens-v77-ai-sharing-consent`.

The adjacent images and results are local browser-component evidence, not authenticated provider inference or native device acceptance. Native release evidence and actual deployment receipts are tracked separately.

## Production verification: 2026-11-30 19:02-19:08 UTC

[PR #109](https://github.com/frost831/poolens/pull/109) merged at `2cd32688057fe2426b06544ee47ed66788f89e2d`, and [master CI run 46490716645](https://github.com/frost831/poolens/actions/runs/46490716645) passed. Cloudflare production deployment `4f5481f4-c779-4ac3-af8a-6d52e29ce53c` serves that runtime source at https://app.splashlens.com and https://4f5481f4.poolens.pages.dev.

All five viewport consent and policy-link checks passed on production. The same synthetic, intercepted-request boundary applies: no real scan image was transmitted to a backend or provider. A separate live audit passed 32 app/site surfaces and 6 workflow checks, with no failures. See the adjacent production viewport results and smoke summary.

Live JavaScript and service-worker bytes match the canonical source exactly. The HTML also matches after newline normalization and removal of the single existing managed Cloudflare Insights beacon injected by the hosting layer. Fingerprints and the exact-source comparison receipt are saved alongside this note. Existing policy and support links are the PR #108 release, included in this deployed source.

This receipt qualifies the hosted web changes. It does not claim authenticated AI inference, a native purchase, physical camera acceptance, a signed iOS upload or a new App Review submission. Those require their separate native release evidence.
