# ExpenseFlow

Team Expense Reimbursement Platform 

This README tracks the actual state of the project as it's being built, so it can be used without re-explaining context.

---

## 1. Stack & versions (as finalized)

| Layer      | Choice                              |
|------------|--------------------------------------|
| Backend    | Ruby on Rails (API mode) — `ruby:3.4.10-slim` |
| Frontend   | React (Vite) — `node:20-bookworm-slim` |
| Database   | PostgreSQL 16                        |
| Container  | Docker Compose (single `docker compose up`) |

Database name: **`expenza`** (`expenza_development`, `expenza_test`, `expenza_production`) —
renamed from the generic `expenseflow_*` used in early planning.

---

## 2. Repository & branching strategy

```
main       → always-deployable skeleton; only receives merges from develop (or hotfixes)
develop    → integration branch; all feature branches merge here first
feature/*  → one branch per functional slice (see §6 "Next steps")
```

**On `main` so far:**
- Repo skeleton: `/backend`, `/frontend`, `/docs`, `.gitignore`, `README.md`
- `docker-compose.yml` (db + backend + frontend), verified to boot together
- Bare Rails API app (no business logic yet)
- Bare Vite React app (no screens yet)

**On `develop` so far:**
- Same skeleton merged in from `main`, ready for feature branches to build on top

No business logic (auth, models, expense workflow, screens) has been written yet — this stage is
purely "the stack boots and the three containers can talk to each other."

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

---

## 4. Backend notes

- Generated with `rails new . --api --database=postgresql --skip-test --skip-jbuilder`
- Planned gems (to add as features land): `bcrypt`, `jwt`, `rack-cors`, a serializer
  (jsonapi-serializer / blueprinter / alba), `kaminari` for pagination, plus
  `rspec-rails`, `factory_bot_rails`, `faker` in dev/test.
- CORS will be configured via `config/initializers/cors.rb`, allowing
  `FRONTEND_ORIGIN` (`http://localhost:5173`) with credentials.
- Planned routes (`config/routes.rb`) — fixed auth endpoints plus resourceful
  routes for users, teams, categories, expenses, review queue, and reports:
  ```ruby
  namespace :api do
    namespace :v1 do
      post   'auth/login',  to: 'auth#login'
      delete 'auth/logout', to: 'auth#logout'
      get    'me',          to: 'users#me'

      resources :users, only: [:index, :create, :update]
      resources :teams
      resources :categories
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
      get 'reports/summary', to: 'reports#summary'
    end
  end
  ```

## 5. Frontend notes

- Generated with `npm create vite@latest . -- --template react`
- Planned packages: `axios`, `react-router-dom`
- Planned `src/api/client.js` axios instance pointed at `VITE_API_URL`
  (`http://localhost:3000/api/v1`), with `withCredentials: true`
- `.env` holds `VITE_API_URL`

---

## 6. Next steps (feature branches, in order)

1. `feature/auth` — User model + roles enum, JWT login/logout/me
2. `feature/teams-categories` — Team & Category models, admin CRUD
3. `feature/expenses-core` — Expense model, validations, draft CRUD
4. `feature/workflow` — state machine (submit/approve/reject/reopen/reimburse),
   history table, auto-approve policy (3.6 of spec)
5. `feature/notifications` — in-app notification records on state change
6. `feature/frontend-auth` — login screen, auth context, protected routes
7. `feature/frontend-expenses` — list w/ filters+pagination, expense form, detail + history timeline
8. `feature/frontend-review-admin` — review queue, reimburse action, admin report

Each merges into `develop` via PR; `develop` merges into `main` only once the app is demo-ready.

---

## 7. Assumptions & open questions log

*(fill in as decisions are made — the assessment asks for this in the final README)*

- Database name changed from `expenseflow_*` to `expenza_*`.


---

## 8. Known limitations at this stage

- No authentication, authorization, models, or screens implemented yet.
- No tests written yet.
- No ERD or API docs yet (`docs/` folder created but empty).
