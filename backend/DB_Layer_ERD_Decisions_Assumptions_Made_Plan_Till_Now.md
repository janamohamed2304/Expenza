# ExpenseFlow

Team Expense Reimbursement Platform — Full-Stack Take-Home Assessment (Intern & Junior Software Engineer, TrianglZ).

This README tracks the actual state of the project as it's being built, so it can be dropped into
Claude memory / project knowledge and picked up again later without re-explaining context.

---

## 1. Stack & versions (as finalized)

| Layer      | Choice                              |
|------------|--------------------------------------|
| Backend    | Ruby on Rails (API mode) — `ruby:3.4.10-slim` |
| Frontend   | React (Vite) — `node:20-bookworm-slim` |
| Database   | PostgreSQL 16                        |
| Container  | Docker Compose (single `docker compose up`) |

Database name: **`expenza`** (`expenza_development`, `expenza_test`, `expenza_production`).

---

## 2. Repository & branching strategy

```
main       → always-deployable skeleton; only receives merges from develop (or hotfixes)
develop    → integration branch; all feature branches merge here first
feature/*  → one branch per functional slice
```

**Completed branches merged into `develop` so far:**
- `feature/backend-init` — bare Rails API app
- `feature/frontend-init` — bare Vite React app
- `feature/db-schema` — migrations, models, seed data, ERD (this document covers it in full)

**Not started yet:** `feature/auth` (next up).

---

## 3. Docker setup

### `backend/Dockerfile`
```dockerfile
FROM ruby:3.4.10-slim

WORKDIR /app

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
    build-essential \
    libpq-dev \
    postgresql-client \
    && rm -rf /var/lib/apt/lists/*

COPY Gemfile Gemfile.lock ./
RUN bundle install
COPY . .

EXPOSE 3000
CMD ["bash", "-c", "bin/rails db:prepare && bin/rails db:seed && bin/rails server -b 0.0.0.0"]
```

### `frontend/Dockerfile`
```dockerfile
FROM node:20-bookworm-slim

WORKDIR /app

COPY package*.json ./
RUN npm install
COPY . .

EXPOSE 5173
CMD ["npm", "run", "dev", "--", "--host", "0.0.0.0"]
```

### `docker-compose.yml` (repo root)
```yaml
services:
  db:
    image: postgres:16
    restart: unless-stopped
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
    volumes:
      - db_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5

  backend:
    build: ./backend
    depends_on:
      db:
        condition: service_healthy
    environment:
      RAILS_ENV: development
      DB_HOST: db
      DB_USERNAME: postgres
      DB_PASSWORD: postgres
      FRONTEND_ORIGIN: http://localhost:5173
    ports:
      - "3000:3000"
    volumes:
      - ./backend:/app

  frontend:
    build: ./frontend
    depends_on:
      - backend
    environment:
      VITE_API_URL: http://localhost:3000/api/v1
    ports:
      - "5173:5173"
    volumes:
      - ./frontend:/app
      - /app/node_modules

volumes:
  db_data:
```

### `backend/config/database.yml`
```yaml
default: &default
  adapter: postgresql
  encoding: unicode
  host: <%= ENV.fetch("DB_HOST") { "db" } %>
  username: <%= ENV.fetch("DB_USERNAME") { "postgres" } %>
  password: <%= ENV.fetch("DB_PASSWORD") { "postgres" } %>
  pool: <%= ENV.fetch("RAILS_MAX_THREADS") { 5 } %>

development:
  <<: *default
  database: expenza_development

test:
  <<: *default
  database: expenza_test

production:
  <<: *default
  database: expenza_production
```

### How to run
```bash
docker compose up --build
```
- Backend API: `http://localhost:3000/api/v1`
- Frontend: `http://localhost:5173`

To reset the database from scratch during development (seed data is not
designed to be rebuilt in place — see §7):
```bash
docker compose exec backend bin/rails db:drop db:create db:migrate db:seed
```

---

## 4. Database schema — finalized

