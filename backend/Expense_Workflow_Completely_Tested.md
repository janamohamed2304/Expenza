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
- `feature/db-schema` — migrations, models, seed data, ERD
- `feature/auth` — JWT access tokens + rotating refresh tokens, role-based authorization gate,
  frontend test page (§12)
- `feature/expenses-core` — full expense workflow: submit/approve/reject/reopen/reimburse/delete
  service objects, review queues, listing with filters/pagination, curl test suite covering every
  role combination (§13). `SmokeTestController` removed — superseded by this real controller.

**Not started yet:** `feature/teams-categories` (next up).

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
      JWT_SECRET: dev-only-secret-please-change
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

**When new files or new namespace directories are added while the backend container is already
running** (e.g. a brand-new `app/services/` folder), a `docker compose restart backend` is
required — Rails' Zeitwerk autoloader indexes autoloadable paths once at boot, and its
development-mode reloading only re-reads files it already knows about. A restart, not just
saving the file, is what makes new classes visible.

---

## 4. Database schema — finalized

Gems required for this layer:
```ruby
gem 'bcrypt', '~> 3.1.7'   # has_secure_password
gem 'kaminari'             # pagination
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
8. AddDeletedAtToExpenses    ← soft-delete decision, see §6
9. CreateRefreshTokens       ← auth layer, see §12
10. CreateRevokedTokens      ← auth layer, see §12
11. AddFieldsToRefreshTokens ← auth layer, see §12
12. AddFieldsToRevokedTokens ← no-op, kept only for migration history — see §12.1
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

refresh_tokens
--------------
id
user_id               (owner of the session)
token_digest          (SHA-256 of the raw token — unique; raw value never stored)
expires_at            (7 days from issuance)
revoked_at             (nullable — set the instant this token is rotated or logged out)
replaced_by_id         (nullable, self-referential FK — the token that replaced this one)
timestamps

revoked_tokens         (access-token denylist)
--------------
id
jti                   (unique — the access token's JWT ID)
expires_at            (mirrors the access token's own exp — safe to purge after this)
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
| refresh_tokens | `token_digest` unique | look up a presented refresh token in O(1) |
| revoked_tokens | `jti` unique | O(1) denylist check on every authenticated request |
| revoked_tokens | `expires_at` | supports a future scheduled cleanup of expired entries |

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
Unique refresh token digest / unique revoked-token jti
```

**Enforced at the application/model/workflow level** (state- or role-dependent):
```text
Inactive users cannot log in, and lose access on their very next request
Manager must have the manager role (and be active, on team creation)
Inactive category cannot be used for a new expense
Only owner can edit/delete a draft
Only eligible reviewer can approve/reject; nobody reviews their own expense
Rejected -> Draft only by the owner
Approved -> Reimbursed only by admin, payment reference required
Rejected review requires a comment
spent_on cannot be more than 90 days before submitted_at
Auto-approval when amount <= category.auto_approve_limit
Refresh-token rotation and reuse detection
```

---

## 5. Models — finalized (database layer)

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

### `app/models/expense.rb` — finalized, including the `feature/expenses-core` additions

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
    draft: 0,
    submitted: 1,
    approved: 2,
    rejected: 3,
    reimbursed: 4
  }

  belongs_to :user
  belongs_to :category

  # Never cascaded: expenses are soft-deleted, so this association is a
  # guard against an accidental destroy, not a normal code path.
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

  # Soft deletion
  scope :kept,    -> { where(deleted_at: nil) }
  scope :deleted, -> { where.not(deleted_at: nil) }

  # Filtering
  scope :with_status,   ->(status) { where(status: status) if status.present? }
  scope :with_category, ->(id)     { where(category_id: id) if id.present? }
  scope :spent_from,    ->(date)   { where(spent_on: date..) if date.present? }
  scope :spent_until,   ->(date)   { where(spent_on: ..date) if date.present? }

  scope :awaiting_review, -> { kept.where(status: :submitted) }

  # Visibility already excludes deleted expenses, so no caller has to
  # remember to chain .kept.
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

  # A draft can always be deleted by its owner, whether or not it
  # carries history from a previous review cycle.
  def deletable_by?(actor)
    editable_by?(actor)
  end

  def can_transition_to?(next_state)
    return false if deleted?
    TRANSITIONS.fetch(status, []).include?(next_state.to_s)
  end

  # Who is allowed to approve/reject THIS expense, per §2/§3.2 of the spec:
  # an employee's expense is reviewed by their team's manager; a manager's
  # or admin's own expense is reviewed by any other admin. Nobody reviews
  # their own expense.
  def eligible_reviewer?(actor)
    return false if actor.id == user_id

    case user.role
    when 'employee'
      actor.manager? &&
        user.team_id.present? &&
        user.team.manager_id == actor.id
    when 'manager', 'admin'
      actor.admin?
    else
      false
    end
  end

  # SQL-level equivalent of eligible_reviewer?, used for the review queue so
  # we don't load every submitted expense into Ruby just to filter it.
  def self.review_queue_for(user)
    base = awaiting_review

    if user.admin?
      owner_ids = User.where(role: %i[manager admin])
                      .where.not(id: user.id)
                      .select(:id)
      base.where(user_id: owner_ids)
    elsif user.manager?
      managed_team_ids = user.managed_teams.select(:id)
      owner_ids = User.where(team_id: managed_team_ids)
                      .where.not(id: user.id)
                      .select(:id)
      base.where(user_id: owner_ids)
    else
      none
    end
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
> set at submission time, so it's enforced by `Expenses::Submit` (§13.3) rather than a model
> validation. `reviewed_by`/`reviewed_at`/`reimbursed_by`/`reimbursed_at` do not exist on this
> table at all — that information lives exclusively in `expense_events`.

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
- Hard delete + nullify `expense_id` on events → rejected (orphaned events lose all context).
- **Soft delete (chosen)** → the expense row and its events are never destroyed; the expense is
  marked `deleted_at` and excluded from every user-facing query.

This mirrors the spec's own existing pattern: *"Users are deactivated, not deleted."*

**Consequences of this choice:**
- `expenses.deleted_at` added (nullable timestamp; `NULL` = live).
- `Expense.kept` / `Expense.deleted` scopes; `visible_to` and `awaiting_review` always start
  from `kept`. Deliberately **not** a `default_scope`, to avoid it leaking silently into joins
  and admin/report queries.
- `notifications` association changed from `dependent: :destroy` to `:restrict_with_error`,
  since expenses are never actually destroyed anymore.
- Deletion is recorded as an **audit-only** event (`from: draft, to: 'deleted', action: 'delete'`),
  deliberately **not** added to `TRANSITIONS` (the workflow state machine).
- No notification is sent on deletion.
- The API still responds to `DELETE /api/v1/expenses/:id` with `204 No Content` — soft deletion is
  an internal implementation detail. There is no restore endpoint.

The service that performs this (`Expenses::DeleteDraft`) is implemented in §13.6.

---

## 7. Seed data

`db/seeds.rb` creates 9 users (2 admins, 2 managers, 5 employees — one deactivated), 3 teams (one
manager runs two teams), 5 categories (one inactive), and a set of expenses covering every
workflow state plus a reopened draft and a soft-deleted draft.

- Expenses are advanced through states with `update_columns`, not through the workflow services
  built in §13 — the seed predates the services and intentionally stays independent of them so
  the two don't have a circular dependency. Each transition still writes a matching
  `ExpenseEvent` and owner `Notification`, so seeded history looks exactly like what the real
  workflow produces.
- **Not idempotent in the "rebuild on change" sense** — an already-seeded expense is detected by
  `(user, title)` and left untouched. For a clean slate:
  ```bash
  docker compose exec backend bin/rails db:drop db:create db:migrate db:seed
  ```
- Reimbursement writes only `payment_reference` on the expense; actor/timestamp come from the
  `reimburse` event.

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

See `docs/ERD.md` for the full Mermaid ER diagram. Summary of cardinalities:

```text
User -> 0..1 Team as member
User -> 0..many Teams as manager
Team -> exactly 1 User as manager
Category -> 0..many Expenses
Expense -> exactly 1 User owner, exactly 1 Category
Expense -> 0..many ExpenseEvents, 0..many Notifications
ExpenseEvent -> exactly 1 Expense, 0..1 User actor (NULL = system)
Notification -> exactly 1 User recipient, exactly 1 Expense
User -> 0..many RefreshTokens
RefreshToken -> 0..1 RefreshToken (replaced_by, self-referential)
```

State machine:
```
draft → submitted → approved → reimbursed
                  → rejected → draft (reopen)
```

---

## 9. Assumptions log (for the final submission README)

- A manager may manage more than one team.
- A user belongs to at most one team; admins typically belong to none.
- `auto_approve_limit = 0` means a category never auto-approves.
- The 90-day back-dating rule is evaluated against `submitted_at`, enforced by
  `Expenses::Submit` (§13.3) at the moment of submission.
- Review and reimbursement actor/timestamp are derived from `expense_events`, not columns on
  `expenses`.
- A category with any expenses cannot be deleted — deactivate it instead.
- **Draft deletion is a soft delete** (§6).
- Database name is `expenza` rather than `expenseflow`.
- **Access tokens are 30 minutes, refresh tokens are 7 days, rotated on every use, with reuse
  detection** (§12) — chosen over a single long-lived JWT for a materially smaller blast radius
  if a token is ever stolen.
- The refresh token is delivered as an `httpOnly` cookie scoped to `/api/v1/auth`; the access
  token is kept in memory only on the frontend (never `localStorage`), so it does not survive a
  page reload by design — only the refresh cookie does.
- **Reviewer eligibility** (§13.1): an employee's expense is reviewed only by the manager of
  their own team (not any manager); a manager's or admin's own expense is reviewed only by an
  admin other than themselves. A manager can never review their own expense even though they
  are technically a "reviewer role."
- **Visibility failures return 404, not 403** (`set_expense` scopes every lookup through
  `Expense.visible_to(current_user)` before checking any action-level permission), so a user
  gets the same response for "doesn't exist" and "exists but you can't see it" — no leakage of
  which IDs are in use outside a user's own visibility.

## 10. Known limitations at this stage

- Admin CRUD for users/teams/categories not built yet (`feature/teams-categories`, next).
- No automated tests written yet (only the manual curl suite in §13.7).
- No API documentation yet (`docs/API.md` not started).
- The `GET /api/v1/reports/summary` endpoint (approved/reimbursed totals per category per month)
  is not implemented yet.
- Expired rows in `refresh_tokens` and `revoked_tokens` are not yet purged automatically — a
  scheduled cleanup job is a good "with more time" addition.
- `AddFieldsToRevokedTokens` is an empty no-op migration, kept only because it was already
  generated and run before the columns were consolidated into `CreateRevokedTokens` — harmless,
  but worth squashing before final submission if migrations are being cleaned up.

## 11. Next up: `feature/teams-categories`

Admin-only CRUD for users, teams and categories, gated with `require_role!(:admin)` — the same
authorization pattern already proven throughout §12 and §13, now applied to admin resources.
After that: the `GET /api/v1/reports/summary` endpoint.

---

## 12. `feature/auth` — completed

### 12.1 Migrations (as actually run, in order)

```ruby
# db/migrate/..._create_refresh_tokens.rb
class CreateRefreshTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :refresh_tokens do |t|
      t.timestamps
    end
  end
end
```

