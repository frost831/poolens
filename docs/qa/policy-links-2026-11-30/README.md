# In-app privacy and support links

The Counter screen now has a keyboard-accessible **Privacy & help** shortcut to a shared footer. Privacy, terms, support, and account/data deletion open the existing official HTTPS pages without requiring sign-in or a scan.

The change is limited to `index.html`. It adds no data collection, account action, payment path, policy text, native capability, or permission. The native wrapper already opens these existing HTTPS hosts externally. The privacy and deletion links retain the app origin; terms and support use the site's verified canonical routes.

## Candidate qualification: GO

- All 499 existing app tests passed, with zero failures or skips.
- Staged-public-output browser checks passed at 1440×1000, 390×844, 320×568, 844×390, and 768×1024.
- Keyboard Enter on the Counter shortcut reaches the footer; Tab reaches Privacy first. All four destinations were opened through actual links and rendered their public heading.
- Every link has a target of at least 44×44 CSS pixels. Links remain above the fixed bottom navigation; no horizontal overflow or browser page errors were observed.
- Desktop, phone, compact-phone, and landscape captures were inspected for wrapping, clipping, focus visibility, and product branding. The 320-pixel view wraps deletion onto a second row.
- All four official destination pages returned HTTP 200. No email, account deletion, purchase, authentication, or inference request was submitted by this check.

The adjacent PNGs and `results.json` are local static-candidate browser evidence. They are not native screenshots or a production-deployment receipt. Cloudflare preview/custom-domain verification and the native release evidence are recorded separately in the pull request and release receipts.

The official App Review Guidelines require an easily accessible in-app privacy-policy link: https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage
