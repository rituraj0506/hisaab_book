# Backend: Auth, Borrowers, Loans — tracker

Status: **built and tested locally — waiting for Atlas dev URI + Postman check**
Code lives in: `backend/hisabbook_backend/`
Source plan: `HisabBook_Backend_Local_Postman_Atlas_Render_Plan.md` (phases 1–3 only)

---

## 1. Ask (5W + H)

| | |
|---|---|
| **What** | REST API for 3 modules: **auth**, **borrowers** (add / list / get / edit, with name, mobile, Aadhaar, PAN, address) and **loans** (create, list, get details). Tests for every module. |
| **Why** | The Flutter app (login, borrowers, new loan, loan details screens) needs a real backend instead of mock data. |
| **Where** | `backend/hisabbook_backend/src/modules/{auth,users,borrowers,loans}` + `config/`, `middlewares/`, `utils/`, `constants/`, `routes/`. Local only. |
| **When** | Now. Payments, settlement, transactions, dashboard, statements later (separate trackers). |
| **Who** | Lender (owner) uses the app. Borrowers never log in. Project owner signs off. |
| **How (done =)** | All endpoints work locally; `npm test` passes; nothing touches a real database during tests. |

---

## 2. Plan and status

### Endpoints (base `/api/v1`) — details in `backend/hisabbook_backend/README.md`

**Auth**
- [x] `POST /auth/register`
- [x] `POST /auth/login`
- [x] `POST /auth/refresh` (rotation; reuse of an old token logs out all devices)
- [x] `POST /auth/logout`
- [x] `GET /auth/me`, `GET/PATCH /users/me`

**Borrowers**
- [x] `POST /borrowers`
- [x] `GET /borrowers` (search, cursor pagination)
- [x] `GET /borrowers/:borrowerId`
- [x] `PATCH /borrowers/:borrowerId`
- [x] `GET /borrowers/:borrowerId/loans`

**Loans**
- [x] `POST /loans`
- [x] `GET /loans` (filter by status / borrower, cursor pagination)
- [x] `GET /loans/:loanId?asOf=` (interest till date, outstanding)

### Tests (`npm test`): 96 passed, 7 todo (payments), 4 suites
- [x] auth.test.js — register/duplicate/validation, login/wrong password/unknown mobile same message, me, missing/garbage/expired/forged token, refresh used as access, refresh rotation + reuse detection, logout, multi-device, health, 404
- [x] borrower.test.js — Aadhaar checksum, create full/minimal, 9 validation cases, duplicate Aadhaar/PAN 409, same Aadhaar across owners OK, forged ownerId ignored, pagination without duplicates, search incl. regex symbols, owner isolation (list/get/edit), PATCH null removes field, duplicate on edit 409
- [x] loan.test.js — interest maths unit tests (30/45/365/360 days, yearly, 1.5%, big amounts, leap year), create + defaults + decimals, 12 validation cases, other owner's borrower 404, forged ownerId ignored, details as of 30 days / 1 year, yearly = monthly, flat, asOf before start 400, owner isolation, list pagination/filters, borrower loans, borrower loan summary
- [x] payment.test.js — `test.todo` list for the next phase
- [x] Checked the isolation tests catch the bug: removing `ownerId` from the borrower lookup made 4 tests fail; restored, all green.

### Still to do in this tracker
- [ ] Fill `MONGODB_URI` in `.env` with the Atlas **dev** database (`hisabbook_dev`) and run `npm run dev`
- [ ] Run the Postman order from the README against localhost
- [ ] `git init` + first commit (project is not a git repo yet)
- [ ] Point Flutter to port 5000 and camelCase fields (separate task)

---

## 3. Risks and open items

- **Aadhaar/PAN in plain text** (owner's decision, 30 Nov 2026). Anyone with database access or a
  database backup can read every number. Recommended before real customer data: encrypt at rest
  and return masked numbers. Logs already hide `aadhaar` and `pan` fields.
- **Test-only workaround:** MongoDB driver 7.9 loads `os` with a dynamic `import()`, which fails in
  jest's sandbox and leaves the handshake empty ("Missing required sub-document 'driver'").
  `tests/helpers.js` passes `runtimeAdapters: { os }` to the connection. The real server is not
  affected. Remove it if a later driver or jest version fixes this.
- Loan creation does not yet write a ledger (transactions) entry; add it with the payments phase.
- Flat interest currently gives the same result as reducing (no payments yet); the difference
  shows once payments exist.
- `npm install` warned that install scripts were blocked (npm 11). bcrypt loads fine (prebuilt);
  mongodb-memory-server downloads its binary on first test run.

## 4. Decisions

| Date | Who | Decision |
|---|---|---|
| 30 Nov 2026 | owner | Only name + mobile required for a borrower; Aadhaar, PAN, address optional (validated when given) |
| 30 Nov 2026 | owner | Aadhaar and PAN stored and returned as plain text |
| 30 Nov 2026 | owner | Interest day-wise with a 30-day month |
| 30 Nov 2026 | owner | API JSON in camelCase |
| 30 Nov 2026 | Claude | Login by mobile + password (matches the Flutter login screen); port 5000 as in the plan |
| 30 Nov 2026 | Claude | Money as integer paise; rate stored in basis points; interest maths in BigInt |
| 30 Nov 2026 | Claude | Mobile numbers may repeat between borrowers (family members share phones); Aadhaar/PAN may not, per owner |
| 2 Dec 2026 | owner | Borrower edit/delete via a Borrower Profile page (option B) |
| 2 Dec 2026 | owner | Delete: blocked while a loan is active; erased if never had a loan; otherwise archived (hidden, restorable) |
| 2 Dec 2026 | owner | A deleted person who comes back is restored, not re-added (one khata per person). Aadhaar/PAN match = must restore; mobile match = lender chooses |
| 2 Dec 2026 | Claude | Edit history kept on the borrower (last 50 entries); Aadhaar/PAN masked to last 4 in history and error details |
| 2 Dec 2026 | Claude | Changing Aadhaar/PAN while a loan is active needs a confirm in the app (not blocked on the server) |

## 5. Log
- 30 Nov 2026: tracker created, plan written, decisions taken.
- 30 Nov 2026: auth, users, borrowers, loans built; 96 tests passing; README written.
- 1 Dec 2026: Flutter auth + Add Borrower wired to the real API; `landmark` added to borrower address.
- 2 Dec 2026: borrower edit history, DELETE, restore, `?status=deleted` list, deleted-person match on create (409 BORROWER_DELETED). Backend 115 tests, Flutter 55 tests passing. Flutter: Borrower Profile, Edit, Deleted borrowers pages.

## Sign-off
- Phase 1–3 (auth, borrowers, loans): ___ / ___ / ___