```ruby
# db/migrate/..._create_revoked_tokens.rb
class CreateRevokedTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :revoked_tokens do |t|
      t.string   :jti,        null: false
      t.datetime :expires_at, null: false

      t.timestamps
    end

    add_index :revoked_tokens, :jti, unique: true
    add_index :revoked_tokens, :expires_at
  end
end
```

```ruby
# db/migrate/..._add_fields_to_refresh_tokens.rb
class AddFieldsToRefreshTokens < ActiveRecord::Migration[8.1]
  def change
    add_reference :refresh_tokens, :user, null: false, foreign_key: true
    add_column :refresh_tokens, :token_digest, :string, null: false
    add_column :refresh_tokens, :expires_at, :datetime, null: false
    add_column :refresh_tokens, :revoked_at, :datetime

    add_reference :refresh_tokens, :replaced_by,
                  foreign_key: { to_table: :refresh_tokens }

    add_index :refresh_tokens, :token_digest, unique: true
  end
end
```

```ruby
# db/migrate/..._add_fields_to_revoked_tokens.rb
#
# Left as a deliberate no-op: CreateRevokedTokens already carries jti/expires_at
# and both indexes (see above), so this migration has nothing left to add.
class AddFieldsToRevokedTokens < ActiveRecord::Migration[8.1]
  def change
  end
end
```

### 12.2 Gemfile

```ruby
gem 'bcrypt', '~> 3.1.7'   # has_secure_password
gem 'jwt'
gem 'rack-cors'
```

### 12.3 `app/lib/json_web_token.rb`

```ruby
class JsonWebToken
  ALGORITHM = 'HS256'.freeze
  TTL       = 30.minutes

  class DecodeError < StandardError; end

  def self.secret
    Rails.application.credentials.dig(:jwt_secret) ||
      ENV.fetch('JWT_SECRET', 'expenseflow-dev-secret-change-me')
  end

  # Returns [token, jti, exp]
  def self.encode(user_id:)
    jti = SecureRandom.uuid
    exp = TTL.from_now.to_i

    payload = { sub: user_id, jti: jti, exp: exp, iat: Time.current.to_i }
    token = JWT.encode(payload, secret, ALGORITHM)

    [token, jti, Time.at(exp)]
  end

  # Returns a HashWithIndifferentAccess payload, or raises DecodeError
  def self.decode(token)
    decoded = JWT.decode(token, secret, true, algorithm: ALGORITHM).first
    ActiveSupport::HashWithIndifferentAccess.new(decoded)
  rescue JWT::ExpiredSignature, JWT::DecodeError, JWT::VerificationError
    raise DecodeError, 'Invalid or expired token'
  end
end
```

### 12.4 `app/models/refresh_token.rb`

```ruby
class RefreshToken < ApplicationRecord
  TTL = 7.days

  belongs_to :user
  belongs_to :replaced_by, class_name: 'RefreshToken', optional: true

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at,   presence: true

  scope :active, -> { where(revoked_at: nil).where('expires_at > ?', Time.current) }

  def self.digest(raw)
    Digest::SHA256.hexdigest(raw)
  end

  # Returns [raw_token_to_send_to_client, persisted_record]
  def self.issue!(user:)
    raw = SecureRandom.hex(32)
    record = create!(user: user, token_digest: digest(raw), expires_at: TTL.from_now)
    [raw, record]
  end

  def revoked?
    revoked_at.present?
  end

  def expired?
    expires_at <= Time.current
  end

  # Rotation: this token is retired, a new one takes its place.
  def rotate!
    raw, new_token = self.class.issue!(user: user)
    update!(revoked_at: Time.current, replaced_by: new_token)
    [raw, new_token]
  end

  def revoke!
    update!(revoked_at: Time.current) unless revoked?
  end
end
```

### 12.5 `app/models/revoked_token.rb`

```ruby
class RevokedToken < ApplicationRecord
  validates :jti, presence: true, uniqueness: true
  validates :expires_at, presence: true

  def self.revoked?(jti)
    exists?(jti: jti)
  end
end
```

### 12.6 `app/controllers/concerns/authenticatable.rb`

```ruby
module Authenticatable
  extend ActiveSupport::Concern

  class AuthenticationError < StandardError; end

  included do
    rescue_from Authenticatable::AuthenticationError, with: :render_unauthorized
  end

  def authenticate_user!
    token   = extract_token
    payload = decode_and_verify(token)

    user = User.find_by(id: payload[:sub])
    raise AuthenticationError, 'User not found' if user.nil?
    raise AuthenticationError, 'Account is deactivated' unless user.active?

    @current_user = user
  end

  def current_user
    @current_user
  end

  private

  def extract_token
    header = request.headers['Authorization']
    raise AuthenticationError, 'Missing Authorization header' if header.blank?

    scheme, token = header.split(' ', 2)
    raise AuthenticationError, 'Malformed Authorization header' unless scheme == 'Bearer' && token.present?

    token
  end

  def decode_and_verify(token)
    payload = JsonWebToken.decode(token)
    raise AuthenticationError, 'Token has been revoked' if RevokedToken.revoked?(payload[:jti])

    payload
  rescue JsonWebToken::DecodeError => e
    raise AuthenticationError, e.message
  end

  def render_unauthorized(error)
    render json: { error: error.message }, status: :unauthorized
  end
end
```

### 12.7 `app/controllers/concerns/authorizable.rb`

```ruby
module Authorizable
  extend ActiveSupport::Concern

  class AuthorizationError < StandardError; end

  included do
    rescue_from Authorizable::AuthorizationError, with: :render_forbidden
  end

  def require_role!(*roles)
    return if roles.map(&:to_s).include?(current_user.role)

    raise AuthorizationError, "This action requires one of: #{roles.join(', ')}"
  end

  private

  def render_forbidden(error)
    render json: { error: error.message }, status: :forbidden
  end
end
```

