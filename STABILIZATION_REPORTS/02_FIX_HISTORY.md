# কোন commit-এ কী হয়েছে

সময় UTC। শুরুর জায়গা: main `8169b9f`।

| Commit | সময় | কাজ |
|---|---|---|
| `2d8c360` | 25 Dec 00:18 | Stabilization branch: quick checks on every push |
| `25518c6` | 25 Dec 00:44 | Stabilization: one source for every money total, one tap one entry, exact numbers, safe loading (Phases 1-4, app side) |
| `85426f5` | 25 Dec 00:46 | Fix compile errors of the last step |
| `5150e60` | 25 Dec 00:52 | Offline edits never overwrite newer ones, reads give up after 30 s, no totals from a partial copy, plain error texts, error reports |
| `4247450` | 25 Dec 00:58 | Phase 5: Back and kept pages, search opens the record, deletes that did nothing are errors, recycle bin for prices and deliveries, app errors page, lists beyond 1000 rows |
| `6d88d7c` | 25 Dec 01:04 | Forms ask before they throw away what was typed; dates of entries end today |
| `5b2ae2c` | 25 Dec 01:09 | Faster lists, pictures, tracking report and offline copies; smaller update files |
| `4cffb8a` | 25 Dec 01:14 | Close input controllers, no late screen updates |
| `82cc762` | 25 Dec 01:14 | Design: one text and corner scale, floating button never covers amounts, whole button texts, one date and money format |
| `675a361` | 25 Dec 01:18 | Quick add, cash sale in one tap, dues reminder, named icon buttons, bigger tap areas |
| `4f53a07` | 25 Dec 01:26 | Every text in Bengali and Arabic, and a check that keeps it so |
| `0597c28` | 25 Dec 01:32 | The remaining labels in Bengali and Arabic |
| `29b02a3` | 25 Dec 01:35 | Fix a name clash |
| `b676c79` | 25 Dec 01:38 | Database: speed rules |
| `bc94230` | 25 Dec 01:41 | Builds of the stabilization branch [debug] [apk] [aab] |
| `094092d` | 25 Dec 01:53 | Saved forms no longer ask to leave, wider end-to-end run, tools for correcting old rows [fix] |
| `ad547da` | 25 Dec 01:57 | One door for money rows; an edit that changed nothing is never shown as saved (ARC-02, FUN) |
| `1faafb3` | 25 Dec 01:59 | Formatter width [fix] |
| `ce59c6f` | 25 Dec 02:04 | Kept pages follow a language or theme change; lint rules that fit this app [fix] |
| `ce9665a` | 25 Dec 02:08 | Analyzer fixes: no screen use after it closed, plain strings, unused imports [fix] |
| `d6a32b5` | 25 Dec 02:10 | CI: patch step without a stash [fix] |
| `5520412` | 25 Dec 02:13 | dart format, 160 columns (no change in what the code does) |
| `9b67c2e` | 25 Dec 02:13 | Big files split at class borders (ARC-04; code only moved) [debug] |
| `a0ff3fb` | 25 Dec 02:18 | Map marks file in the design test [fix] |
| `6e14d70` | 25 Dec 02:20 | Braces around one-line ifs [debug] [apk] [aab] |
| `c3892e9` | 25 Dec 02:38 | Full backup with a restore check (REL-05), Saudi time in two more places (FUN-19) |
| `55de61b` | 25 Dec 02:42 | Salary total: a minus of one employee no longer lowers what must be paid (MON-09) |
| `2058e21` | 25 Dec 02:45 | Stabilization reports: tracker, history, migration, backup, blocked list [e2e] |
| `e262f33` | 25 Dec 03:04 | Fix what the emulator found: closing a sale closed the page below, Ahsan Account did not open, cart report during build, long press on the shop button [e2e] |
| `93da0fb` | 25 Dec 03:39 | Two rows that left the screen in Bengali on a 320 px phone; pictures only at the emulator's own size [e2e] |
| `fca3506` | 25 Dec 04:36 | Found on the screenshots: 390 texts translated, dates in order in Arabic, whole dates and button texts, map name free of buttons, shop card high enough [fix] |
| `cdc1275` | 25 Dec 04:39 | Format [e2e] |
| `e0021d4` | 25 Dec 04:46 | Repeat the emulator run, the build server had no network [e2e] |
| `64d4019` | 25 Dec 05:39 | Arabic date range in one piece, salary word, room beside the calendar icon [debug] [apk] [aab] |

## নিজের ভুল, পরে ধরা পড়ে ঠিক করা

- **বিক্রি এডিট করে বন্ধ করলে নিচের পেজও বন্ধ হয়ে কালো পর্দা আসত।** Emulator-এ ধরা পড়ে, ঠিক, Widget টেস্ট আছে।
- **Ahsan Account পেজ খুলত না** (তারিখ বদলানোর ভুল)। Emulator-এ ধরা পড়ে, ঠিক।
- দোকানের + বোতামে চেপে ধরলে Purchase/Withdraw/Expense মেনু আসত না। ঠিক, টেস্ট আছে।
- POS খোলার সময় Debug-এ ত্রুটি আসত। ঠিক, টেস্ট আছে।
- "সব লেখার অনুবাদ আছে" আগে লেখা ছিল, আসলে ৩৮৬টি বাকি ছিল। এখন আছে, আর নতুন টেস্ট এমন লেখাও ধরে।
- **MON-09** আগে "কোডে করা" লেখা ছিল, আসলে বাকি ছিল। শেষ যাচাইয়ে ধরা পড়ে, এখন টেস্টসহ ঠিক।
- Daily Closing, Invoice ও Website settings সেভ করার পরও "Leave without saving?" আসত। ঠিক, Widget টেস্ট আছে।
- ভাষা বদলালে খোলা রাখা পেজ আগের ভাষায় থাকত। ঠিক।
- Undo script PostgreSQL 16-এ থামত (নতুন ভার্সনের syntax)। ঠিক, আসল সার্ভারে আবার চালানো হয়েছে।