Gems required for this layer:
```ruby
gem 'bcrypt', '~> 3.1.7'   # has_secure_password
gem 'kaminari'             # pagination (used from the listing endpoints onward)
```

### 4.1 Tables, in migration order

The user/team relationship is circular (`teams.manager_id → users`, `users.team_id → teams`),
so `team_id` is added to `users` in its own migration after both tables exist.

```
1. CreateUsers
2. CreateTeams
3. AddTeamToUsers
4. CreateCategories
5. CreateExpenses
6. CreateExpenseEvents
7. CreateNotifications
8. AddDeletedAtToExpenses   ← added for the soft-delete decision, see §6
```

### 4.2 Final columns per table

```text
users
-----
id
name
email                 (unique, case-insensitive)
password_digest
role                  (0 employee, 1 manager, 2 admin)
active                (default true)
team_id               (nullable — at most one team)
timestamps

teams
-----
id
name                  (unique, case-insensitive)
manager_id            (required, NOT unique — a manager may run several teams)
timestamps

categories
----------
id
name                  (unique, case-insensitive)
auto_approve_limit    (decimal 12,2, >= 0; 0 = never auto-approves)
active
timestamps

expenses
--------
id
user_id               (owner)
category_id
title
description           (nullable)
amount                (decimal 12,2, CHECK > 0 AND <= 100000)
spent_on
status                (0 draft, 1 submitted, 2 approved, 3 rejected, 4 reimbursed)
submitted_at          (nullable — anchors the 90-day backdate rule)
payment_reference     (nullable — required at reimbursement)
deleted_at            (nullable — NULL = live; set = owner deleted the draft)
timestamps

expense_events        (append-only, no updated_at)
--------------
id
expense_id
actor_id              (nullable — NULL = system action)
from_state            (nullable — first event has no prior state)
to_state
action                (submit, approve, reject, reopen, reimburse, auto_approve, delete)
comment                (nullable — required for reject, at the workflow layer)
created_at

notifications
-------------
id
user_id               (recipient)
expense_id            (required)
event_type
message
read_at               (nullable — NULL = unread)
timestamps
```

### 4.3 Indexes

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
| expenses | `user_id, deleted_at` | exclude soft-deleted rows from a user's lists |
| expense_events | `expense_id, created_at` | chronological history for one expense |
| notifications | `user_id, read_at` | a user's unread notifications |

Indexing philosophy: only added to enforce uniqueness or support an actual expected query — not
applied automatically to every filterable column. `role` and `active` on `users`, and `active` on
`categories`, were deliberately left unindexed.

### 4.4 Database-level vs application/workflow-level rules

**Enforced in the database** (structural invariants):
```text
NOT NULL constraints, foreign keys
Case-insensitive unique email / team name / category name
amount > 0 AND amount <= 100,000 (CHECK constraint)
auto_approve_limit >= 0 (CHECK constraint)
```

**Enforced at the application/model/workflow level** (state- or role-dependent):
```text
Inactive users cannot log in
Manager must have the manager role (and be active, on team creation)
Inactive category cannot be used for a new expense
Only owner can edit/delete a draft
Only eligible reviewer can approve/reject; nobody reviews their own expense
Rejected -> Draft only by the owner
Approved -> Reimbursed only by admin, payment reference required
Rejected review requires a comment
spent_on cannot be more than 90 days before submitted_at
Auto-approval when amount <= category.auto_approve_limit
```

---

## 5. Models — finalized

### `app/models/user.rb`
```ruby
class User < ApplicationRecord
  has_secure_password

  ROLES = %w[employee manager admin].freeze

  enum :role, { employee: 0, manager: 1, admin: 2 }

  belongs_to :team, optional: true

  has_many :managed_teams,
           class_name: 'Team',
           foreign_key: :manager_id,
           dependent: :restrict_with_error

  has_many :expenses,      dependent: :restrict_with_error
  has_many :notifications, dependent: :destroy
  has_many :expense_events,
           foreign_key: :actor_id,
           dependent: :restrict_with_error

  validates :name, presence: true, length: { maximum: 120 }
  validates :email, presence: true,
                    format: { with: URI::MailTo::EMAIL_REGEXP },
                    uniqueness: { case_sensitive: false }
  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :role, presence: true

  before_save :normalize_email

  scope :active, -> { where(active: true) }
  scope :inactive, -> { where(active: false) }

  def deactivate!
    update!(active: false)
  end

  def reviewer_role?
    manager? || admin?
  end

  private

  def normalize_email
    self.email = email.to_s.downcase.strip
  end
end
```

