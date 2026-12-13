# GROUPMATE+ — Product Requirements Document

> **Plan Together. Manage Together. Settle Smart.**

| Field | Value |
|---|---|
| Status | Draft v0.3 (profile scope amended by ADR 0003) |
| Last updated | 2026-12-13 |
| Owner | Product / Founding team |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md), [SECURITY.md](SECURITY.md), [API_DESIGN.md](API_DESIGN.md), [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) |

---

## 1. Product overview

GROUPMATE+ is an India-first group workspace where friends, families, roommates, office teams and event organizers manage **shared money and shared plans in one place**: an expense ledger, bookings and deposits, tasks, polls, documents, settlements and a final group report.

Platforms:

| Surface | Users | Technology |
|---|---|---|
| Android app | Registered members | Flutter |
| iOS app | Registered members | Flutter |
| Guest Web Portal | People invited by link who have not installed the app | Next.js |
| Admin Web Panel | Internal support and operations staff only | Next.js |

## 2. Target audience

| Segment | Typical group | Main jobs to be done |
|---|---|---|
| Friends on trips | 3–15 people, 2–10 days | Split travel costs, book stays, decide plans, settle at the end |
| Roommates / flatmates | 2–6 people, ongoing | Rent, utilities, groceries, recurring chores |
| Families | 3–20 people, events | Weddings, festivals, pilgrimages, shared purchases |
| Office teams | 5–30 people | Team outings, farewell gifts, offsites, lunch pools |
| Event organizers | 10–50 people (MVP cap; larger events need a different model, Phase 4+) | Collect contributions, pay vendors, track deposits and refunds |

Primary launch persona: **the "group organizer"** — the one person in the group who ends up booking, paying, chasing and reconciling. Secondary persona: **the casual participant** who wants to see what they owe and pay it with minimum effort, ideally without installing anything (served by the Guest Web Portal).

## 3. Problems solved

1. **Fragmented tools.** Groups today use a chat app for decisions, a spreadsheet or a splitting app for money, screenshots for bookings, and memory for tasks. Context is lost between them.
2. **Organizer burden.** One person carries the cognitive and financial load: advances deposits, tracks who paid, chases refunds.
3. **Settlement ambiguity.** "Did you pay me?" — a UPI app shows money moved, but the group ledger does not know. Payments are not reliably matched to debts.
4. **Deposits and refunds get lost.** Booking deposits, cancellations and partial refunds are hard to attribute back to the people who funded them.
5. **Non-app participants.** Not everyone will install an app for one trip; they still need to see their share and confirm payments.
6. **Trust.** Edits to expenses after the fact cause disputes. Groups need an auditable history.

## 4. Core features (full vision)

| Module | Description | Phase |
|---|---|---|
| Accounts & profiles | Google, Sign in with Apple, email, phone OTP (country allowlist); display name, initials avatar, optional UPI ID. Uploaded profile photo in Phase 2 ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)) | 1 (photo: 2) |
| Groups & members | Create groups, roles, invite via link, placeholder members for people not on the app | 1 |
| Expense ledger | Equal, unequal (exact amounts), percentage and custom (weighted shares) splits; multiple payers | 1 |
| Refunds | Refunds linked to original expenses or bookings, credited back to the original beneficiaries | 1 |
| Edit history | Every expense edit creates an immutable revision; voiding instead of hard deletion | 1 |
| Balances & simplified settlement | Net balances per member; suggested minimal set of transfers | 1 |
| Settlements with confirmation | Payer records a payment; receiver confirms. A UPI link click is never treated as proof | 1 |
| Activity feed | Group-visible log of important actions | 1 |
| Offline support | Read cached data and queue new expenses offline | 1 |
| Multiple currencies | Expenses in a foreign currency converted to the group base currency at a locked, recorded rate | 2 |
| Guest Web Portal | Secure, expiring, revocable link access for non-app participants | 2 |
| Tasks & responsibilities | Assign, due dates, status | 2 |
| Polls & decisions | Single/multiple choice polls with deadlines | 2 |
| Bookings & deposits | Track hotel/transport/venue bookings, deposits, refundable amounts, linked expenses | 2 |
| Documents & receipts | Attach receipts and tickets to expenses/bookings | 2 |
| Push notifications | Settlement requests, confirmations, reminders | 2 |
| Final group report | Shareable summary of spend, balances, settlements, bookings | 2 |
| AI features | Receipt OCR, natural-language expense entry, trip summary, categorisation suggestions | 3 |
| Admin Web Panel | Support tooling, abuse handling, audit review | 4 |
| Recurring expenses, budgets, exports | Advanced management | 4 |
| Subscriptions | Premium tier | 5 |

