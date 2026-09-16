# Database Verification Output

## 1. Migration Status

```text
database: expenza_development

 Status   Migration ID    Migration Name
--------------------------------------------------
   up     20260916151202  Create users
   up     20260916151253  Create teams
   up     20260916151659  Add team to users
   up     20260916151717  Create categories
   up     20260916151738  Create expenses
   up     20260916151803  Create expense events
   up     20260916151820  Create notifications
   up     20260916212416  Add deleted at to expenses
```

## 2. Database Tables

```text
List of relations
 Schema |         Name         | Type  |  Owner
--------+----------------------+-------+----------
 public | ar_internal_metadata | table | postgres
 public | categories           | table | postgres
 public | expense_events       | table | postgres
 public | expenses             | table | postgres
 public | notifications        | table | postgres
 public | schema_migrations    | table | postgres
 public | teams                | table | postgres
 public | users                | table | postgres
(8 rows)
```

## 3. Expenses Table Structure

```text
Column              | Type
--------------------+--------------------------------
id                  | bigint
user_id             | bigint
category_id         | bigint
title               | character varying
description         | text
amount              | numeric(12,2)
spent_on            | date
status              | integer
submitted_at        | timestamp(6) without time zone
payment_reference   | character varying
created_at          | timestamp(6) without time zone
updated_at          | timestamp(6) without time zone
deleted_at          | timestamp(6) without time zone
```

### Expenses Indexes

```text
expenses_pkey
index_expenses_on_category_id
index_expenses_on_status_and_spent_on
index_expenses_on_user_id
index_expenses_on_user_id_and_deleted_at
index_expenses_on_user_id_and_status
```

### Expenses Check Constraint

```text
expenses_amount_within_bounds
CHECK (amount > 0 AND amount <= 100000)
```

### Expenses Foreign Keys

```text
category_id → categories(id)
user_id     → users(id)
```

### Referenced By

```text
notifications.expense_id → expenses(id)
expense_events.expense_id → expenses(id)
```

## 4. Seeded Users

```text
[
  [1, "Amina Finance", "admin@expenseflow.test", "admin", true],
  [2, "Omar Finance", "admin2@expenseflow.test", "admin", true],
  [3, "Mona Manager", "manager@expenseflow.test", "manager", true],
  [4, "Karim Manager", "manager2@expenseflow.test", "manager", true],
  [5, "Eman Employee", "employee@expenseflow.test", "employee", true],
  [6, "Youssef Employee", "employee2@expenseflow.test", "employee", true],
  [7, "Sara Employee", "employee3@expenseflow.test", "employee", true],
  [8, "Nadia Employee", "employee4@expenseflow.test", "employee", true],
  [9, "Hassan Former", "inactive@expenseflow.test", "employee", false]
]
```

## 5. Seeded Teams

```text
[
  [1, "Engineering", 3],
  [2, "Operations", 3],
  [3, "Sales", 4]
]
```

## 6. Seeded Categories

```text
[
  [1, "Travel", 0.2e3, true],
  [2, "Meals", 0.5e2, true],
  [3, "Equipment", 0.0, true],
  [4, "Training", 0.1e3, true],
  [5, "Legacy Perks", 0.0, false]
]
```

## 7. Seeded Expenses

```text
[
  [1, "Mechanical keyboard", "draft", 0.18e3, nil],
  [2, "Standing desk converter", "submitted", 0.42e3, nil],
  [3, "Client lunch — Acme Corp", "approved", 0.385e2, nil],
  [4, "Taxi to airport", "approved", 0.64e3, nil],
  [5, "Hotel — Cairo conference", "reimbursed", 0.125e4, nil],
  [6, "Noise-cancelling headphones", "rejected", 0.89e3, nil],
  [7, "Advanced SQL course", "draft", 0.55e3, nil],
  [8, "Warehouse site visit", "submitted", 0.26e3, nil],
  [9, "Rails conference ticket", "submitted", 0.95e3, nil],
  [10, "Team offsite transport", "approved", 0.78e3, nil],
  [11, "Finance laptop upgrade", "submitted", 0.24e4, nil],
  [12, "Auditor dinner", "approved", 0.45e2, nil],
  [13, "Tax office trip", "reimbursed", 0.31e3, nil],
  [14, "Client visit — Alexandria", "submitted", 0.31e3, nil],
  [15, "Prospect coffee meeting", "approved", 0.22e2, nil],
  [16, "Cancelled trip to Aswan", "draft", 0.41e3, 2026-09-06 23:13:39.627968000 UTC +00:00]
]
```

## 8. Deleted Expense Verification

```text
Expense.deleted.pluck(:id, :title, :status, :deleted_at)

=> [
  [16, "Cancelled trip to Aswan", "draft",
   2026-09-06 23:13:39.627968000 UTC +00:00]
]
```

The deleted expense remains in the database with a non-null `deleted_at` value.

## 9. Expense Event History