> A user **belongs to at most one** team as a member (`team_id`), but **may manage many** teams
> (`managed_teams`, since `teams.manager_id` is not unique). These are intentionally different
> associations.

### `app/models/team.rb`
```ruby
class Team < ApplicationRecord
  belongs_to :manager, class_name: 'User'

  has_many :members,
           class_name: 'User',
           foreign_key: :team_id,
           dependent: :nullify

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  validate :manager_must_have_manager_role
  validate :manager_must_be_active, on: :create

  private

  def manager_must_have_manager_role
    return if manager.nil?
    errors.add(:manager, 'must be a user with the manager role') unless manager.manager?
  end

  def manager_must_be_active
    return if manager.nil?
    errors.add(:manager, 'must be an active user') unless manager.active?
  end
end
```

> Deleting a team **nullifies** member `team_id`s rather than destroying users. The active-manager
> rule is checked only `on: :create` — an existing team is not auto-invalidated if its manager is
> later deactivated (not required by the spec, so not added).

### `app/models/category.rb`
```ruby
class Category < ApplicationRecord
  has_many :expenses, dependent: :restrict_with_error

  validates :name,
            presence: true,
            length: { maximum: 80 },
            uniqueness: { case_sensitive: false }

  validates :auto_approve_limit,
            presence: true,
            numericality: { greater_than_or_equal_to: 0 }

  before_save :normalize_name

  scope :active, -> { where(active: true) }

  def auto_approves?(amount)
    auto_approve_limit.positive? && amount <= auto_approve_limit
  end

  private

  def normalize_name
    self.name = name.to_s.strip
  end
end
```

> No upper bound on `auto_approve_limit` — the 100,000 ceiling belongs to `Expense#amount`, not to
> the category's approval threshold.

### `app/models/expense.rb`
```ruby
class Expense < ApplicationRecord
  MAX_AMOUNT        = 100_000
  MAX_BACKDATE_DAYS = 90

  TRANSITIONS = {
    'draft'      => %w[submitted],
    'submitted'  => %w[approved rejected],
    'approved'   => %w[reimbursed],
    'rejected'   => %w[draft],
    'reimbursed' => []
  }.freeze

  enum :status, {
    draft: 0, submitted: 1, approved: 2, rejected: 3, reimbursed: 4
  }

  belongs_to :user
  belongs_to :category

  has_many :expense_events,
           -> { order(created_at: :asc) },
           dependent: :restrict_with_error

  has_many :notifications, dependent: :restrict_with_error

  validates :title, presence: true, length: { maximum: 140 }
  validates :description, length: { maximum: 2000 }, allow_blank: true
  validates :amount,
            presence: true,
            numericality: { greater_than: 0, less_than_or_equal_to: MAX_AMOUNT }
  validates :spent_on, presence: true

  validate :spent_on_not_in_future
  validate :category_must_be_active, on: :create
  validate :category_must_be_active_if_changed, on: :update

  scope :kept,    -> { where(deleted_at: nil) }
  scope :deleted, -> { where.not(deleted_at: nil) }

  scope :with_status,   ->(status) { where(status: status) if status.present? }
  scope :with_category, ->(id)     { where(category_id: id) if id.present? }
  scope :spent_from,    ->(date)   { where(spent_on: date..) if date.present? }
  scope :spent_until,   ->(date)   { where(spent_on: ..date) if date.present? }

  scope :awaiting_review, -> { kept.where(status: :submitted) }

  def self.visible_to(user)
    base = kept
    return base if user.admin?

    if user.manager?
      managed_team_ids = user.managed_teams.select(:id)
      member_ids       = User.where(team_id: managed_team_ids).select(:id)
      base.where(user_id: member_ids).or(base.where(user_id: user.id))
    else
      base.where(user_id: user.id)
    end
  end

  def deleted?
    deleted_at.present?
  end

  def editable_by?(actor)
    !deleted? && draft? && user_id == actor.id
  end

  def deletable_by?(actor)
    editable_by?(actor)
  end

  def can_transition_to?(next_state)
    return false if deleted?
    TRANSITIONS.fetch(status, []).include?(next_state.to_s)
  end

  private

  def spent_on_not_in_future
    return if spent_on.blank?
    errors.add(:spent_on, 'cannot be in the future') if spent_on > Date.current
  end

  def category_must_be_active
    return if category.blank?
    errors.add(:category, 'is not active') unless category.active?
  end

  def category_must_be_active_if_changed
    return if category.blank? || !category_id_changed?
    errors.add(:category, 'is not active') unless category.active?
  end
end
```