### 12.8 `app/controllers/application_controller.rb`

```ruby
class ApplicationController < ActionController::API
  include ActionController::Cookies
  include Authenticatable
  include Authorizable

  before_action :authenticate_user!

  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

  private

  def render_not_found
    render json: { error: 'Not found' }, status: :not_found
  end
end
```

### 12.9 `app/serializers/user_serializer.rb`

```ruby
class UserSerializer
  def initialize(user)
    @user = user
  end

  def as_json(*)
    {
      id: user.id,
      name: user.name,
      email: user.email,
      role: user.role,
      active: user.active,
      team_id: user.team_id,
      managed_team_ids: user.managed_teams.pluck(:id)
    }
  end

  private

  attr_reader :user
end
```

### 12.10 `app/controllers/api/v1/auth_controller.rb`

```ruby
module Api
  module V1
    class AuthController < ApplicationController
      REFRESH_COOKIE = 'expenseflow_refresh_token'.freeze

      skip_before_action :authenticate_user!, only: %i[login refresh]

      # POST /api/v1/auth/login
      def login
        # find_by takes ONE conditions argument — not a SQL string + bind value.
        # Emails are already normalized to lowercase on save (User#normalize_email).
        user = User.find_by(email: params[:email].to_s.downcase.strip)

        unless user&.authenticate(params[:password])
          return render json: { error: 'Invalid email or password' }, status: :unauthorized
        end

        unless user.active?
          return render json: { error: 'This account has been deactivated' }, status: :unauthorized
        end

        issue_session(user)
      end

      # POST /api/v1/auth/refresh
      # Reads the refresh token from the httpOnly cookie (sent automatically
      # by the browser); the client never has direct access to its value.
      def refresh
        raw = cookies[REFRESH_COOKIE]
        return invalid_refresh! if raw.blank?

        token = RefreshToken.find_by(token_digest: RefreshToken.digest(raw))
        return invalid_refresh! if token.nil?

        if token.revoked?
          RefreshToken.active.where(user_id: token.user_id).find_each(&:revoke!)
          return invalid_refresh!(reason: 'Token reuse detected; all sessions revoked')
        end

        return invalid_refresh! if token.expired?

        user = token.user
        unless user.active?
          return render json: { error: 'This account has been deactivated' }, status: :unauthorized
        end

        new_raw, _new_token = token.rotate!
        set_refresh_cookie(new_raw)

        access_token, _jti, expires_at = JsonWebToken.encode(user_id: user.id)
        render json: { access_token: access_token, expires_at: expires_at.iso8601 }, status: :ok
      end

      # DELETE /api/v1/auth/logout
      def logout
        payload = JsonWebToken.decode(bearer_token)

        RevokedToken.find_or_create_by!(jti: payload[:jti]) do |rt|
          rt.expires_at = Time.at(payload[:exp])
        end

        if (raw = cookies[REFRESH_COOKIE])
          RefreshToken.find_by(token_digest: RefreshToken.digest(raw))&.revoke!
        end

        cookies.delete(REFRESH_COOKIE, path: '/api/v1/auth')

        head :no_content
      rescue JsonWebToken::DecodeError
        head :no_content
      end

      private

      def issue_session(user)
        access_token, _jti, expires_at = JsonWebToken.encode(user_id: user.id)
        raw_refresh, _record = RefreshToken.issue!(user: user)
        set_refresh_cookie(raw_refresh)

        render json: {
          access_token: access_token,
          expires_at: expires_at.iso8601,
          user: UserSerializer.new(user).as_json
        }, status: :ok
      end

      def set_refresh_cookie(raw)
        cookies[REFRESH_COOKIE] = {
          value: raw,
          httponly: true,
          secure: Rails.env.production?,
          same_site: :lax,
          path: '/api/v1/auth',
          expires: RefreshToken::TTL.from_now
        }
      end

      def invalid_refresh!(reason: 'Invalid or expired refresh token')
        cookies.delete(REFRESH_COOKIE, path: '/api/v1/auth')
        render json: { error: reason }, status: :unauthorized
      end

      def bearer_token
        request.headers['Authorization'].to_s.split(' ', 2).last
      end
    end
  end
end
```

### 12.11 `app/controllers/api/v1/users_controller.rb`

```ruby
module Api
  module V1
    class UsersController < ApplicationController
      # GET /api/v1/me
      def me
        render json: UserSerializer.new(current_user).as_json, status: :ok
      end
    end
  end
end
```

### 12.12 CORS — `config/initializers/cors.rb`

```ruby
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins ENV.fetch('FRONTEND_ORIGIN', 'http://localhost:5173')
    resource '*',
      headers: :any,
      methods: %i[get post put patch delete options head],
      expose: ['Authorization'],
      credentials: true
  end
end
```

Cookies require an explicit origin (`origins '*'` will not work) and `credentials: true` on both
this config and the frontend's axios instance (`withCredentials: true`).

### 12.13 Frontend — `src/api/tokenStore.js`

```javascript
// Deliberately not persisted (no localStorage/sessionStorage): a short-lived
// access token only needs to live as long as the tab is open. The refresh
// token (httpOnly cookie, invisible to this code) is what survives reloads.
let accessToken = null;

export function getAccessToken() {
  return accessToken;
}

export function setAccessToken(token) {
  accessToken = token;
}

export function clearAccessToken() {
  accessToken = null;
}
```

### 12.14 Frontend — `src/api/client.js`

