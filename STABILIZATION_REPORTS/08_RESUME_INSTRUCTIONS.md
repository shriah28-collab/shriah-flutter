# কাজ আবার শুরু করতে

- Branch: `stabilization`, শুরু main `8169b9f`।
- শেষ ভালো build ও টেস্ট: `64d4019` (debug, APK, AAB)। শেষ emulator: `e0021d4`।
- **পরের কাজ:** TEST ডাটাবেসে ফাইল ১–৫ বসানো।

## ধাপ

1. মালিকের হ্যাঁ নিয়ে TEST-এ `01_security.sql` (প্রজেক্ট ডক `reviews/STABILIZATION_PRIVATE/`), তারপর `supabase/sql/stabilization/02` থেকে `05`।
2. TEST-এ `flutter-login`, `flutter-employee`, `flutter-rba` deploy।
3. commit message-এ `[e2e]` দিয়ে push। ফল `ci-results` branch-এর `branch-stabilization/`-এ।
4. ফেল হলে ঠিক করা; পাস হলে Fixed থেকে Verified করা।
5. TEST-এ ওয়েব অ্যাপের বিক্রি, ফেরত, জমা, বেতন একবার দেখা।
6. তারপর LIVE-এর জন্য মালিকের অনুমতি (`06_BLOCKED_ISSUES.md`)।

## CI-এর শব্দ

`[debug]` `[apk]` `[aab]` build, `[e2e]` emulator, `[fix]` analyzer ও format-এর patch।

## নিয়ম

- public repo: নিরাপত্তার বিস্তারিত, backup বা dump এখানে নয়।
- LIVE-এ আগে ডাটাবেস, তারপর function, তারপর অ্যাপ।
- টাকার টেবিলে লেখা শুধু `lib/data/books.dart` দিয়ে। নতুন লেখা হলে `assets/i18n.tsv`-তে তিন ভাষা।
