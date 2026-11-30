# Keep code entry readable with the touch keyboard

Actual iPhone 17 simulator captures on native source `8e254b0` and hosted source `2cd3268` showed the native accessory covering E05 in landscape and the sticky app header overlapping the field after returning to portrait. The original anonymous captures are included. Their source artifact was downloaded and verified against SHA-256 `7505763084e8c0f5ec3503c3242d3ca07c37369125387b01b68ed1af3c4c8119`.

While a touch-screen code-search field is focused, the hosted app now temporarily removes its header, language strip and introductory hero from layout and uses a single search pane. It aligns the existing input near the visible viewport's top, including a panned visual viewport. Resize/orientation settling is bounded and does not rewrite the value, replace the input, or call focus again. Blur, leaving the tab and page exit restore normal layout. Ordinary result scrolling does not continually recenter the page. Desktop focus keeps its normal layout.

Validation:

- All 511 app tests passed, with zero failures or skips.
- Three new browser cases cover both landscape widths, portrait and panned viewport transitions, retained E05 and focus, clear-search refocus, blur/tab restoration, and unchanged desktop chrome.
- The included browser image uses a simulated keyboard obstruction. It is component evidence, not a native acceptance image or an App Store screenshot.
- The app-script URL and service-worker cache advance together to `20261130-code-search-keyboard` / `splashlens-v78-code-search-keyboard`; existing exact-version guards are updated without relaxing them.

The real native settled-keyboard check must run against the deployed HTML/JS/SW fingerprints before the build-20 release gate is closed. Native source, archive, signing, account data, backend handlers, pricing and permissions are unchanged by this hosted correction.

The same three browser checks can use a deployed app by setting `SPLASHLENS_CODE_SEARCH_BASE` to its preview or production origin. They still block API calls and external origins; this does not invoke AI analysis, verification messages, checkout or account actions.
