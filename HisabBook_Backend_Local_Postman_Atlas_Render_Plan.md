# HisabBook Backend --- Local Development, Postman Testing & Production Deployment Plan

**Purpose:** Build and test the HisabBook backend locally first, connect
it to MongoDB Atlas, test every API in Postman, and later deploy to
Render (or another Node.js host) with minimal code changes.

**Stack:** Node.js + Express.js + MongoDB Atlas + Mongoose\
**Flutter app:** Connect after the APIs are tested\
**Access model:** Owner account only; borrowers do not log in\
**Financial model:** Flexible repayments. Interest accrues until the
loan is fully cleared, based on an agreed interest/day-count policy.

> This document is the backend implementation plan. It does not claim
> the backend has been implemented or production-tested.

------------------------------------------------------------------------

## 1. Development approach

Use the same codebase and switch only environment configuration:

1.  Build the Express API on your local computer.
2.  Use a dedicated MongoDB Atlas **development database**.
3.  Test APIs in Postman.
4.  Fix validation, authentication, calculations, and owner-data
    security.
5.  Create a separate Atlas **production database/user**.
6.  Deploy the same code to Render.
7.  Set production environment variables in Render.
8.  Run smoke tests against the deployed API.
9.  Connect the Flutter app to the deployed base URL.

**Do not create separate local and production code.** Use environment
variables for database URI, port, secrets, CORS, and environment mode.

------------------------------------------------------------------------

## 2. Backend folder structure

``` text
hisabbook_backend/
├── src/
│   ├── app.js
│   ├── server.js
│   ├── config/
│   │   ├── env.js
│   │   ├── database.js
│   │   └── logger.js
│   ├── routes/
│   │   └── index.js
│   ├── middlewares/
│   │   ├── auth.middleware.js
│   │   ├── validate.middleware.js
│   │   ├── rate_limit.middleware.js
│   │   ├── error.middleware.js
│   │   └── not_found.middleware.js
│   ├── modules/
│   │   ├── auth/
│   │   ├── users/
│   │   ├── dashboard/
│   │   ├── borrowers/
│   │   ├── loans/
│   │   ├── payments/
│   │   ├── transactions/
│   │   ├── settlement/
│   │   └── statements/
│   └── shared/
│       ├── errors/
│       ├── responses/
│       ├── utils/
│       └── constants/
├── tests/
│   ├── unit/
│   ├── integration/
│   └── authorization/
├── scripts/
│   └── create-indexes.js
├── postman/
│   ├── HisabBook_Local.postman_collection.json
│   └── Local.postman_environment.json
├── .env
├── .env.example
├── .gitignore
├── package.json
└── README.md
```

Each feature/module should contain:

``` text
feature/
├── feature.model.js
├── feature.routes.js
├── feature.controller.js
├── feature.service.js
├── feature.repository.js
└── feature.validation.js
```

-   **Routes:** URL and middleware.
-   **Controller:** HTTP request/response.
-   **Service:** business rules and financial calculations.
-   **Repository:** database queries.
-   **Model:** MongoDB schema and indexes.
-   **Validation:** validate body, params and query.

Keep payment/interest calculation out of controllers.

------------------------------------------------------------------------

## 3. Local setup

Install a supported Node.js LTS version and create the project:

``` bash
mkdir hisabbook_backend
cd hisabbook_backend
npm init -y
npm install express mongoose dotenv bcrypt jsonwebtoken zod helmet cors express-rate-limit pino
npm install --save-dev nodemon jest supertest
```

Add scripts in `package.json`:

``` json
{
  "scripts": {
    "dev": "nodemon src/server.js",
    "start": "node src/server.js",
    "test": "jest --runInBand"
  }
}
```

Create: - `src/app.js` --- configure Express, middleware, routes and
error handlers. - `src/server.js` --- load config, connect database,
then start listening. - `src/config/database.js` --- MongoDB
connection. - `src/config/env.js` --- validate environment variables at
startup.

Start locally:

``` bash
npm run dev
```

Local API base URL:

``` text
http://localhost:5000/api/v1
```

Add a health endpoint:

``` http
GET http://localhost:5000/health
```

It should report API health and database connection status without
exposing credentials.

------------------------------------------------------------------------

## 4. MongoDB Atlas setup

Use MongoDB Atlas for both local development and production, but create
**separate databases and database users**.

### Development Atlas database