> The 90-day backdate rule is **not** validated here — it depends on `submitted_at`, which is only
> set at submission time, so it belongs to the (upcoming) submission workflow, not to the model.
> `reviewed_by`/`reviewed_at`/`reimbursed_by`/`reimbursed_at` do not exist on this table at all —
> that information lives exclusively in `expense_events`.

### `app/models/expense_event.rb`
```ruby
class ExpenseEvent < ApplicationRecord
  SYSTEM_ACTOR_LABEL = 'system'.freeze

  belongs_to :expense
  belongs_to :actor, class_name: 'User', optional: true

  validates :to_state, presence: true
  validates :action,   presence: true

  def readonly?
    persisted?
  end

  before_destroy :prevent_destroy

  def actor_label
    actor&.name || SYSTEM_ACTOR_LABEL
  end

  def system?
    actor_id.nil?
  end

  private

  def prevent_destroy
    throw(:abort)
  end
end
```

> Append-only, no exceptions: an event can never be updated or destroyed, even as part of a
> parent-expense cascade — because expenses are never hard-deleted either (§6).

### `app/models/notification.rb`
```ruby
class Notification < ApplicationRecord
  belongs_to :user
  belongs_to :expense

  validates :event_type, presence: true
  validates :message,    presence: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(created_at: :desc) }

  def read?
    read_at.present?
  end

  def mark_as_read!
    update!(read_at: Time.current) unless read?
  end
end
```

---

## 6. Design decision: soft-deleting draft expenses

**Conflict.** The spec requires both "the owner can delete a draft" and "history can never be
edited." A rejected expense that was reopened (`rejected → draft`) already carries event history,
so a hard delete of that draft would destroy audit records — which the spec forbids.

**Options considered:**
- Hard delete + cascade events → rejected (destroys history).
- Hard delete + nullify `expense_id` on events → rejected (orphaned events lose all context: no
  title, amount, or owner — the history becomes meaningless).
- **Soft delete (chosen)** → the expense row and its events are never destroyed; the expense is
  marked `deleted_at` and excluded from every user-facing query.

This mirrors the spec's own existing pattern: *"Users are deactivated, not deleted."*

**Consequences of this choice:**
- `expenses.deleted_at` added (nullable timestamp; `NULL` = live).
- `Expense.kept` / `Expense.deleted` scopes; `visible_to` and `awaiting_review` always start
  from `kept`, so no caller has to remember to filter deleted rows out. Deliberately **not** a
  `default_scope`, to avoid it leaking silently into joins and admin/report queries.
- `notifications` association changed from `dependent: :destroy` to `:restrict_with_error`,
  since expenses (and therefore their notifications) are never actually destroyed anymore.
- Deletion is recorded as an **audit-only** event (`from: draft, to: 'deleted', action: 'delete'`),
  but `'deleted'` is deliberately **not** added to `TRANSITIONS` — that constant describes the
  workflow state machine, while `to_state` is a free-text audit column that can record actions
  outside that machine.
