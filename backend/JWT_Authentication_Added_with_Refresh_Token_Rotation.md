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
  smoke-test endpoints, frontend test page (this document covers it in full — see §12)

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

---

## 7. Seed data

`db/seeds.rb` creates 9 users (2 admins, 2 managers, 5 employees — one deactivated), 3 teams (one
manager runs two teams), 5 categories (one inactive), and a set of expenses covering every
workflow state plus a reopened draft and a soft-deleted draft.

- Expenses are advanced through states with `update_columns`, not through workflow services (not
  built yet); each transition still writes a matching `ExpenseEvent` and owner `Notification`.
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
- The 90-day back-dating rule is evaluated against `submitted_at`, enforced by the (upcoming)
  submission workflow rather than a model validation.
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

## 10. Known limitations at this stage

- Authorization and controllers exist only for authentication + a temporary role-gated smoke
  test; the real resource controllers (teams, categories, expenses) are not built yet.
- No automated tests written yet.
- No API documentation yet (`docs/API.md` not started).
- Workflow services (submit/approve/reject/reopen/reimburse/delete) not implemented yet.
- Expired rows in `refresh_tokens` and `revoked_tokens` are not yet purged automatically — a
  scheduled cleanup job is a good "with more time" addition.
- `AddFieldsToRevokedTokens` is an empty no-op migration, kept only because it was already
  generated and run before the columns were consolidated into `CreateRevokedTokens` — harmless,
  but worth squashing before final submission if migrations are being cleaned up.

## 11. Next up: `feature/teams-categories`

Admin-only CRUD for users, teams and categories, gated with `require_role!(:admin)` — the same
pattern already proven by `SmokeTestController` in §12, now applied to real resources.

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
# Kept rather than deleted because it was already generated and run in
# development; squash it before final submission if a clean migration
# history matters more than preserving the exact commit trail.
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

### 12.10 `app/controllers/api/v1/auth_controller.rb` — final, working version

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
          # This exact token was already rotated away once. Presenting it again
          # means it was copied/stolen — kill every active session for this user.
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
        head :no_content # already invalid — logout is a no-op, not an error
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

### 12.12 `app/controllers/api/v1/smoke_test_controller.rb` (temporary)

```ruby
module Api
  module V1
    # Temporary — proves authentication + role-based authorization end to end
    # before the real resource controllers exist. Remove once
    # feature/teams-categories / feature/expenses-core land.
    class SmokeTestController < ApplicationController
      def anyone
        render json: { message: "Hello #{current_user.name}, any signed-in user can see this." }
      end

      def manager_or_admin
        require_role!(:manager, :admin)
        render json: { message: "Hello #{current_user.name}, you're a manager or admin." }
      end

      def admin_only
        require_role!(:admin)
        render json: { message: "Hello #{current_user.name}, you're an admin." }
      end
    end
  end
end
```

### 12.13 Routes

```ruby
namespace :api do
  namespace :v1 do
    post   'auth/login',   to: 'auth#login'
    post   'auth/refresh', to: 'auth#refresh'
    delete 'auth/logout',  to: 'auth#logout'

    get 'me', to: 'users#me'

    get 'smoke_test/anyone',           to: 'smoke_test#anyone'
    get 'smoke_test/manager_or_admin', to: 'smoke_test#manager_or_admin'
    get 'smoke_test/admin_only',       to: 'smoke_test#admin_only'
  end
end
```

### 12.14 CORS — `config/initializers/cors.rb`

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

### 12.15 Frontend — `src/api/tokenStore.js`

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

### 12.16 Frontend — `src/api/client.js`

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

