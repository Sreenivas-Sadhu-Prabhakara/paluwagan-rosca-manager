# Paluwagan Manager — rotating savings circles with a ledger that balances

A paluwagan runs on a notebook and on trust. This app keeps the notebook part honest: the
hulog, the payout order, who has paid each cycle, the GCash reminders, and an **append-only,
hash-chained ledger** that every member can hold a copy of and check later.

Every amount is a whole number of **centavos** in an `int`. Nothing in this app is a
floating-point peso, so the contributions and the payouts balance to the last centavo.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Start a circle.** Name, hulog per member per cycle, how often it collects (weekly,
  every two weeks, kinsenas, monthly), the first collection date, and the members **in
  payout order** — or draw lots (bunutan) and let the app shuffle them.
- **Collect.** One screen per cycle: who has paid, who is short, how much of the pot is in.
  Part payments are allowed; an overpayment is refused with the exact balance named.
- **Release the pot.** The pot is always members × hulog, always to whoever holds that turn.
  If it is released before everything is in, the app records the **shortfall the organiser
  advanced (abono)** on the payout line, so the abono is never lost in the arithmetic.
- **Swap turns.** Two turns can be exchanged if neither pot has been released. The swap is
  a ledger entry, not a quiet edit.
- **Reminders you send.** A message in Tagalog or English naming the balance, the due date,
  who receives this round, and your GCash number. The app writes it; you send it from your
  own chat app. It also writes a **roll call** for the group chat.
- **A ledger nobody can quietly rewrite.** Every entry carries the SHA-256 of its content
  and of the entry before it. There is no edit and no delete — a mistake is corrected by a
  **void entry with a reason**, which stays visible. The whole circle shares as text, or
  exports as CSV.
- **Check a code.** A member who noted the short code of entry #7 last month can type it
  back in; the app says whether entry #7 still carries it.
- **Offline, on this phone only.** No account, no server, no analytics, no network calls.

## Who it's for

Co-worker and barkada paluwagan circles, sari-sari networks and small savings groups in the
Philippines — and the one person in each who holds the money and gets blamed when the
notebook and the memory disagree.

It is built for that person: a cheap phone, a group chat, and members who want to see the
numbers themselves.

## The rules it implements

The circle's own rules, enforced on every entry before it reaches the ledger
([`lib/domain/circle.dart`](lib/domain/circle.dart)):

| Rule | What the app does |
| --- | --- |
| Everyone contributes, everyone receives once | One cycle per member; the pot is `members × hulog`; each member holds exactly one turn |
| The pot goes to whoever holds the turn | A payout to anybody else is refused by name — swap the turns first |
| A pot is released once | A second payout for the same cycle is refused |
| No one pays more than they owe for a cycle | An overpayment is refused with the balance named; part payments are allowed |
| A paid-up member is never chased | `collectReminder` returns nothing when the balance is zero |
| An early payout is an organiser advance | The uncollected amount is stored on the payout line as `short` and re-checked on every replay |
| Turns move only before the money does | A swap touching an already-released cycle is refused |
| Nothing is edited, nothing is deleted | Corrections are void entries carrying a reason; the voided line stays in the ledger |
| History cannot be rewritten quietly | Each entry hashes its content plus the previous hash; a changed entry breaks every code after it, and a circle whose chain fails accepts no new entries |

Named Philippine rules this tool is written against. **Verify current rules before relying
on any of this — it is software, not legal advice:**

| Rule | Why it applies here | What the app does |
| --- | --- | --- |
| **Republic Act No. 10173 — Data Privacy Act of 2012** | A list of members, their contributions and a GCash number is personal information, and the organiser holding it is a personal information controller | Collects the minimum that the circle needs (a name, optionally the organiser's own mobile number), keeps everything on the organiser's own phone, makes no network calls, and shares only what the organiser chooses to copy or send |
| **Republic Act No. 8791 — General Banking Law of 2000** | Taking deposits from the public is a banking activity requiring BSP authority | The app is for an informal, closed savings circle among people who know each other. It is **not** a deposit product: contributions are not deposits, the organiser is not holding them on demand, and nothing here pays or calculates interest |
| **Republic Act No. 3591 — the PDIC charter** (deposit insurance) | Members routinely assume their money is protected the way a bank deposit is | The app states plainly that paluwagan money is **not insured**: it is money among members, and if a member or the organiser defaults, no one reimburses it |
| **Republic Act No. 9474 — Lending Company Regulation Act of 2007** | Lending money to the public at interest is a regulated activity | The app has no interest, no service charge and no late fee. An early payout is recorded as an advance by the organiser, repayable at face value, never as a loan at a rate |

Thresholds, registration duties and reporting obligations change. The app hard-codes none
of them, and it states no amount, rate or deadline that it did not get from the organiser.

## Build & run

Flutter 3.44 or newer with Dart 3.12.

```sh
flutter pub get
flutter run                 # on a connected phone, an emulator, or Chrome

flutter test                # every circle, ledger, money and date rule
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build apk --release # Android
flutter build web --release # a browser; the book stays in that browser
```

Three packages, each doing something the app cannot do itself:
[`crypto`](https://pub.dev/packages/crypto) for SHA-256,
[`shared_preferences`](https://pub.dev/packages/shared_preferences) for the one stored
document, and [`share_plus`](https://pub.dev/packages/share_plus) to hand a message to the
phone's own share sheet. Everything else is Flutter and the Dart SDK.

### How it is laid out

| Folder | What is in it |
| --- | --- |
| `lib/domain/` | Pure Dart, no Flutter import: money, dates, the hash chain, the circle rules, the reminder wording, the statement and CSV |
| `lib/data/` | The one stored JSON document, and the store that decides when to write it |
| `lib/ui/` | The screens |
| `test/` | 92 tests, most of them on `lib/domain/`; `domain_purity_test.dart` fails if anything in `lib/domain/` ever imports Flutter |
| `docs/` | The explainer site published on GitHub Pages |

## Scope and accuracy — what it does **not** do

- **It does not move money.** It never talks to GCash, to a bank, or to any server. Members
  pay in their own GCash app or in cash, and the organiser then marks it paid. The reference
  number is typed in by hand and is **not verified** against anything.
- **It does not send messages.** It writes the reminder and the roll call; the organiser
  sends them from their own Messenger, Viber or SMS, under their own name.
- **The ledger is tamper-evident, not tamper-proof.** The chain proves that a history
  somebody has already seen has not been edited. Someone determined could rebuild a whole
  new chain from scratch — but its codes would not match the ones members already hold,
  which is the point of sharing them. The short code is 32 bits: enough to catch an edited
  history among people who know each other, not to resist a search for a collision.
- **It is one phone's book.** There is no sync and no second copy. Members can hold the
  shared statement as a record, but they cannot write to the book. If the phone is lost or
  reset, the book goes with it — the shared statement and the CSV export are the only
  backup, and the organiser has to remember to take them.
- **It records the circle; it does not run it.** No interest, no penalties, no late fees, no
  credit scoring, no tax or BIR filing, and no enforcement when somebody stops paying.
- **It is not a bank and the money is not insured.** A paluwagan is members' money among
  members. If someone defaults, the circle absorbs it.
- **It does not give legal advice.** The rules table above is the author's reading of named
  Philippine statutes, not a compliance opinion. Check the current rules.

## Licence

MIT — see [LICENSE](LICENSE). Part of **Open MSME**, open-source tools for micro and small
businesses in India and the Philippines.
