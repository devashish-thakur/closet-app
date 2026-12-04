# Fitted's website

The public website for Fitted: a home page (`index.html`) and the privacy policy
(`privacy.html`). It is what you give an affiliate network such as Cuelinks as your website, and
the privacy policy link the Play Store and the App Store ask for.

It is plain HTML and CSS with no build step, cookies or analytics. The fonts are the app's own
(Inter and Space Grotesk, trimmed to Latin and ₹), served from `fonts/`. The pictures in
`screens/` are screenshots of the app's sample closet.

## Publishing it

`.github/workflows/feed.yml` publishes it on the repository's GitHub Pages together with the
shop's daily feed, whenever a file in this folder changes and once a day:

- `https://<owner>.github.io/<repo>/`: the home page
- `https://<owner>.github.io/<repo>/privacy.html`: the privacy policy

1. Put the repository on GitHub and turn on Pages: *Settings → Pages → Source: GitHub Actions*.
2. Add two repository **variables** (not secrets: they are shown on the site) under *Settings →
   Secrets and variables → Actions → Variables*:
   - `CONTACT_EMAIL`: the address people write to. Use one you are happy to have public.
   - `OWNER_NAME`: the person or company that makes Fitted, as you want it shown.

   The pages hold `{{CONTACT_EMAIL}}` and `{{OWNER_NAME}}` in their place, and the workflow fills
   them in. Until they are set, the run warns and the pages show the placeholders.
3. Run it: *Actions → feed → Run workflow*.

For your own domain (for example `fitted.in`), add it under *Settings → Pages → Custom domain*.

## Before you rely on the privacy policy

- **Have it reviewed.** It was written from what the app's code does as of 4 December 2026: no
  account, everything on the device, Open-Meteo for the weather, affiliate links for the shop.
  It is not legal advice. India's DPDP Act 2023 and the stores' and networks' own terms may ask for
  more.
- **Keep it true.** If the app starts sending anything anywhere (an account, analytics, crash
  reports, a server), the policy must change first, along with its date.
- **Link it from the app stores**: the Play Console's *App content → Privacy policy* and App
  Store Connect's *App Privacy* both take this page's address.

To look at it on your computer:

```bash
python3 -m http.server 8000 --directory website
```