### 12.17 Frontend — `src/pages/AuthTestPage.jsx`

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

  const callSmoke = async (path) => {
    try {
      const res = await client.get(`/smoke_test/${path}`);
      pushLog(`GET /smoke_test/${path}`, res);
    } catch (err) {
      pushLog(`GET /smoke_test/${path}`, null, err);
    }
  };

  return (
    <div style={{ maxWidth: 760, margin: "2rem auto", fontFamily: "sans-serif" }}>
      <h1>ExpenseFlow — Auth & Authorization Test</h1>

      <section style={{ marginBottom: "1.5rem" }}>
        <h2>1. Login</h2>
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
        <h2>2. Current user</h2>
        <button onClick={callMe} disabled={!tokenPreview}>GET /me</button>
        <pre style={{ background: "#f4f4f4", padding: "0.75rem" }}>
          {me ? JSON.stringify(me, null, 2) : "(not fetched)"}
        </pre>
      </section>

      <section style={{ marginBottom: "1.5rem" }}>
        <h2>3. Authorization checks</h2>
        <div style={{ display: "flex", gap: "0.5rem" }}>
          <button onClick={() => callSmoke("anyone")} disabled={!tokenPreview}>Any signed-in user</button>
          <button onClick={() => callSmoke("manager_or_admin")} disabled={!tokenPreview}>Manager or admin only</button>
          <button onClick={() => callSmoke("admin_only")} disabled={!tokenPreview}>Admin only</button>
        </div>
        <p style={{ fontSize: "0.85rem", color: "#555" }}>
          Log in as different demo users to see 200 vs 403 vs 401. Try "Force refresh" to
          confirm rotation works, then reload the page and click "GET /me" — the access token
          is gone (in-memory only) but the request auto-refreshes via the cookie and succeeds anyway.
        </p>
      </section>

      <section>
        <h2>4. Request log</h2>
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

### 12.18 Authentication approach — for the final submission README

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

Known limitation: expired `revoked_tokens` and `refresh_tokens` rows are not yet purged
automatically — worth a scheduled cleanup job with more time.
```

### 12.19 Debugging notes worth keeping

Two real bugs were hit and fixed while building this branch — recorded here in case either
pattern resurfaces elsewhere in the codebase:

1. **`find_by` does not accept `(sql_string, bind_value)`.** That two-argument form is `where`'s
   syntax, not `find_by`'s, and passing it raised
   `ArgumentError (wrong number of arguments (given 2, expected 1))` from inside Rails' parameter
   parsing — surfaced confusingly as a `400 Bad Request` on `POST /auth/login` rather than a
   clear stack trace pointing at the real cause. Fixed by querying
   `User.find_by(email: params[:email].to_s.downcase.strip)` directly, which also works because
   `User#normalize_email` already lowercases every stored email.
2. **Concern files referenced but never created.** `ApplicationController` included
   `Authenticatable` and `Authorizable` as constants before those files existed on disk in
   `app/controllers/concerns/`, producing `NameError (uninitialized constant
   ApplicationController::Authenticatable)`. Rails autoloading only finds a file that's actually
   present — referencing a module by name in code is not enough to create it. Fixed by creating
   `authenticatable.rb` and `authorizable.rb` (contents in §12.6–12.7), along with the other
   files that were similarly referenced-but-missing at the same time
   (`app/lib/json_web_token.rb`, `app/models/revoked_token.rb`,
   `app/serializers/user_serializer.rb`).

### 12.20 Manual verification (curl)

```bash
# Login
curl -i -c cookies.txt -X POST http://localhost:3000/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"employee@expenseflow.test","password":"Password123!"}'
# 200, access_token + expires_at + user in body, Set-Cookie: expenseflow_refresh_token=...; HttpOnly

# Use the access token
curl -i http://localhost:3000/api/v1/me -H "Authorization: Bearer <access_token>"
# 200 with the user's profile

# Refresh using the cookie jar
curl -i -b cookies.txt -c cookies.txt -X POST http://localhost:3000/api/v1/auth/refresh
# 200, NEW access_token, NEW Set-Cookie (rotation)

# Authorization gates
curl -i http://localhost:3000/api/v1/smoke_test/admin_only \
  -H "Authorization: Bearer <employee_access_token>"
# 403 — employee is not admin

# Deactivated user cannot log in
curl -i -X POST http://localhost:3000/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"inactive@expenseflow.test","password":"Password123!"}'
# 401 "This account has been deactivated"
```

All confirmed working against the running stack: login issues both tokens and sets the cookie,
`/me` and the smoke-test endpoints correctly gate by role, and `/auth/refresh` rotates the
refresh token (verified directly against `RefreshToken` records in the Rails console — each
refresh produces a new row and sets `revoked_at` + `replaced_by_id` on the previous one).