## 5. MVP scope (Phase 1)

### In scope

- Mobile app (Android first, iOS in parallel from the same Flutter codebase).
- Sign-in (decision D-02): Google Sign-In, Sign in with Apple and email sign-in in all countries; phone OTP through an extendable country allowlist, India (+91) only at launch. Firebase UID is the identity. Standard Firebase Authentication tier (Identity Platform deferred, D-03).
- Eligibility (decision D-05): users must be 18+ at the initial launch; neutral age declaration during onboarding ([SECURITY.md](SECURITY.md) §9.1). A self-declaration is not by itself a guarantee of legal compliance; legal review is pending.
- Launch market (decision D-04): India first; international expansion in stages; EU/UK only after GDPR work.
- Groups: create, rename, archive; roles OWNER / ADMIN / MEMBER.
- Members: invite registered users via expiring, revocable invite link; add **placeholder members** (name only) who can later claim their slot.
- Expenses in the **group base currency** (default INR) with:
  - Equal split, unequal (exact) split, percentage split, custom (weighted shares) split.
  - One or more payers.
  - Category, note, date.
- Refunds linked to an original expense (positive amounts, explicit reference to the original and its version, credited back in proportion to the original split by default, never exceeding the original).
- Expense edit and void with full revision history.
- Net balances, per-member breakdown, simplified settlement suggestions.
- Settlement flow: record → receiver confirms/rejects. Optional UPI deep link to open a UPI app; marked **unconfirmed** until the receiver confirms.
- Activity feed.
- Offline: cached reads; expenses and settlements created offline are queued and submitted when online.
- Basic account deletion request flow (see [SECURITY.md](SECURITY.md) §9).

### Explicitly out of MVP

Multi-currency expenses (schema-ready, UI disabled), Guest Web Portal, tasks, polls, bookings, documents/receipt upload, push notifications, reports, AI, admin panel, subscriptions, recurring expenses.

### MVP constraints (initial limits, revisit with data)

