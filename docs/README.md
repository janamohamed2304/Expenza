# ExpenseFlow

Team Expense Reimbursement Platform — take-home submission.

Employees submit expenses, managers review their team's expenses, and admins (finance) reimburse
approved ones and run reports. Full stack: Ruby on Rails API + PostgreSQL + React/TypeScript.

---

## Setup & run instructions

Requires Docker and Docker Compose. From the repo root:

```bash
docker compose up --build
```

This builds and starts all three services, prepares the database, and seeds demo data
automatically.

- **Frontend:** http://localhost:5173
- **Backend API:** http://localhost:3000/api/v1

To start the database to a clean seeded state at any point:

```bash
docker compose exec backend bin/rails db:drop db:create db:migrate db:seed
```

## Demo credentials

All passwords: `Password123!`

| Email | Role | Team |
|---|---|---|
| admin@expenseflow.test | Admin | — |
| admin2@expenseflow.test | Admin | — |
| manager@expenseflow.test | Manager | Engineering *(also manages Operations)* |
| manager2@expenseflow.test | Manager | Sales |
| employee@expenseflow.test | Employee | Engineering |
| employee2@expenseflow.test | Employee | Engineering |
| employee3@expenseflow.test | Employee | Sales |
| employee4@expenseflow.test | Employee | Operations |
| inactive@expenseflow.test | Employee (deactivated) | Engineering |

Seeded category IDs: `Travel=1, Meals=2, Equipment=3, Training=4, Legacy Perks=5`.

---

## Overview of approach

**Backend** — Rails API mode, PostgreSQL. The expense workflow (`draft → submitted → approved →
reimbursed`, with `rejected → draft` reopen) is implemented as service objects under
`app/services/expenses/` (`Submit`, `Approve`, `Reject`, `Reopen`, `Reimburse`, `DeleteDraft`),
each wrapping its transition, validation, `ExpenseEvent` history write, and owner `Notification`
in one transaction. Every state change is auditable: `expense_events` is an append-only table
(no update/destroy) recording who did what, when, and why.

Authorization is role-based (`employee`/`manager`/`admin`) via a `require_role!` helper, plus
row-level checks like `Expense#eligible_reviewer?` (nobody reviews their own expense; an
employee's expense is reviewed by their team's manager; a manager's or admin's own expense is
reviewed only by a *different* admin). Every expense lookup is scoped through
`Expense.visible_to(current_user)` before any action runs, so a user who can't see an expense gets
a `404`, never a `403` — no leaking which IDs exist outside their visibility.

Authentication is JWT access tokens (30 min) plus rotating refresh tokens (7 days, httpOnly
cookie, reuse detection) — see the dedicated section below.

**Frontend** — React + TypeScript (Vite), covering every required screen: login, my expenses
(filters/sort/pagination), expense form (create/edit drafts), expense detail (all fields, history
timeline, role-appropriate actions), review queue, and the admin screen (mark reimbursed +
report). The access token lives in memory only; the frontend silently calls `/auth/refresh` on
load to restore a session from the httpOnly cookie. Action buttons on the expense detail page are
a UX convenience based on role/status — the backend is the real authorization boundary, and a
denied action surfaces the server's message inline.

### Authentication approach

Two tokens, different lifetimes, each doing one job:

- **Access token** — JWT (HS256), 30-minute expiry, sent as `Authorization: Bearer <token>`, kept
  in memory only on the frontend (never `localStorage`) — verified statelessly on every request.
- **Refresh token** — opaque random value, 7-day expiry, stored server-side only as a SHA-256
  digest, delivered as an `httpOnly`, `SameSite=Lax` cookie scoped to `/api/v1/auth` so
  client-side JavaScript can never read it.

Every refresh rotates the token and revokes the one just used. If an already-revoked refresh
token is ever presented again (a stolen/replayed token), every active session for that user is
revoked at once. Logout revokes the refresh token and denylists the current access token's `jti`
so it stops working immediately rather than at its natural expiry. Deactivation is checked on
every request and every refresh, independent of token validity.

---

## Assumptions made where the spec was unclear

- A manager may manage more than one team; a user belongs to at most one team (admins typically
  belong to none).
- The 90-day back-dating rule is checked against `submitted_at` (set at submission time), not
  `spent_on` itself.
- Draft deletion is a **soft** delete (`deleted_at`), not a hard delete — a reopened, rejected
  draft can already carry event history, and history must never be destroyed. This mirrors the
  spec's own "users are deactivated, not deleted" pattern. The `DELETE` endpoint still returns
  `204`; there's no restore endpoint.
- A category with any expenses against it can't be deleted — only deactivated. Inactive categories
  are rejected for *new* expenses but a category already on an existing draft stays selectable
  until changed.
- `GET /api/v1/categories` is intentionally **not** admin-gated, since every role needs it to
  populate the expense form; only creating/editing categories requires admin.
- User deactivation is its own endpoint (`PATCH /users/:id/deactivate`) rather than a field on the
  general update, so it's always an explicit, auditable action.
- The report (`GET /reports/summary`) groups by the month of `spent_on`, not `submitted_at` — it's
  a spending report, not a workflow-throughput report. "Approved" and "reimbursed" are
  current-state buckets, so an expense that moved from approved to reimbursed counts once, under
  reimbursed, not both. Rejected/draft/submitted expenses are excluded, matching the spec's
  wording.

---

## Known limitations & what I'll do with my buffer time till 12 pm 17/9

- **No automated test suite** — the backend was verified with a comprehensive manual curl script
  (covering every role combination and edge case) and the frontend was tested manually end to
  end. With more time: RSpec request specs for every endpoint and role combination, plus frontend
  component tests.
- **No formal API documentation** (`docs/API.md` / OpenAPI) — endpoints are implemented and
  tested but not written up in a reference doc yet.
- **Expired `refresh_tokens`/`revoked_tokens` rows aren't purged automatically** — a scheduled
  cleanup job (e.g. a recurring Rails task) would keep those tables from growing unbounded.
- **Bonus item two-level approval (manager then admin above a configurable
  amount) and CSV export of the report.** 
- **No Admin Management Dasboard for Users, Catgories and Teams (APIS Only)**

## Demo Screens

### Admin Management Screen

![Admin Management Screen](./Demo_Admin_Mnagement_Screen.png)

### Employee Screen

![Employee Screen](./Demo_Employee_Screen.png)

### Manager Screen

![Manager Screen](./Demo_Manager_Screen.png)