```javascript
import axios from "axios";
import { getAccessToken, setAccessToken, clearAccessToken } from "./tokenStore";

const client = axios.create({
  baseURL: import.meta.env.VITE_API_URL || "http://localhost:3000/api/v1",
  withCredentials: true, // required so the refresh cookie is sent/received
});

client.interceptors.request.use((config) => {
  const token = getAccessToken();
  if (token) config.headers.Authorization = `Bearer ${token}`;
  return config;
});

let refreshPromise = null;

client.interceptors.response.use(
  (response) => response,
  async (error) => {
    const original = error.config;
    const isAuthEndpoint = original?.url?.includes("/auth/");

    if (error.response?.status === 401 && !original._retried && !isAuthEndpoint) {
      original._retried = true;

      refreshPromise ||= client.post("/auth/refresh")
        .then((res) => {
          setAccessToken(res.data.access_token);
          return res.data.access_token;
        })
        .catch((refreshErr) => {
          clearAccessToken();
          throw refreshErr;
        })
        .finally(() => {
          refreshPromise = null;
        });

      try {
        const newToken = await refreshPromise;
        original.headers.Authorization = `Bearer ${newToken}`;
        return client(original);
      } catch {
        return Promise.reject(error);
      }
    }

    return Promise.reject(error);
  }
);

export default client;
```

### 12.15 Frontend — `src/pages/AuthTestPage.jsx`

```jsx
import { useState } from "react";
import client from "../api/client";
import { getAccessToken, setAccessToken, clearAccessToken } from "../api/tokenStore";

const DEMO_USERS = [
  "admin@expenseflow.test",
  "manager@expenseflow.test",
  "employee@expenseflow.test",
  "inactive@expenseflow.test",
];

export default function AuthTestPage() {
  const [email, setEmail] = useState(DEMO_USERS[2]);
  const [password, setPassword] = useState("Password123!");
  const [me, setMe] = useState(null);
  const [tokenPreview, setTokenPreview] = useState(getAccessToken()?.slice(0, 24) || "");
  const [log, setLog] = useState([]);

  const pushLog = (label, res, err) => {
    setLog((prev) => [
      {
        label,
        status: err ? err.response?.status ?? "network error" : res.status,
        body: err ? err.response?.data ?? { error: err.message } : res.data,
        at: new Date().toLocaleTimeString(),
      },
      ...prev,
    ]);
  };

  const login = async () => {
    try {
      const res = await client.post("/auth/login", { email, password });
      setAccessToken(res.data.access_token);
      setTokenPreview(res.data.access_token.slice(0, 24));
      setMe(res.data.user);
      pushLog("POST /auth/login", res);
    } catch (err) {
      pushLog("POST /auth/login", null, err);
    }
  };

  const manualRefresh = async () => {
    try {
      const res = await client.post("/auth/refresh");
      setAccessToken(res.data.access_token);
      setTokenPreview(res.data.access_token.slice(0, 24));
      pushLog("POST /auth/refresh", res);
    } catch (err) {
      pushLog("POST /auth/refresh", null, err);
    }
  };

  const logout = async () => {
    try {
      const res = await client.delete("/auth/logout");
      pushLog("DELETE /auth/logout", res);
    } catch (err) {
      pushLog("DELETE /auth/logout", null, err);
    } finally {
      clearAccessToken();
      setTokenPreview("");
      setMe(null);
    }
  };

  const callMe = async () => {
    try {
      const res = await client.get("/me");
      setMe(res.data);
      pushLog("GET /me", res);
    } catch (err) {
      pushLog("GET /me", null, err);
    }
  };

  return (
    <div style={{ maxWidth: 760, margin: "2rem auto", fontFamily: "sans-serif" }}>
      <h1>ExpenseFlow — Auth Test</h1>
      <section style={{ marginBottom: "1.5rem" }}>
        <h2>Login</h2>
        <div style={{ display: "flex", gap: "0.5rem", marginBottom: "0.5rem" }}>
          <select value={email} onChange={(e) => setEmail(e.target.value)}>
            {DEMO_USERS.map((u) => (
              <option key={u} value={u}>{u}</option>
            ))}
          </select>
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            placeholder="password"
          />
          <button onClick={login}>Login</button>
          <button onClick={manualRefresh} disabled={!tokenPreview}>Force refresh</button>
          <button onClick={logout} disabled={!tokenPreview}>Logout</button>
        </div>
        <small>
          Access token (in memory only): {tokenPreview ? `${tokenPreview}...` : "(none)"}
          <br />
          Refresh token: httpOnly cookie — not visible to this page, by design.
        </small>
      </section>
      <section style={{ marginBottom: "1.5rem" }}>
        <h2>Current user</h2>
        <button onClick={callMe} disabled={!tokenPreview}>GET /me</button>
        <pre style={{ background: "#f4f4f4", padding: "0.75rem" }}>
          {me ? JSON.stringify(me, null, 2) : "(not fetched)"}
        </pre>
      </section>
      <section>
        <h2>Request log</h2>
        <div style={{ maxHeight: 340, overflowY: "auto" }}>
          {log.map((entry, i) => (
            <div
              key={i}
              style={{
                border: "1px solid #ddd",
                borderLeft: `4px solid ${entry.status >= 400 ? "#c0392b" : "#27ae60"}`,
                padding: "0.5rem",
                marginBottom: "0.5rem",
              }}
            >
              <strong>{entry.at} — {entry.label} → {entry.status}</strong>
              <pre style={{ margin: 0 }}>{JSON.stringify(entry.body, null, 2)}</pre>
            </div>
          ))}
        </div>
      </section>
    </div>
  );
}
```

### 12.16 Authentication approach — for the final submission README

