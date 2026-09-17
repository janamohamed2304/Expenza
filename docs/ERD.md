# ExpenseFlow — Entity Relationship Diagram

## Cardinality summary

- A user belongs to **at most one** team (`users.team_id`, nullable).
- A user may manage **many** teams (`teams.manager_id`, required, not unique).
- A team has **exactly one** manager.
- An expense has **exactly one** owner and **exactly one** category.
- An expense has **many** immutable events; the event log is the source of
  truth for who reviewed or reimbursed it, and when.
- An expense event has **at most one** actor — a `NULL` actor means the
  action was performed by the system (auto-approval).
- A notification always belongs to one user and one expense.

## Diagram

```mermaid
erDiagram
    USERS  ||--o{ EXPENSES       : "owns"
    USERS  ||--o{ NOTIFICATIONS  : "receives"
    USERS  ||--o{ EXPENSE_EVENTS : "acts as actor"
    USERS  }o--o| TEAMS          : "member of"
    USERS  ||--o{ TEAMS          : "manages"
    CATEGORIES ||--o{ EXPENSES       : "classifies"
    EXPENSES   ||--o{ EXPENSE_EVENTS : "has history"
    EXPENSES   ||--o{ NOTIFICATIONS  : "triggers"

    USERS {
        bigint   id PK
        string   name
        string   email UK "unique on LOWER(email)"
        string   password_digest
        integer  role "0 employee, 1 manager, 2 admin"
        boolean  active "default true"
        bigint   team_id FK "nullable — at most one team"
        datetime created_at
        datetime updated_at
    }

    TEAMS {
        bigint   id PK
        string   name UK "unique on LOWER(name)"
        bigint   manager_id FK "required, NOT unique"
        datetime created_at
        datetime updated_at
    }

    CATEGORIES {
        bigint   id PK
        string   name UK "unique on LOWER(name)"
        decimal  auto_approve_limit "12,2 — >= 0; 0 means never auto-approve"
        boolean  active "default true"
        datetime created_at
        datetime updated_at
    }

    EXPENSES {
        bigint   id PK
        bigint   user_id FK "owner"
        bigint   category_id FK
        string   title
        text     description "nullable"
        decimal  amount "12,2 — CHECK > 0 AND <= 100000"
        date     spent_on
        integer  status "0 draft, 1 submitted, 2 approved, 3 rejected, 4 reimbursed"
        datetime submitted_at "nullable — anchors the 90-day backdate rule"
        string   payment_reference "nullable — required at reimbursement"
        datetime created_at
        datetime updated_at
    }

    EXPENSE_EVENTS {
        bigint   id PK
        bigint   expense_id FK
        bigint   actor_id FK "nullable — NULL means system"
        string   from_state "nullable"
        string   to_state
        string   action "submit, approve, reject, reopen, reimburse, auto_approve"
        text     comment "nullable — required for reject"
        datetime created_at "no updated_at: append-only"
    }

    NOTIFICATIONS {
        bigint   id PK
        bigint   user_id FK "recipient"
        bigint   expense_id FK "required"
        string   event_type
        string   message
        datetime read_at "nullable — NULL means unread"
        datetime created_at
        datetime updated_at
    }
```

## Indexes

| Table | Index | Purpose |
|---|---|---|
| users | `LOWER(email)` unique | case-insensitive email uniqueness |
| users | `team_id` | find a team's members |
| teams | `LOWER(name)` unique | case-insensitive team-name uniqueness |
| teams | `manager_id` | find the teams a manager runs |
| categories | `LOWER(name)` unique | case-insensitive category-name uniqueness |
| expenses | `user_id, status` | "my expenses" filtered by status |
| expenses | `category_id` | category filter / report grouping |
| expenses | `status, spent_on` | review queue and date-range report |
| expense_events | `expense_id, created_at` | chronological history for one expense |
| notifications | `user_id, read_at` | a user's unread notifications |

Indexes are added only to enforce uniqueness or to support an expected query
pattern; filterable columns are also indexed as problem requirements.

## Constraints enforced in the database

```text
users.email            unique (case-insensitive)
teams.name             unique (case-insensitive)
categories.name        unique (case-insensitive)
categories             CHECK auto_approve_limit >= 0
expenses               CHECK amount > 0 AND amount <= 100000
all foreign keys       referential integrity
```

## State machine

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> submitted : submit (owner)
    submitted --> approved : approve (eligible reviewer)
    submitted --> approved : auto_approve (system, amount <= limit)
    submitted --> rejected : reject (eligible reviewer, comment required)
    rejected --> draft : reopen (owner)
    approved --> reimbursed : reimburse (admin, payment reference required)
    reimbursed --> [*]
```