1.  Create an Atlas project and cluster.
2.  Create a database user with a strong password.
3.  In Network Access, allow your current development IP address.
4.  Copy the driver connection string.
5.  Replace the password placeholder and database name.
6.  Use a development database name such as `hisabbook_dev`.

Example URI format:

``` text
mongodb+srv://<DB_USER>:<DB_PASSWORD>@<CLUSTER_HOST>/hisabbook_dev?retryWrites=true&w=majority
```

Do not paste a real URI or password into source code, Postman
collection, screenshots, or GitHub.

### Production Atlas database

Before deployment: 1. Create a separate production database,
e.g. `hisabbook_prod`. 2. Create a separate least-privilege database
user. 3. Configure Atlas Network Access for the production host. 4. Use
the production URI only in Render environment variables. 5. Enable
backups appropriate to the selected Atlas tier. 6. Test restore/recovery
procedures before relying on production data.

For Render, use the current outbound IP/network guidance of your
selected Render plan. If static outbound IPs are not available, Atlas
may require a broader IP rule; understand the security trade-off and use
strong database credentials. Never expose the database publicly without
access controls.

------------------------------------------------------------------------

## 5. Environment configuration

`.env.example`:

``` env
NODE_ENV=development
PORT=5000
MONGODB_URI=
JWT_ACCESS_SECRET=
JWT_ACCESS_EXPIRES_IN=15m
JWT_REFRESH_SECRET=
JWT_REFRESH_EXPIRES_IN=30d
CORS_ORIGINS=
LOG_LEVEL=debug
```

Local `.env`:

``` env
NODE_ENV=development
PORT=5000
MONGODB_URI=mongodb+srv://.../hisabbook_dev
JWT_ACCESS_SECRET=<long-random-secret>
JWT_ACCESS_EXPIRES_IN=15m
JWT_REFRESH_SECRET=<different-long-random-secret>
JWT_REFRESH_EXPIRES_IN=30d
CORS_ORIGINS=http://localhost:3000
LOG_LEVEL=debug
```

-   `.env` must be in `.gitignore`.
-   Commit only `.env.example` with blank/example values.
-   Use different JWT secrets in development and production.
-   Validate all required environment variables at startup.
-   Server must use `process.env.PORT` because Render provides its port.

------------------------------------------------------------------------

## 6. API modules and implementation order

Base path: `/api/v1`

### Phase 1 --- Auth

-   `POST /auth/register`
-   `POST /auth/login`
-   `POST /auth/refresh`
-   `POST /auth/logout`
-   `GET /auth/me`

Implement password hashing, JWT access token, refresh-session
rotation/revocation, account status checks, request validation and login
rate limiting.

### Phase 2 --- Borrowers

-   `GET /borrowers`
-   `POST /borrowers`
-   `GET /borrowers/:borrowerId`
-   `PATCH /borrowers/:borrowerId`
-   `POST /borrowers/:borrowerId/archive`
-   `GET /borrowers/:borrowerId/loans`

### Phase 3 --- Loans

-   `GET /loans`
-   `POST /loans`
-   `GET /loans/:loanId`
-   `GET /loans/:loanId/transactions`

### Phase 4 --- Payment and settlement

-   `POST /loans/:loanId/payment-preview`
-   `POST /loans/:loanId/payments`
-   `POST /loans/:loanId/settlement-quote`
-   `POST /loans/:loanId/settlement`

### Phase 5 --- Dashboard and statements

-   `GET /dashboard`
-   `GET /loans/:loanId/statement`
-   `GET /loans/:loanId/statement.pdf`
-   `GET /loans/:loanId/statement.xlsx`

Build and test one phase before starting the next.

------------------------------------------------------------------------

## 7. Authentication and owner-specific data

After login, Flutter sends:

``` http
Authorization: Bearer <ACCESS_TOKEN>
```

Auth middleware verifies the token and sets:

``` js
req.user.id
```

Every owner's data query must include this ID:

``` js
Borrower.find({
  ownerId: req.user.id,
  archivedAt: null
});
```

Never trust an `ownerId` supplied by Flutter. For loan/payment/statement
access, query using both resource ID and authenticated owner ID:

``` js
Loan.findOne({
  _id: loanId,
  ownerId: req.user.id
});
```

Return 404 (or consistent 403 policy) if the resource is not owned by
that user. This prevents one account from reading another account's data
by guessing IDs.