```markdown
## Authentication approach

Two tokens, different lifetimes and different transport, each doing one job:

- **Access token** — JWT (HS256), 30-minute expiry, carries `sub` (user id) and a unique `jti`.
  Sent in `Authorization: Bearer <token>`, kept only in memory on the frontend (never
  localStorage), verified statelessly on every request.
- **Refresh token** — opaque random 256-bit value, 7-day expiry, stored server-side only as a
  SHA-256 digest (never in plaintext), delivered to the browser as an `httpOnly`,
  `SameSite=Lax` cookie scoped to `/api/v1/auth` so client-side JavaScript can never read it.

**Rotation:** every call to `POST /auth/refresh` issues a brand-new access + refresh token pair
and immediately revokes the refresh token that was just used. **Reuse detection:** if an
already-revoked refresh token is ever presented again — the signature of a stolen, replayed
token — every active refresh token for that user is revoked at once, forcing a full re-login.

**Logout** revokes the current refresh token and adds the current access token's `jti` to a
short-lived denylist (`revoked_tokens`), so the access token stops working immediately rather
than remaining valid for up to its remaining 30-minute lifetime.

**Deactivation** is checked from the database on every authenticated request and again on every
refresh, independent of token validity — so deactivating a user cuts off both their current
access token's next request and their ability to mint a new one via refresh.
```

### 12.17 Auth debugging notes worth keeping

1. **`find_by` does not accept `(sql_string, bind_value)`.** That two-argument form is `where`'s
   syntax, not `find_by`'s, and passing it raised
   `ArgumentError (wrong number of arguments (given 2, expected 1))`, surfaced as a `400 Bad
   Request` on `POST /auth/login`. Fixed by querying
   `User.find_by(email: params[:email].to_s.downcase.strip)` directly.
2. **Concern files referenced but never created.** `ApplicationController` included
   `Authenticatable` and `Authorizable` as constants before those files existed on disk in
   `app/controllers/concerns/`, producing `NameError (uninitialized constant
   ApplicationController::Authenticatable)`. Rails autoloading only finds a file that's actually
   present. Fixed by creating `authenticatable.rb` and `authorizable.rb`, plus the other files
   that were similarly referenced-but-missing at the same time (`json_web_token.rb`,
   `revoked_token.rb`, `user_serializer.rb`).

---

## 13. `feature/expenses-core` — completed

The full expense workflow: create/edit/delete drafts, submit, approve, reject, reopen, reimburse,
review queues, listing with filters/sort/pagination, and full authorization for every role
combination described in the spec.

### 13.1 Reviewer eligibility & review queue — added to `Expense` (see §5 for the full model)

```ruby
# Who is allowed to approve/reject THIS expense, per §2/§3.2 of the spec:
# an employee's expense is reviewed by their team's manager; a manager's
# or admin's own expense is reviewed by any other admin. Nobody reviews
# their own expense.
def eligible_reviewer?(actor)
  return false if actor.id == user_id

  case user.role
  when 'employee'
    actor.manager? && user.team_id.present? && user.team.manager_id == actor.id
  when 'manager', 'admin'
    actor.admin?
  else
    false
  end
end

# SQL-level equivalent of eligible_reviewer?, used for the review queue so
# we don't load every submitted expense into Ruby just to filter it.
def self.review_queue_for(user)
  base = awaiting_review

  if user.admin?
    owner_ids = User.where(role: %i[manager admin]).where.not(id: user.id).select(:id)
    base.where(user_id: owner_ids)
  elsif user.manager?
    managed_team_ids = user.managed_teams.select(:id)
    owner_ids = User.where(team_id: managed_team_ids).where.not(id: user.id).select(:id)
    base.where(user_id: owner_ids)
  else
    none
  end
end
```

### 13.2 `app/services/service_result.rb`

```ruby
class ServiceResult
  attr_reader :object, :errors, :status_override

  def self.success(object = nil)
    new(success: true, object: object)
  end

  def self.failure(errors, status: :unprocessable_entity)
    new(success: false, errors: Array(errors), status: status)
  end

  def initialize(success:, object: nil, errors: [], status: nil)
    @success = success
    @object = object
    @errors = errors
    @status_override = status
  end

  def success?
    @success
  end

  def failure?
    !success?
  end

  def status
    status_override || (success? ? :ok : :unprocessable_entity)
  end
end
```

### 13.3 `app/services/expenses/submit.rb`

```ruby
module Expenses
  class Submit
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only the owner can submit this expense', status: :forbidden) unless @expense.user_id == @actor.id
      return failure('Only a draft expense can be submitted') unless @expense.draft?

      submitted_at     = Time.current
      earliest_allowed = submitted_at.to_date - Expense::MAX_BACKDATE_DAYS.days

      if @expense.spent_on < earliest_allowed
        return failure("spent_on cannot be more than #{Expense::MAX_BACKDATE_DAYS} days before submission")
      end

      auto_approved = @expense.category.auto_approves?(@expense.amount)
      final_status  = auto_approved ? 'approved' : 'submitted'

      ActiveRecord::Base.transaction do
        @expense.update!(status: final_status, submitted_at: submitted_at)

        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'draft', to_state: 'submitted',
          action: 'submit', created_at: submitted_at
        )

        if auto_approved
          ExpenseEvent.create!(
            expense: @expense, actor: nil,
            from_state: 'submitted', to_state: 'approved',
            action: 'auto_approve',
            comment: 'Amount within the category auto-approve limit.',
            created_at: submitted_at
          )
        end

        notify_owner(final_status)
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def notify_owner(status)
      Notification.create!(
        user: @expense.user, expense: @expense,
        event_type: status,
        message: "Your expense \"#{@expense.title}\" is now #{status}."
      )
    end

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

### 13.4 `app/services/expenses/approve.rb`

```ruby
module Expenses
  class Approve
    def initialize(expense:, actor:, comment: nil)
      @expense = expense
      @actor   = actor
      @comment = comment
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only a submitted expense can be approved') unless @expense.submitted?
      unless @expense.eligible_reviewer?(@actor)
        return failure('You are not authorized to review this expense', status: :forbidden)
      end

      ActiveRecord::Base.transaction do
        @expense.update!(status: :approved)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'submitted', to_state: 'approved',
          action: 'approve', comment: @comment
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'approved',
          message: "Your expense \"#{@expense.title}\" was approved."
        )
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