| Limit | Value | Reason |
|---|---|---|
| Members per group | 50 | A **product** limit (UX, notification and listener fan-out, balance-document write rate). Document size is not the constraint: the schema supports 200 without change, and the cap can be raised by config after measurement |
| Participants per expense | 50 | Same |
| Max single expense | ₹1,00,00,00,000 (10¹¹ paise); other currencies per `contracts/currencies.json` (all ≤ 10¹³ minor units) | Keeps balances exact on every platform (see [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3) |
| Groups per user | 200 | Abuse control |

## 6. Financial requirements (binding on all phases)

1. All monetary values are stored as **integer minor units** (paise for INR) with an ISO 4217 currency code. Floating-point is never used for money in storage, transport or calculation.
2. All financial mutations are **validated and computed on the server** (Cloud Functions). Clients may compute previews; the server result is authoritative.
3. Split calculation is **deterministic**: the same input always yields the same per-member amounts on every platform. Rounding remainders are allocated by a documented rule and **recorded** on each allocation.
4. For every group, the sum of all member net balances is **exactly zero** in minor units. Any rounding adjustment is explicitly recorded on the allocation that absorbed it, never left as an unexplained residue.
5. Every financial change (create, edit, void, refund, settlement state change) produces an immutable audit record, and every change to balances is one immutable, sequenced, hash-chained ledger-journal entry that can never be applied twice.
6. Refunds are never stored as negative expenses: they reference the original transaction and its version, and cannot exceed it.
7. A UPI link click, app switch or "I've paid" tap is **not proof of payment**. A settlement only affects balances after the receiving member (or an authorised group admin, with audit) confirms it.
8. Financial operations are **idempotent**: a retried request never creates a duplicate expense or settlement.

## 7. Non-functional requirements

| Area | Requirement |
|---|---|
| Performance | Group home screen renders from cache in < 1 s on a mid-range Android device; expense creation round-trip p95 < 2 s on 4G |
| Availability | Rely on Firebase SLAs; app remains usable read-only offline |
| Data residency | `asia-south1` (Mumbai) is the approved planned production region for Firestore, Functions and Storage (decision D-01, [ARCHITECTURE.md](ARCHITECTURE.md) §6). Global users accept roughly +100–250 ms per save (unmeasured), hidden by offline-first UI |
| Security | Least privilege rules, App Check enforced, no secrets in clients; see [SECURITY.md](SECURITY.md) |
| Privacy | Comply with India's Digital Personal Data Protection Act, 2023 and applicable Rules; GDPR baseline before opening to EU/UK users (Q8); 18+ at launch; data minimisation; phone numbers never stored in Firestore or shown to other members |
| Accessibility | Material 3 components, dynamic type, TalkBack/VoiceOver labels, minimum 48dp touch targets, WCAG 2.1 AA contrast on web |
| Localisation | English at launch; architecture ready for Hindi, other Indian languages and international locales (ARB files, no hard-coded strings, directional layout for future RTL); number and currency formatting from the user's locale (₹1,23,456.78 for `en-IN`, $123,456.78 for `en-US`); group time zone for reports and reminders |
| Device support | Android 8.0+ (API 26), iOS 15+ (to confirm against Flutter's current minimums at Phase 1 start) |
| Low-end devices | APK size budget and cold-start budget set in Phase 1; avoid heavy dependencies |
| Observability | Crash reporting, structured server logs with no PII, ledger reconciliation alerts |
| Maintainability | Feature-based modules, ≥ 90% line coverage on ledger domain code, rules tests for every collection |

## 8. Success metrics

North-star: **number of groups that settle up** (reach all-zero balances with confirmed settlements) per week.

| Metric | Definition | Initial target (hypothesis) |
|---|---|---|
| Activation | New user creates or joins a group and records ≥ 1 expense within 24 h | 40% |
| Group activation | Group with ≥ 3 members who each opened the group within 7 days | 50% of created groups |
| Settlement completion | Groups with outstanding balances that reach zero within 30 days of last expense | 35% |
| Confirmation rate | Recorded settlements confirmed by the receiver | 80% |
| Workspace usage (Phase 2+) | Groups using ≥ 1 non-expense module (tasks/polls/bookings) | 25% — validates differentiation |
| Retention | D30 user retention | 20% |
| Quality | Crash-free sessions | ≥ 99.5% |
| Ledger integrity | Reconciliation mismatches in production | **0** (any mismatch is a P1 incident) |
| Sync health | Offline-queued commands that fail permanently | < 0.5% |

All targets are hypotheses to calibrate after the first cohort.

## 9. Competitor analysis

This comparison is based on publicly known positioning of each product as of Phase 0; feature sets and pricing change frequently and **must be re-verified before any external communication**.

| Capability | Splitwise | Tricount | Settle Up | GROUPMATE+ (planned) |
|---|---|---|---|---|
| Group expense splitting (equal / unequal / % / shares) | Yes | Yes (fewer modes) | Yes | Yes |
| Debt simplification | Yes | Yes (settle-up suggestions) | Yes | Yes |
| Multiple currencies | Yes | Yes | Yes | Phase 2 |
| Receipt scanning / itemisation | Yes (paid tier) | Verify | Verify | Phase 3 |
| Browser/web access without installing | Web app (account needed) | Yes — link-based web access | Yes — web app | Phase 2 Guest Portal |
| Offline use | Partial | Yes | Yes (offline-first is a known strength) | Yes |
| Payment integrations | Some regions (verify for India) | bunq ecosystem | Verify | UPI deep link (unverified intent) |
| Tasks / responsibilities | No | No | No | Phase 2 |
| Polls / decisions | No | No | No | Phase 2 |
| Bookings, deposits, refundable amounts | No (as expenses only) | No | No | Phase 2 |
| Refund tracking tied to bookings | Manual | Manual | Manual | Phase 1 (expense) / Phase 2 (booking) |
| Final group report | Export / charts (paid) | Basic | Export | Phase 2 |

**Honest position:**

- Expense splitting, debt simplification, receipt scanning, multi-currency and browser/link access are **table stakes**. Competitors already do them, often well. GROUPMATE+ does not claim them as unique.
- Splitwise has strong brand recognition and network effects in India among urban users. Switching cost for a group is real: everyone has to move together.
- Tricount and Settle Up are lightweight and free or low-cost; "simple" is a feature many users prefer.
- **Our intended differentiation** is an *integrated group workspace* that combines the expense ledger with event planning, tasks and responsibilities, bookings and deposits, polls and decisions, refund tracking and a final group report — so the organizer runs the whole group lifecycle in one place.
- Our India-first angle (UPI-friendly settlement flow, Indian number formatting, phone-OTP sign-in, Indian-language readiness, `asia-south1` hosting) is a convenience advantage, not a moat; global competitors can add these.
- Other India-focused and chat-integrated tools (e.g. expense features inside messaging or payment apps) were **not** analysed in Phase 0 and must be researched.

### Assumptions requiring market validation

| # | Assumption | How to validate |
|---|---|---|
| A1 | Organizers want planning (tasks/polls/bookings) in the same app as money, rather than in their group chat | 15–20 organizer interviews; Phase 2 module usage metric |
| A2 | Casual participants will open a web link but not install an app | Guest Portal funnel: link open → view balance → confirm payment |
| A3 | Receiver-confirmed settlements are acceptable friction | Confirmation-rate metric; interview friction complaints |
| A4 | UPI deep links with pre-filled amounts work reliably for P2P payments across major UPI apps | Device/app test matrix in Phase 1; some UPI apps restrict P2P intent payments — fall back to "copy UPI ID + amount" |
| A5 | Booking deposits and refunds are a frequent, painful problem worth a dedicated module | Interviews with trip/event organizers; competitor review mining |
| A6 | Users will pay for a premium tier, and which features justify it | Phase 5 pricing experiments; willingness-to-pay survey |
| A7 | Groups are willing to switch from an existing app mid-relationship | Import tool demand; win-loss interviews |
| A8 | 50-member cap fits MVP target segments | Group size distribution after launch |
| A9 | Phone OTP is the preferred sign-in method in India, while Google/Apple/email are sufficient elsewhere | Sign-in method split by country; OTP cost vs conversion |

## 10. Open product questions

| # | Question | Owner |
|---|---|---|
| Q1 | ~~Confirm `asia-south1` as the single Firestore region~~ **Decided (D-01): approved** | Architecture + legal |
| Q2 | Should group admins be able to confirm settlements on behalf of a placeholder member? (Proposed: yes, audited) | Product |
| Q3 | Should debt simplification be on by default? (Proposed: on, with per-group toggle) | Product |
| Q4 | Guest permissions: view-only, or allowed to add expenses? (Proposed: view + confirm/record own settlements; adding expenses is a per-invite option) | Product + Security |
| Q5 | Retention period for financial records after account deletion | Legal |
| Q6 | Brand/domain names for guest portal and admin panel. **Deferred** to milestone 1.1 step 8, together with Firebase project ids and the app identifier (P11-D3, P11-D4) | Founders |
| Q7 | FX rate source for Phase 2 (manual entry only vs. a rate provider) | Product + Engineering |
| Q8 | ~~Launch markets~~ **Decided (D-04):** India first; staged expansion; EU/UK after GDPR work | Founders + legal |
| Q9 | ~~Minimum age~~ **Decided (D-05):** 18+ at initial launch; **legal review pending** | Founders + legal |
| Q10 | Identity Platform upgrade — **Deferred (D-03)**; standard Firebase Auth recommended for MVP; upgrade only on a documented trigger with owner approval | Founders + Engineering |
| Q11 | ~~Rounding tie-break~~ **Decided (D-06):** per-group allocation-sequence rotation | Product + Engineering |

Review findings, the decision log (D-01 … D-06) and recommendations are in [PHASE_0_REVIEW.md](PHASE_0_REVIEW.md).