------------------------------------------------------------------------

## 8. Flexible interest and repayment rules

The app must support: - Owner gives any principal amount. - Interest
rate is stored with its period (monthly/yearly). - No mandatory EMI or
maturity date. - Borrower can pay any amount on any date. - Borrower may
pay after 1 year, 2 years, or through multiple partial payments. -
Interest continues until the loan is fully cleared. - Payment allocation
and balance are calculated by backend, not Flutter.

Before coding, confirm these business rules: 1. Simple interest on
remaining principal or another method? 2. Monthly rate converted using
fixed 30-day periods or actual calendar days? 3. Does interest accrue up
to and including payment date? 4. Is unpaid interest non-compounding? 5.
Are backdated payments allowed? 6. Can interest rate change during a
loan? 7. What rounding rule is used for rupees/paise?

Recommended simple-interest MVP: - Interest accrues on remaining
principal only. - Unpaid interest does not itself earn interest. -
Payment first clears accrued unpaid interest, then reduces principal. -
Loan closes only when principal and unpaid interest are zero.

Payment processing: 1. Verify loan belongs to owner and is active. 2.
Calculate interest accrued from last accrual date to payment date. 3.
Add accrued interest to unpaid interest. 4. Apply payment to interest
first. 5. Apply remaining payment to principal. 6. Save immutable ledger
transaction and update loan balance atomically. 7. Return allocation and
remaining balance. 8. Close loan if outstanding is zero.

Use decimal-safe money handling (integer paise or Decimal128), not
repeated floating-point calculations. Use idempotency keys so retrying a
payment request cannot create a duplicate payment.

------------------------------------------------------------------------

## 9. MongoDB indexes and scale

Create indexes according to actual queries; review with
`explain("executionStats")`.

Suggested:

``` js
// Users
{ emailNormalized: 1 } // unique if email login enabled
{ mobileNormalized: 1 } // unique if mobile login enabled

// Borrowers
{ ownerId: 1, createdAt: -1, _id: -1 }
{ ownerId: 1, mobile: 1 }

// Loans
{ ownerId: 1, status: 1, createdAt: -1, _id: -1 }
{ ownerId: 1, borrowerId: 1, status: 1 }

// Transactions
{ ownerId: 1, loanId: 1, transactionDate: -1, _id: -1 }
{ ownerId: 1, transactionDate: -1, _id: -1 }

// Payment idempotency
{ ownerId: 1, idempotencyKey: 1 } // unique when key exists
```

Use cursor pagination for borrowers, loans and transaction history. Do
not fetch all records or rely on large `skip` values. Use `.lean()` and
field projection for read-only queries.

For 100,000 registered users, also test concurrent traffic, database
connections and slow queries. User count alone does not establish
capacity.

------------------------------------------------------------------------

## 10. Postman testing plan

Create a Postman collection named `HisabBook API - Local`.

### Environment variables

``` text
baseUrl = http://localhost:5000/api/v1
accessToken =
refreshToken =
borrowerId =
loanId =
```

### Collection order

1.  Health check
2.  Register
3.  Login
4.  Get current user
5.  Create borrower
6.  List borrowers
7.  Create loan
8.  Get loan details
9.  Payment preview
10. Record partial payment
11. Get transaction history
12. Settlement quote
13. Record full settlement
14. Get statement
15. Logout
16. Test protected API without token

After login, save token to Postman environment:

``` js
const body = pm.response.json();
pm.environment.set("accessToken", body.data.accessToken);
```

For protected requests:

``` http
Authorization: Bearer {{accessToken}}
```

Test both success and failure responses. Keep real production
credentials out of exported Postman files.

------------------------------------------------------------------------

## 11. Test cases

### Auth

-   Valid registration returns 201.
-   Duplicate email/mobile returns conflict.
-   Invalid input returns 400.
-   Correct login returns token.
-   Wrong password returns 401.
-   Missing/expired/invalid token returns 401.
-   Refresh rotates token; revoked token is rejected.
-   Logout revokes refresh session.
-   Password hash is never returned.

### Owner isolation

Create two users A and B: - A sees only A's borrowers and loans. - A
cannot read B's borrower/loan by ID. - A cannot post payment to B's
loan. - A cannot read B's transactions or statement. - Forged `ownerId`
in body is ignored. - Dashboard totals are owner-specific.

### Borrowers and loans

