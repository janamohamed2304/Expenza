#!/usr/bin/env bash
set -e
BASE="http://localhost:3000/api/v1"
TODAY=$(date -I)

login() {
  curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"Password123!\"}" | jq -r '.access_token'
}

echo "== Logging in as every demo role =="
EMP_TOKEN=$(login employee@expenseflow.test)      # Eman, Engineering
EMP2_TOKEN=$(login employee2@expenseflow.test)    # Youssef, Engineering
SALES_TOKEN=$(login employee3@expenseflow.test)   # Sara, Sales — different team entirely
MANAGER_TOKEN=$(login manager@expenseflow.test)   # Mona, manages Engineering + Operations
MANAGER2_TOKEN=$(login manager2@expenseflow.test) # Karim, manages Sales
ADMIN_TOKEN=$(login admin@expenseflow.test)
ADMIN2_TOKEN=$(login admin2@expenseflow.test)

auth() { echo "-H \"Authorization: Bearer $1\""; }
status_of() { curl -s -o /dev/null -w "%{http_code}" "$@"; }

echo
echo "===================================================================="
echo "SCENARIO 1: employee expense, over auto-approve limit -> needs review"
echo "===================================================================="

EXP1=$(curl -s -X POST "$BASE/expenses" -H "Authorization: Bearer $EMP_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"expense\":{\"title\":\"Team lunch\",\"amount\":75.00,\"category_id\":2,\"spent_on\":\"$TODAY\"}}" \
  | jq -r '.id')
echo "Created draft #$EXP1 (Eman, Meals, \$75 — over the \$50 auto-approve limit)"

echo "-> submit as owner (Eman)"
curl -s -X PATCH "$BASE/expenses/$EXP1/submit" -H "Authorization: Bearer $EMP_TOKEN" | jq '.status'

echo "-> unrelated employee (Sara, different team) tries to approve -> expect 403"
status_of -X PATCH "$BASE/expenses/$EXP1/approve" -H "Authorization: Bearer $SALES_TOKEN"; echo

echo "-> wrong manager (Karim, manages Sales not Engineering) tries to approve -> expect 403"
status_of -X PATCH "$BASE/expenses/$EXP1/approve" -H "Authorization: Bearer $MANAGER2_TOKEN"; echo

echo "-> correct manager (Mona, manages Eman's team) approves -> expect approved"
curl -s -X PATCH "$BASE/expenses/$EXP1/approve" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" -d '{"comment":"Looks good"}' | jq '.status'

echo "-> manager tries to reimburse (not admin) -> expect 403"
status_of -X PATCH "$BASE/expenses/$EXP1/reimburse" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" -d '{"payment_reference":"PAY-X"}'; echo

echo "-> admin reimburses -> expect reimbursed"
curl -s -X PATCH "$BASE/expenses/$EXP1/reimburse" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" -d '{"payment_reference":"PAY-TEST-001"}' | jq '.status, .payment_reference'

echo "-> try to reimburse again -> expect 422 (already reimbursed, not approved)"
status_of -X PATCH "$BASE/expenses/$EXP1/reimburse" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" -d '{"payment_reference":"PAY-DUPLICATE"}'; echo

echo
echo "===================================================================="
echo "SCENARIO 2: small expense, within auto-approve limit"
echo "===================================================================="

EXP2=$(curl -s -X POST "$BASE/expenses" -H "Authorization: Bearer $EMP2_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"expense\":{\"title\":\"Coffee with client\",\"amount\":20.00,\"category_id\":2,\"spent_on\":\"$TODAY\"}}" \
  | jq -r '.id')
echo "Created draft #$EXP2 (Youssef, Meals, \$20 — under the \$50 limit)"

echo "-> submit -> expect immediate auto-approval, no manager action needed"
curl -s -X PATCH "$BASE/expenses/$EXP2/submit" -H "Authorization: Bearer $EMP2_TOKEN" \
  | jq '.status, .history[-1].action, .history[-1].actor'

echo
echo "===================================================================="
echo "SCENARIO 3: manager's own expense -> reviewed by admin, not by the manager"
echo "===================================================================="

MGR_EXP=$(curl -s -X POST "$BASE/expenses" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"expense\":{\"title\":\"Conference ticket\",\"amount\":900.00,\"category_id\":4,\"spent_on\":\"$TODAY\"}}" \
  | jq -r '.id')
curl -s -X PATCH "$BASE/expenses/$MGR_EXP/submit" -H "Authorization: Bearer $MANAGER_TOKEN" > /dev/null
echo "Created + submitted #$MGR_EXP (Mona's own expense)"

echo "-> Mona tries to approve her own expense -> expect 403"
status_of -X PATCH "$BASE/expenses/$MGR_EXP/approve" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" -d '{}'; echo

