# ShRiAh ERP — Flutter (Android) app

Android rebuild of the ShRiAh ERP web app (shriah.shop, repo `finalshriah`). Same Supabase
database, same roles and permissions, same business rules; only the client is new.

## Databases

| Build | Database | How |
|---|---|---|
| default | **test** `fauqsskztslvkvheubzh` (dummy data only) | `flutter build apk` |
| live | **live** `zxhdnvvwzaxjeopcpxqx` | `flutter build apk --dart-define=SB_ENV=live` — only after the owner approves |

`lib/core/config.dart` holds the two project URLs and their public anon keys (safe to ship; access
is enforced by Row Level Security). No service keys or passwords belong in this repo.

## Project layout

```
lib/
  main.dart            app start, theme, routes
  core/                session & roles (session, access, rules), Supabase reads (calc), formatting,
                       translations (i18n), export helpers, location tracker, logError (log.dart)
  logic/               pure money/business calculations, no Flutter or DB — unit tested
    vat.dart             invoice VAT (15%) in halalas
    purchase_tax_math.dart  purchase tax entry VAT + payment split
    ledger.dart          wholesale value/receivable, shop cash positions, employee balances
    payroll.dart         advance due on payslips
    profit.dart          daily / monthly / all-time profit (Saudi time)
    daily_closing.dart   daily cash closing totals
  screens/             one file (or folder) per page: shop/, wholesale/, employees/, reports, vault…
  ui/                  shared widgets, top bar, share cards, scanner, tutorial
test/                  unit tests for lib/logic and formatting
integration_test/      end-to-end flows run on an Android emulator in CI
tools/                 CI scripts (Android project setup, signing, e2e runner)
supabase/functions/    edge functions used by the app
```

## AI and Find Image

`supabase/functions/flutter-ai` does all of it; the app only calls `callAi(action, data)` (`lib/core/ai.dart`).

- Secret `ANTHROPIC_API_KEY` (Supabase → Edge Functions → Secrets) turns AI on. Optional: `SERPER_API_KEY`, `BRAVE_API_KEY`;
  picture search keys can also be entered in Settings → Find Image & AI. No key is ever sent to the app.
- Ask ShRiAh AI reads as the signed-in user (Row Level Security) and only tables of pages that user may open (`TABLES` in `ask.ts`).
  It never writes; an entry it proposes opens in the normal shop form.
- Tests: `SUPABASE_URL=http://x.test SUPABASE_SERVICE_ROLE_KEY=x ANTHROPIC_API_KEY=x deno test -A supabase/functions/flutter-ai/`


## Rules for changes

- Money is calculated in halalas (integer) where the web does; rounding matches the web.
- Totals must read **all** rows: wrap aggregate reads in `fetchAllRows(() => query.order('id'))`
  (Supabase returns at most 1000 rows per request).
- Never leave an empty `catch`. Use `logError('where', e, st)`; if the failure would show a wrong
  number, also `toast(..., error: true)`.
- New calculations go in `lib/logic/` with a unit test in `test/`.

## Checks (GitHub Actions, `.github/workflows/build.yml`)

Runs on every push to `main` and `quality-*`, `port-*`, `feat-*` branches:

1. `flutter analyze --no-fatal-infos` — errors **and warnings** fail the build
2. `flutter test` — unit tests
3. build + sign the APK
4. integration tests on an Android emulator (`tools/ci_e2e.sh`, needs the test-login secrets)
5. publish a `build-N` release — **main only, and only when every step passed**

Results are saved to the `ci-results` branch (`latest/` for main, `branch-<name>/` otherwise).

## Local development

```
flutter pub get
flutter analyze
flutter test
flutter run            # test database
```

Flutter 3.50.1 (pinned in `pubspec.yaml` and CI). `pubspec.lock` is committed so builds are repeatable.