### 13.5 `app/services/expenses/reject.rb`

```ruby
module Expenses
  class Reject
    def initialize(expense:, actor:, comment: nil)
      @expense = expense
      @actor   = actor
      @comment = comment
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only a submitted expense can be rejected') unless @expense.submitted?
      unless @expense.eligible_reviewer?(@actor)
        return failure('You are not authorized to review this expense', status: :forbidden)
      end
      return failure('A comment is required to reject an expense') if @comment.blank?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :rejected)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'submitted', to_state: 'rejected',
          action: 'reject', comment: @comment
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'rejected',
          message: "Your expense \"#{@expense.title}\" was rejected."
        )
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

### 13.6 Remaining services

`app/services/expenses/reopen.rb`

```ruby
module Expenses
  class Reopen
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only the owner can reopen this expense', status: :forbidden) unless @expense.user_id == @actor.id
      return failure('Only a rejected expense can be reopened') unless @expense.rejected?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :draft, submitted_at: nil)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'rejected', to_state: 'draft',
          action: 'reopen'
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'draft',
          message: "Your expense \"#{@expense.title}\" was reopened as a draft."
        )
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

`app/services/expenses/reimburse.rb`

```ruby
module Expenses
  class Reimburse
    def initialize(expense:, actor:, payment_reference: nil)
      @expense           = expense
      @actor             = actor
      @payment_reference = payment_reference
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only an admin can reimburse an expense', status: :forbidden) unless @actor.admin?
      return failure('Only an approved expense can be reimbursed') unless @expense.approved?
      return failure('A payment reference is required to reimburse an expense') if @payment_reference.blank?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :reimbursed, payment_reference: @payment_reference)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'approved', to_state: 'reimbursed',
          action: 'reimburse', comment: "Payment reference: #{@payment_reference}"
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'reimbursed',
          message: "Your expense \"#{@expense.title}\" was reimbursed."
        )
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

`app/services/expenses/delete_draft.rb`

```ruby
module Expenses
  class DeleteDraft
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      unless @expense.deletable_by?(@actor)
        return failure('Only the owner can delete their own draft', status: :forbidden)
      end

      deleted_at = Time.current

      ActiveRecord::Base.transaction do
        @expense.update_columns(deleted_at: deleted_at, updated_at: deleted_at)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'draft', to_state: 'deleted',
          action: 'delete', created_at: deleted_at
        )
      end

      ServiceResult.success(@expense.reload)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
```

### 13.7 Serializers

`app/serializers/expense_event_serializer.rb`

```ruby
class ExpenseEventSerializer
  def initialize(event)
    @event = event
  end

  def as_json(*)
    {
      id: event.id,
      from_state: event.from_state,
      to_state: event.to_state,
      action: event.action,
      comment: event.comment,
      actor: event.system? ? 'system' : { id: event.actor.id, name: event.actor.name },
      created_at: event.created_at.iso8601
    }
  end

  private

  attr_reader :event
end
```

`app/serializers/expense_serializer.rb`

```ruby
class ExpenseSerializer
  def initialize(expense, include_history: false)
    @expense = expense
    @include_history = include_history
  end

  def as_json(*)
    data = {
      id: expense.id,
      title: expense.title,
      description: expense.description,
      amount: expense.amount.to_s,
      spent_on: expense.spent_on.iso8601,
      status: expense.status,
      category: { id: expense.category_id, name: expense.category.name },
      user: { id: expense.user_id, name: expense.user.name },
      submitted_at: expense.submitted_at&.iso8601,
      payment_reference: expense.payment_reference,
      created_at: expense.created_at.iso8601,
      updated_at: expense.updated_at.iso8601
    }

    data[:history] = expense.expense_events.map { |e| ExpenseEventSerializer.new(e).as_json } if @include_history
    data
  end

  private

  attr_reader :expense