-   Create/update/list borrower succeeds with valid data.
-   Missing name/invalid mobile rejected.
-   Borrower belonging to another owner cannot be used for a loan.
-   Invalid principal/rate/date rejected.
-   Flexible loan can be created without EMI/end date.
-   Pagination returns stable pages without duplicates.

### Interest/payment tests

Assume ₹50,000 principal, 5% monthly, 30-day convention: - One 30-day
period, no payment: interest ₹2,500. - 12 periods, no payment: simple
interest ₹30,000; total ₹80,000. - 24 periods, no payment: simple
interest ₹60,000; total ₹1,10,000. - Interest due ₹2,500, pay ₹1,000:
interest paid ₹1,000; unpaid interest ₹1,500; principal unchanged. -
Interest due ₹2,500, pay ₹4,000: interest paid ₹2,500; principal paid
₹1,500; principal becomes ₹48,500. - Next full 30-day period on ₹48,500:
interest ₹2,425. - Exact full settlement closes at zero. - Zero/negative
payment rejected. - Payment before loan start rejected. - Same
idempotency key retried creates one payment only. - Concurrent payment
requests do not cause lost updates. - Database failure leaves no partial
payment/balance update.

### Statements and dashboard

-   Statement totals reconcile with ledger.
-   PDF/XLSX/CSV have correct dates and amounts.
-   Other owner cannot export statement.
-   Empty dashboard returns zero totals.
-   Loan/payment/closure updates dashboard totals correctly.
-   Dashboard for A contains no B data.

### Performance

Use k6 or Artillery with staging data: - 100,000 user records. - Many
borrowers/loans/transactions. - Concurrent login/dashboard/list calls. -
Concurrent payment requests. - Statement exports. Measure p50/p95/p99
latency, RPS, error rate, CPU/memory, DB connections and
examined-vs-returned documents. Set targets after testing the chosen
hosting tier.

------------------------------------------------------------------------

## 12. Local-to-Render deployment with minimal changes

### Local

-   `npm run dev`
-   Local `.env`
-   Atlas development database
-   Postman base URL: `http://localhost:5000/api/v1`

### Render

1.  Push backend code to GitHub.
2.  Create a Render Web Service from repository.
3.  Build command: `npm install` (or `npm ci` if lockfile is committed).
4.  Start command: `npm start`.
5.  Set environment variables in Render dashboard:
    -   `NODE_ENV=production`
    -   `MONGODB_URI` = production Atlas URI
    -   `JWT_ACCESS_SECRET`
    -   `JWT_REFRESH_SECRET`
    -   `JWT_ACCESS_EXPIRES_IN`
    -   `JWT_REFRESH_EXPIRES_IN`
    -   `CORS_ORIGINS` = allowed production origins if applicable
6.  Ensure server listens on Render's assigned port:

``` js
const port = process.env.PORT || 5000;
app.listen(port);
```

7.  Confirm Atlas network access allows the deployed Render service.
8.  Run deployed `/health` and Postman smoke tests.
9.  Configure logs, monitoring, backups and deployment rollback.

**Minimal-change rule:** no hardcoded localhost URLs, database
credentials, port numbers or JWT secrets. Only environment variables and
the base URL should change between local and production.

Do not use a development Atlas database in production. Do not deploy
until auth isolation, payment correctness, backup and restore, and
staging tests pass.

------------------------------------------------------------------------

## 13. Production release checklist

-   [ ] Environment variables validated at startup
-   [ ] `.env` excluded from Git
-   [ ] Separate Atlas dev and production databases/users
-   [ ] Auth and refresh-token tests pass
-   [ ] Every resource query is owner-scoped
-   [ ] Interest/day-count policy documented and approved
-   [ ] Preview and saved payment calculation match
-   [ ] Ledger and balance reconcile
-   [ ] Idempotency and atomic payment tests pass
-   [ ] Indexes deployed and explain plans checked
-   [ ] Cursor pagination implemented
-   [ ] Postman collection passes locally
-   [ ] Staging deployment passes smoke tests
-   [ ] Backup/restore procedure tested
-   [ ] Load test reviewed before scaling claims
-   [ ] Flutter app uses configurable API base URL

**Core principle:** The transaction ledger is the source of truth.
Backend calculates interest, payment allocation, outstanding amount,
settlement and loan closure. Flutter sends inputs and displays the
result.