- No notification is sent on deletion (the owner acted on their own expense; the spec only
  requires notifying the owner of workflow-driven state changes).
- The API still responds to `DELETE /api/v1/expenses/:id` with `204 No Content` — soft deletion is
  an internal implementation detail, not something exposed to clients. There is no restore endpoint.

The service that performs this (`Expenses::DeleteDraft`) will be implemented in the workflow layer,
alongside submit/approve/reject/reopen/reimburse.

---

## 7. Seed data

`db/seeds.rb` creates 9 users (2 admins, 2 managers, 5 employees — one deactivated), 3 teams (one
manager runs two teams, to exercise the many-managed-teams path), 5 categories (one inactive), and
a set of expenses covering every workflow state plus a reopened draft and a soft-deleted draft.

**Important properties of the seed script:**
- Expenses are advanced through states with `update_columns`, not through workflow services
  (which don't exist yet), so the seed doesn't depend on a layer that isn't built. Each transition
  still writes a matching `ExpenseEvent` and owner `Notification`, so seeded history looks exactly
  like what the real workflow will produce.
- **The seed is not idempotent in the sense of "rebuild on change."** Because history is
  append-only and expenses can't be hard-deleted, an already-seeded expense is detected by
  `(user, title)` and left untouched on re-run. To get a clean slate:
  ```bash
  docker compose exec backend bin/rails db:drop db:create db:migrate db:seed
  ```
- Reimbursement writes only `payment_reference` on the expense; the reimbursing admin and
  timestamp come from the `reimburse` event, not from columns on `expenses`.

Run it directly:
```bash
docker compose exec backend bin/rails db:seed
```

### Demo credentials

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

---

## 8. ERD

See `docs/ERD.md` for the full Mermaid ER diagram and state-machine diagram. Summary of
cardinalities:

```text
User -> 0..1 Team as member
User -> 0..many Teams as manager
Team -> exactly 1 User as manager
Team -> 0..many User members
Category -> 0..many Expenses
Expense -> exactly 1 User owner
Expense -> exactly 1 Category
Expense -> 0..many ExpenseEvents
Expense -> 0..many Notifications
ExpenseEvent -> exactly 1 Expense
ExpenseEvent -> 0..1 User actor (NULL = system)
Notification -> exactly 1 User recipient
Notification -> exactly 1 Expense
```

State machine (workflow transitions only — deletion is a separate, non-workflow audit action):
```
draft → submitted → approved → reimbursed
                  → rejected → draft (reopen)
```

---

## 9. Assumptions log (for the final submission README)

- A manager may manage more than one team; the spec only guarantees each team has exactly one manager.
- A user belongs to at most one team; admins typically belong to none.
- `auto_approve_limit = 0` means a category never auto-approves.
- The 90-day back-dating rule is evaluated against `submitted_at`, not against "today," and is
  enforced by the submission workflow rather than a model validation.
- Review and reimbursement actor/timestamp are derived from `expense_events`, not stored as
  columns on `expenses`.
- A category with any expenses cannot be deleted — deactivate it instead.
- **Draft deletion is a soft delete** (§6): the row and its history are retained; the expense is
  hidden from all user-facing queries and can no longer transition.
- Database name is `expenza` rather than `expenseflow`.

## 10. Known limitations at this stage

- No authentication, authorization, controllers, or screens implemented yet.
- No automated tests written yet.
- No API documentation yet (`docs/API.md` not started).
- Workflow services (submit/approve/reject/reopen/reimburse/delete) not implemented yet — the seed
  reaches the same end states by writing columns and events directly.

## 11. Next up: `feature/auth`

JWT encode/decode, `Api::V1::AuthController` (`login`/`logout`), `ApplicationController` with
`authenticate_user!` / `current_user`, the deactivated-user check on every request, token expiry,
the logout strategy for a stateless JWT (short-lived token vs. denylist — to be written up as a
decision in this same format), and `GET /api/v1/me`.
