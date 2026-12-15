# Legal text for production: replace the placeholder drafts

The app's **About**, **Terms & Conditions** and **Privacy Policy** screens load their text from
`GET /api/v1/legal/{about|terms|privacy-policy}`. On production these still return the built-in
draft (`isDraft: true`), which has placeholders like `[company legal name]` and `[support email]`.
Apple's reviewer will see them, so please save the real text **before the app is submitted**.

No deploy is needed. The text below is the same as https://lociapp.io/privacy and https://lociapp.io/terms.

## Files

| Page | API type | Body to send |
|---|---|---|
| Privacy Policy | `privacy-policy` | `privacy-policy.json` (readable copy: `privacy-policy.md`) |
| Terms & Conditions | `terms` | `terms.json` (readable copy: `terms.md`) |
| About | `about` | `about.json` (readable copy: `about.md`) |

## How to save them (admin login needed)

```sh
API=https://api.lociapp.io/api/v1
TOKEN=<an admin access token>

for t in privacy-policy terms about; do
  curl -sS -X PATCH "$API/admin/legal/$t" \
    -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" \
    --data-binary @"$t.json"
  echo
done
```

Run it from this folder. Each call should answer `200`.

## Check

```sh
for t in privacy-policy terms about; do
  curl -s "https://api.lociapp.io/api/v1/legal/$t" | grep -o '"isDraft":[a-z]*'
done
```

All three should print `"isDraft":false`. The response is cached for up to 5 minutes, so the app
may show the old text briefly.

## Notes

- Format: `# ` title, `## ` heading, `- ` list item, blank line between paragraphs.
- Don't use `<` or `>` in the text: the API stores them as `&gt;` / `&lt;`, and the app then shows
  those codes. The files use `→` instead (for example "Settings → Delete Account").
- Sending `{"content": ""}` restores the draft. Don't do that.
- Tested 8 Dec 2026 on a local backend: all three saved, and `GET` returned the text unchanged
  with `isDraft: false`.