```text
[
  [2, 5, "draft", "submitted", "submit"],
  [3, 5, "draft", "submitted", "submit"],
  [3, nil, "submitted", "approved", "auto_approve"],
  [4, 6, "draft", "submitted", "submit"],
  [4, 3, "submitted", "approved", "approve"],
  [5, 6, "draft", "submitted", "submit"],
  [5, 3, "submitted", "approved", "approve"],
  [5, 1, "approved", "reimbursed", "reimburse"],
  [6, 6, "draft", "submitted", "submit"],
  [6, 3, "submitted", "rejected", "reject"],
  [7, 6, "draft", "submitted", "submit"],
  [7, 3, "submitted", "rejected", "reject"],
  [7, 6, "rejected", "draft", "reopen"],
  [8, 8, "draft", "submitted", "submit"],
  [9, 3, "draft", "submitted", "submit"],
  [10, 3, "draft", "submitted", "submit"],
  [10, 1, "submitted", "approved", "approve"],
  [11, 1, "draft", "submitted", "submit"],
  [12, 2, "draft", "submitted", "submit"],
  [12, nil, "submitted", "approved", "auto_approve"],
  [13, 2, "draft", "submitted", "submit"],
  [13, 1, "submitted", "approved", "approve"],
  [13, 1, "approved", "reimbursed", "reimburse"],
  [14, 7, "draft", "submitted", "submit"],
  [15, 7, "draft", "submitted", "submit"],
  [15, nil, "submitted", "approved", "auto_approve"],
  [16, 5, "draft", "submitted", "submit"],
  [16, 3, "submitted", "rejected", "reject"],
  [16, 5, "rejected", "draft", "reopen"],
  [16, 5, "draft", "deleted", "delete"]
]
```

## 10. Seeded Notifications

```text
[
  [1, 5, 2, "submitted", "Your expense \"Standing desk converter\" was submitted for review."],
  [2, 5, 3, "submitted", "Your expense \"Client lunch — Acme Corp\" was submitted for review."],
  [3, 5, 3, "approved", "Your expense \"Client lunch — Acme Corp\" was approved."],
  [4, 6, 4, "submitted", "Your expense \"Taxi to airport\" was submitted for review."],
  [5, 6, 4, "approved", "Your expense \"Taxi to airport\" was approved."],
  [6, 6, 5, "submitted", "Your expense \"Hotel — Cairo conference\" was submitted for review."],
  [7, 6, 5, "approved", "Your expense \"Hotel — Cairo conference\" was approved."],
  [8, 6, 5, "reimbursed", "Your expense \"Hotel — Cairo conference\" was reimbursed."],
  [9, 6, 6, "submitted", "Your expense \"Noise-cancelling headphones\" was submitted for review."],
  [10, 6, 6, "rejected", "Your expense \"Noise-cancelling headphones\" was rejected."],
  [11, 6, 7, "submitted", "Your expense \"Advanced SQL course\" was submitted for review."],
  [12, 6, 7, "rejected", "Your expense \"Advanced SQL course\" was rejected."],
  [13, 6, 7, "draft", "Your expense \"Advanced SQL course\" was reopened as a draft."],
  [14, 8, 8, "submitted", "Your expense \"Warehouse site visit\" was submitted for review."],
  [15, 3, 9, "submitted", "Your expense \"Rails conference ticket\" was submitted for review."],
  [16, 3, 10, "submitted", "Your expense \"Team offsite transport\" was submitted for review."],
  [17, 3, 10, "approved", "Your expense \"Team offsite transport\" was approved."],
  [18, 1, 11, "submitted", "Your expense \"Finance laptop upgrade\" was submitted for review."],
  [19, 2, 12, "submitted", "Your expense \"Auditor dinner\" was submitted for review."],
  [20, 2, 12, "approved", "Your expense \"Auditor dinner\" was approved."],
  [21, 2, 13, "submitted", "Your expense \"Tax office trip\" was submitted for review."],
  [22, 2, 13, "approved", "Your expense \"Tax office trip\" was approved."],
  [23, 2, 13, "reimbursed", "Your expense \"Tax office trip\" was reimbursed."],
  [24, 7, 14, "submitted", "Your expense \"Client visit — Alexandria\" was submitted for review."],
  [25, 7, 15, "submitted", "Your expense \"Prospect coffee meeting\" was submitted for review."],
  [26, 7, 15, "approved", "Your expense \"Prospect coffee meeting\" was approved."],
  [27, 5, 16, "submitted", "Your expense \"Cancelled trip to Aswan\" was submitted for review."],
  [28, 5, 16, "rejected", "Your expense \"Cancelled trip to Aswan\" was rejected."],
  [29, 5, 16, "draft", "Your expense \"Cancelled trip to Aswan\" was reopened as a draft."]
]
```

## 11. Verification Summary

```text
✓ All migrations are up
✓ All required database tables exist
✓ Expenses table contains deleted_at
✓ Soft-delete index exists
✓ Foreign keys are present
✓ Amount CHECK constraint is present
✓ Users seeded correctly
✓ Teams seeded correctly
✓ Categories seeded correctly
✓ Expenses seeded correctly
✓ Expense events seeded correctly
✓ Notifications seeded correctly
✓ Deleted draft expense exists
✓ Deleted expense remains in the database
✓ Deleted expense history is preserved
```

