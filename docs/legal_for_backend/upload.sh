#!/bin/bash
# Saves the 3 legal texts (privacy-policy, terms, about) on the live server.
# Asks for an ADMIN email and password; nothing is stored.
set -e
cd "$(dirname "$0")"
API=https://api.lociapp.io/api/v1

read -p "Admin email: " EMAIL
read -s -p "Admin password: " PASS; echo

TOKEN=$(EMAIL="$EMAIL" PASS="$PASS" python3 -c '
import json, os, urllib.request
req = urllib.request.Request("'"$API"'/auth/login",
    data=json.dumps({"email": os.environ["EMAIL"], "password": os.environ["PASS"]}).encode(),
    headers={"content-type": "application/json"}, method="POST")
try:
    d = json.load(urllib.request.urlopen(req)).get("data") or {}
except Exception as e:
    print("ERR"); raise SystemExit
print(d.get("accessToken") or (d.get("tokens") or {}).get("accessToken") or "ERR")
')
unset PASS
if [ "$TOKEN" = "ERR" ] || [ -z "$TOKEN" ]; then echo "Login failed. Check the email/password."; exit 1; fi
echo "Logged in."

for t in privacy-policy terms about; do
  code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$API/admin/legal/$t" \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
    --data-binary @"$t.json")
  if [ "$code" = "200" ]; then echo "$t: saved"
  elif [ "$code" = "403" ]; then echo "$t: this account is not an admin"; exit 1
  else echo "$t: failed ($code)"; fi
done

echo "Check (should all say False):"
for t in privacy-policy terms about; do
  printf "%s: isDraft=" "$t"
  curl -s "$API/legal/$t" | python3 -c 'import json,sys; d=json.load(sys.stdin); print((d.get("data") or d).get("isDraft"))'
done