echo "-> another manager (Karim) tries to approve -> expect 403 (not admin)"
status_of -X PATCH "$BASE/expenses/$MGR_EXP/approve" -H "Authorization: Bearer $MANAGER2_TOKEN" \
  -H "Content-Type: application/json" -d '{}'; echo

echo "-> admin approves -> expect approved"
curl -s -X PATCH "$BASE/expenses/$MGR_EXP/approve" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" -d '{"comment":"Approved by finance"}' | jq '.status'

echo
echo "===================================================================="
echo "SCENARIO 4: admin's own expense -> reviewed by a DIFFERENT admin"
echo "===================================================================="

ADMIN_EXP=$(curl -s -X POST "$BASE/expenses" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"expense\":{\"title\":\"Laptop upgrade\",\"amount\":2400.00,\"category_id\":3,\"spent_on\":\"$TODAY\"}}" \
  | jq -r '.id')
curl -s -X PATCH "$BASE/expenses/$ADMIN_EXP/submit" -H "Authorization: Bearer $ADMIN_TOKEN" > /dev/null
echo "Created + submitted #$ADMIN_EXP (admin's own expense)"

echo "-> same admin tries to approve their own expense -> expect 403"
status_of -X PATCH "$BASE/expenses/$ADMIN_EXP/approve" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" -d '{}'; echo

echo "-> a different admin approves -> expect approved"
curl -s -X PATCH "$BASE/expenses/$ADMIN_EXP/approve" -H "Authorization: Bearer $ADMIN2_TOKEN" \
  -H "Content-Type: application/json" -d '{"comment":"Approved"}' | jq '.status'

echo
echo "===================================================================="
echo "SCENARIO 5: rejection requires a comment, then reopen -> resubmit"
echo "===================================================================="

EXP3=$(curl -s -X POST "$BASE/expenses" -H "Authorization: Bearer $EMP_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"expense\":{\"title\":\"Noise headphones\",\"amount\":300.00,\"category_id\":3,\"spent_on\":\"$TODAY\"}}" \
  | jq -r '.id')
curl -s -X PATCH "$BASE/expenses/$EXP3/submit" -H "Authorization: Bearer $EMP_TOKEN" > /dev/null
echo "Created + submitted #$EXP3"

echo "-> manager rejects WITHOUT a comment -> expect 422"
curl -s -X PATCH "$BASE/expenses/$EXP3/reject" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" -d '{}' | jq

echo "-> manager rejects WITH a comment -> expect rejected"
curl -s -X PATCH "$BASE/expenses/$EXP3/reject" -H "Authorization: Bearer $MANAGER_TOKEN" \
  -H "Content-Type: application/json" -d '{"comment":"Not covered by policy"}' | jq '.status'

echo "-> someone else (not the owner) tries to reopen -> expect 403"
status_of -X PATCH "$BASE/expenses/$EXP3/reopen" -H "Authorization: Bearer $MANAGER_TOKEN"; echo

echo "-> owner reopens -> expect draft"
curl -s -X PATCH "$BASE/expenses/$EXP3/reopen" -H "Authorization: Bearer $EMP_TOKEN" | jq '.status'

echo
echo "===================================================================="
echo "SCENARIO 6: draft editing, deletion, and visibility"
echo "===================================================================="

echo "-> owner edits the reopened draft"
curl -s -X PATCH "$BASE/expenses/$EXP3" -H "Authorization: Bearer $EMP_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"expense":{"title":"Noise headphones (with receipt attached)"}}' | jq '.title'

echo "-> owner deletes the draft -> expect 204"
status_of -X DELETE "$BASE/expenses/$EXP3" -H "Authorization: Bearer $EMP_TOKEN"; echo

echo "-> deleted expense no longer appears in the owner's index"
curl -s "$BASE/expenses" -H "Authorization: Bearer $EMP_TOKEN" \
  | jq --argjson id "$EXP3" '.expenses | map(select(.id == $id)) | length'
echo "(expect 0 above)"

echo
echo "===================================================================="
echo "SCENARIO 7: review queues per role"
echo "===================================================================="

echo "-> Mona's review queue (should include only her Engineering/Operations team's submitted expenses)"
curl -s "$BASE/expenses/review_queue" -H "Authorization: Bearer $MANAGER_TOKEN" \
  | jq '.expenses[] | {id, title, status, user}'

echo "-> Admin's review queue (should include manager/admin owners only)"
curl -s "$BASE/expenses/review_queue" -H "Authorization: Bearer $ADMIN_TOKEN" \
  | jq '.expenses[] | {id, title, status, user}'

echo
echo "===================================================================="
echo "SCENARIO 8: cross-team visibility isolation"
echo "===================================================================="

echo "-> Sara (Sales) tries to view Eman's expense directly by id -> expect 404 (not 403 — no leakage)"
status_of "$BASE/expenses/$EXP1" -H "Authorization: Bearer $SALES_TOKEN"; echo

echo
echo "All scenarios complete."