end
```

### 13.8 `app/controllers/api/v1/expenses_controller.rb`

```ruby
module Api
  module V1
    class ExpensesController < ApplicationController
      before_action :set_expense, only: %i[show update destroy submit approve reject reopen reimburse]

      # GET /api/v1/expenses
      def index
        expenses = Expense.visible_to(current_user)
                          .with_status(params[:status])
                          .with_category(params[:category_id])
                          .spent_from(params[:from])
                          .spent_until(params[:to])
        expenses = apply_sort(expenses)
        expenses = expenses.page(params[:page]).per(params[:per_page] || 20)

        render json: {
          expenses: expenses.map { |e| ExpenseSerializer.new(e).as_json },
          meta: pagination_meta(expenses)
        }
      end

      # GET /api/v1/expenses/review_queue
      def review_queue
        expenses = Expense.review_queue_for(current_user).page(params[:page]).per(params[:per_page] || 20)

        render json: {
          expenses: expenses.map { |e| ExpenseSerializer.new(e).as_json },
          meta: pagination_meta(expenses)
        }
      end

      # GET /api/v1/expenses/:id
      def show
        render json: ExpenseSerializer.new(@expense, include_history: true).as_json
      end

      # POST /api/v1/expenses
      def create
        expense = current_user.expenses.new(expense_params)

        if expense.save
          render json: ExpenseSerializer.new(expense).as_json, status: :created
        else
          render json: { errors: expense.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/expenses/:id
      def update
        unless @expense.editable_by?(current_user)
          return render json: { error: 'Only the owner can edit this expense, and only while in draft' },
                        status: :forbidden
        end

        if @expense.update(expense_params)
          render json: ExpenseSerializer.new(@expense).as_json
        else
          render json: { errors: @expense.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/expenses/:id
      def destroy
        result = Expenses::DeleteDraft.new(expense: @expense, actor: current_user).call
        return render_service_error(result) if result.failure?

        head :no_content
      end

      # PATCH /api/v1/expenses/:id/submit
      def submit
        result = Expenses::Submit.new(expense: @expense, actor: current_user).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/approve
      def approve
        result = Expenses::Approve.new(expense: @expense, actor: current_user, comment: params[:comment]).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reject
      def reject
        result = Expenses::Reject.new(expense: @expense, actor: current_user, comment: params[:comment]).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reopen
      def reopen
        result = Expenses::Reopen.new(expense: @expense, actor: current_user).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reimburse
      def reimburse
        result = Expenses::Reimburse.new(
          expense: @expense, actor: current_user, payment_reference: params[:payment_reference]
        ).call
        respond_to_result(result)
      end

      private

      # Deliberately scoped through visible_to rather than Expense.find, so a
      # user who can't see an expense gets the same 404 as one that doesn't
      # exist — no leaking of IDs outside a user's visibility.
      def set_expense
        @expense = Expense.visible_to(current_user).find(params[:id])
      end

      def expense_params
        params.require(:expense).permit(:title, :description, :amount, :category_id, :spent_on)
      end

      def apply_sort(scope)
        column = params[:sort_by] == 'amount' ? :amount : :spent_on
        direction = params[:sort_dir] == 'asc' ? :asc : :desc
        scope.order(column => direction)
      end

      def pagination_meta(paginated)
        {
          current_page: paginated.current_page,
          total_pages: paginated.total_pages,
          total_count: paginated.total_count,
          per_page: paginated.limit_value
        }
      end

      def respond_to_result(result)
        if result.success?
          render json: ExpenseSerializer.new(result.object, include_history: true).as_json, status: result.status
        else
          render_service_error(result)
        end
      end

      def render_service_error(result)
        render json: { error: result.errors.first, errors: result.errors }, status: result.status
      end
    end
  end
end
```

### 13.9 Routes

```ruby
namespace :api do
  namespace :v1 do
    post   'auth/login',   to: 'auth#login'
    post   'auth/refresh', to: 'auth#refresh'
    delete 'auth/logout',  to: 'auth#logout'

    get 'me', to: 'users#me'

    resources :expenses do
      member do
        patch :submit
        patch :approve
        patch :reject
        patch :reopen
        patch :reimburse
      end
      collection do
        get :review_queue
      end
    end
  end
end
```

`SmokeTestController` and its three routes were removed once this controller landed — every check
it proved (authentication, role gating) is now proven by real endpoints.

### 13.10 Debugging notes worth keeping

1. **`NameError: uninitialized constant Api::V1::ExpensesController::Expenses`.** The
   `app/services/expenses/*.rb` files were referenced from the controller (`Expenses::Submit`,
   etc.) but the `app/services/` directory didn't exist on disk yet at first — same category of
   bug as the missing auth concerns in §12.17: a class name used in code is not enough to make
   Rails autoload it; the file has to actually exist. Fixed by creating
   `app/services/service_result.rb` and `app/services/expenses/*.rb` on the host filesystem (the
   bind-mounted `./backend:/app`, not just inside a running container shell).
2. **New files added while the container was already running weren't picked up by a plain code
   reload.** Even after the files existed on disk, requests kept 500ing with the same
   `NameError` until `docker compose restart backend` was run. Zeitwerk indexes autoloadable
   paths once at boot; adding a brand-new namespace directory (`app/services/expenses/`) requires
   a restart to be recognized, not just Rails' normal development-mode file-change reloading
   (which only re-loads files already known to it). **Rule of thumb: any time a new top-level
   `app/` subdirectory or namespace is introduced, restart the backend container before testing.**
3. Once both were fixed, the remaining "wrong" results in the first full test run (`422` where
   `403` was expected, `null` from a `jq '.status'` pipe on an error body) were not bugs — they
   were downstream of `submit` itself still failing, so expenses stayed in `draft` and every
   later transition correctly failed on the state check before it ever reached the eligibility
   check. Re-running after the fix resolved them all without further changes.
4. **Two of the test script's own expected-status comments were wrong, not the code.** "Unrelated
   employee tries to approve" and "wrong manager tries to approve" both correctly return `404`,
   not `403` — `set_expense` scopes every lookup through `Expense.visible_to(current_user)`
   before any authorization check runs, so a user who can't *see* an expense never reaches the
   eligibility check at all. This is the intended no-leakage behavior from §13.8's comment on
   `set_expense`, confirmed working exactly as designed in Scenario 8 of the test run.

### 13.11 Test script — `test/scripts/test_expense_workflow.sh`

Assumes seeded category IDs `Travel=1, Meals=2, Equipment=3, Training=4, Legacy Perks=5`; verify
with `docker compose exec backend bin/rails runner 'puts Category.pluck(:id, :name)'` first if
category IDs differ, and adjust the `category_id` values below to match.

```bash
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

echo "-> unrelated employee (Sara, different team) tries to approve -> expect 404 (no visibility, so no leakage)"
status_of -X PATCH "$BASE/expenses/$EXP1/approve" -H "Authorization: Bearer $SALES_TOKEN"; echo

echo "-> wrong manager (Karim, manages Sales not Engineering) tries to approve -> expect 404 (same reason)"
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
```

Confirmed passing against the running stack after the two fixes in §13.10 — every scenario
returns its expected status code and payload: auto-approval fires correctly based on the
category limit, self-review is blocked for both managers and admins (with a *different* admin
required for an admin's own expense), wrong-team managers can't touch expenses outside their
team, rejection requires a comment, reopen is owner-only, soft-deleted drafts disappear from
listings while their history survives, review queues are correctly scoped per role, and
out-of-visibility lookups return 404 rather than 403.
