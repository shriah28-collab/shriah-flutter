# ১১৭ সমস্যার তালিকা

- ✅ **Verified** (৭১): টেস্টে প্রমাণিত (অ্যাপের টেস্ট, বা LIVE ও TEST-এর নিয়মের লোকাল কপিতে)।
- 🟦 **Fixed** (৩৬): কোডে ঠিক, build পাস। ওই কাজটা এখনও ফোনে বা TEST-এ চালিয়ে দেখা হয়নি।
- 🟨 **In Progress** (৫): একটা অংশ শেষ, বাকিটা লেখা আছে।
- ⛔ **Blocked** (৫): মালিকের কিছু লাগবে।

**LIVE-এ এর একটাও চালু হয়নি।** TEST ডাটাবেসে শুধু প্রথম ছোট অংশ বসেছে।

| ID | সমস্যা | Priority | Status | Commit |
|---|---|---|---|---|
| SEC-01 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P0 | ✅ Verified | প্রজেক্ট ডক |
| SEC-02 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P0 | ✅ Verified | প্রজেক্ট ডক |
| SEC-03 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P1 | ⛔ Blocked | 25518c6 |
| SEC-04 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P1 | ✅ Verified | প্রজেক্ট ডক |
| SEC-05 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P1 | ✅ Verified | 25518c6 |
| SEC-06 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P1 | ✅ Verified | 25518c6 |
| SEC-07 | আপডেট ফাইলের উৎস | P1 | ✅ Verified | 25518c6 |
| SEC-08 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P1 | 🟦 Fixed | 25518c6 |
| SEC-09 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | 🟦 Fixed | 25518c6 |
| SEC-10 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | ✅ Verified | প্রজেক্ট ডক |
| SEC-11 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | ⛔ Blocked | প্রজেক্ট ডক |
| SEC-12 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | ✅ Verified | প্রজেক্ট ডক |
| SEC-13 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | 🟦 Fixed | 25518c6 |
| SEC-14 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | 🟦 Fixed | 25518c6 |
| SEC-15 | নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে) | P2 | ✅ Verified | 25518c6 |
| REL-01 | কর্মীর ফোনে অ্যাপ ক্র্যাশ করলে কেউ জানতে পারে না | P1 | ✅ Verified | 5150e60 |
| REL-02 | পুরনো ভার্সন বন্ধ করার উপায় নেই | P1 | ✅ Verified | 25518c6 |
| REL-03 | ধাপে ধাপে ছাড়া (staged) বা আগের ভার্সনে ফেরার ব্যবস্থা নেই | P2 | ✅ Verified | 25518c6 |
| REL-04 | LIVE-এর কাজের ইতিহাস ৭ দিন পরেই মুছে যায়, তাই ভুল ধরার প্রমাণও হারাচ্ছে | P0 | ✅ Verified | প্রজেক্ট ডক |
| REL-05 | Backup হয়, কিন্তু সেটা দিয়ে পুরো সিস্টেম ফেরানো যাবে না | P0 | ⛔ Blocked | c3892e9 |
| DAT-01 | ইউজার মুছলে তার তৈরি Price Compare পণ্য ও দামও চিরতরে মুছে যায় | P0 | ✅ Verified | 25518c6 |
| DAT-02 | পণ্যের নাম বা দাম এডিট করলে স্টক পুরনো সংখ্যায় ফিরে যায় | P0 | ✅ Verified | 25518c6 |
| DAT-03 | Save-এ দুবার চাপ পড়লে একই পেমেন্ট দুবার সেভ হয় | P0 | ✅ Verified | 25518c6 |
| DAT-04 | ছবি আপলোড ফেল করলে আবার Save চাপলে Cash Received দুবার জমা হয় | P0 | 🟦 Fixed | 25518c6 |
| DAT-05 | অফলাইনের পুরনো এডিট অন্যের নতুন এডিট মুছে দেয় | P1 | ✅ Verified | 5150e60 |
| DAT-06 | ডুপ্লিকেট চিহ্ন দেওয়া সারিও ইমপোর্ট হয় | P1 | 🟦 Fixed | 25518c6 |
| MON-01 | স্টক গোনা শেষ করার পর স্টক দুবার বদলে যেতে পারে | P0 | ✅ Verified | 25518c6 |
| MON-02 | দোকানের "Total Sale" বেশি দেখায়; POS লেখা থাকলে প্রায় দ্বিগুণ | P0 | ✅ Verified | 25518c6 |
| MON-03 | Wholesale Profit রিপোর্টে খরচ ০, তাই পুরো বিক্রিই লাভ দেখায় | P0 | ✅ Verified | 25518c6 |
| MON-04 | Net Profit কার্ড ডিসকাউন্ট ও ফ্রি পিস বাদ দেয় না | P0 | ✅ Verified | 25518c6 |
| MON-05 | Advance কাটার বিলে মাল ফেরত এলে বাকি কমে না | P0 | ✅ Verified | 25518c6 |
| MON-06 | খরচের ফর্মে কাস্টমারের বাকি কম দেখায় | P0 | ✅ Verified | 25518c6 |
| MON-07 | ডিসকাউন্ট দেওয়া বিল ফেরত নিলে বেশি টাকা ফেরত যায় | P0 | ✅ Verified | 25518c6 |
| MON-08 | বেতনের চেয়ে বেশি advance কাটলে কর্মীর বাকি হারিয়ে যায় | P0 | ✅ Verified | 25518c6 |
| MON-09 | "Total to pay" কম দেখায়, কারণ ঋণাত্মক বেতনও যোগ হয় | P0 | ✅ Verified | 55de61b |
| MON-10 | বেতন থেকে advance কাটাকে নগদ টাকা আসা ধরে | P0 | ✅ Verified | 25518c6 |
| MON-11 | অফলাইনে মোট হিসাব শুধু শেষ ৯০ দিনের | P0 | ✅ Verified | 5150e60 |
| MON-12 | কোনো অংশ লোড না হলে নীরবে ০ দেখায়, Daily Closing ভুল সেভ হতে পারে | P0 | ✅ Verified | 25518c6 |
| MON-13 | Receivable ০ দেখায়, অথচ দুই কাস্টমারের কাছে ৪০৬ পাওনা | P0 | ✅ Verified | 25518c6 |
| MON-14 | একই মাসের লাভ অ্যাডমিনের কাছে −১,৫৩৭, Wholesaler-এর কাছে +৩০৬ | P0 | ✅ Verified | 25518c6 |
| MON-15 | অফলাইনে মোছা এন্ট্রি অপেক্ষায় থাকলে তালিকার বাকি অংশ বাদ পড়ে | P0 | ✅ Verified | 25518c6 |
| MON-16 | কোম্পানির opening লোড না হলে নীরবে ১,৭৫,০০০ ধরে | P0 | 🟦 Fixed | 25518c6 |
| MON-17 | মাস বেছে নিলে মোট শুধু প্রথম ১,০০০ এন্ট্রির | P0 | ✅ Verified | 25518c6 |
| MON-18 | কাস্টমার রিপোর্টের "Due" আসল বাকি নয় | P0 | 🟦 Fixed | 25518c6 |
| MON-19 | কাস্টমারের দেওয়া টাকা "PAYMENT OUT −" হিসেবে লাল দেখায় | P0 | ✅ Verified | 25518c6 |
| MON-20 | ভুলভাবে লেখা সংখ্যা চুপচাপ ০ হয়ে সেভ হয় | P0 | ✅ Verified | 25518c6 |
| MON-21 | মাস বন্ধ করার পরও বিক্রি, জমা, বেতন, ক্রয় বদলানো যায় | P0 | ✅ Verified | 25518c6 |
| MON-22 | ইনভয়েসের মোট আদায়ের চেয়ে ১ হালালা আলাদা হয় | P2 | ✅ Verified | 25518c6 |
| MON-23 | VAT-এ ডিসকাউন্ট ধরা হয় না, ইনভয়েসেও ডিসকাউন্টের লাইন নেই | P2 | ✅ Verified | 25518c6 |
| MON-24 | ১.৫ পরিমাণে চাপ দিলে ২ হয়ে যায় | P2 | ✅ Verified | 25518c6 |
| MON-25 | চলতি মাস শেষ হওয়ার আগেই Close করা যায় | P2 | ✅ Verified | 25518c6 |
| MON-26 | ফেরত নেওয়া পরিমাণের নিচে বিক্রি এডিট করা যায় | P2 | ✅ Verified | 25518c6 |
| MON-27 | বাতিল বিক্রি ও একই পণ্যের দুই লাইনে ফেরতের সীমা ঠিক নেই | P2 | ✅ Verified | 25518c6 |
| MON-28 | Opening ঘরে হালালা বাদ দিয়ে দেখায়, Save করলে হারায় | P2 | 🟦 Fixed | 25518c6 |
| MON-29 | কাস্টমারের Credit limit সেট করা যায়, কিন্তু বিক্রির সময় কেউ দেখে না | P2 | ✅ Verified | 25518c6 |
| MON-30 | বেতন দিলে সেটা লাভ বা ক্যাশ কোনোটা থেকেই বাদ যায় না | P0 | ✅ Verified | 25518c6 |
| FUN-01 | LIVE ডাটাবেসে `track_places` টেবিলই নেই | P1 | ✅ Verified | 25518c6 |
| FUN-02 | Sales & Delivery কর্মীর ড্যাশবোর্ড সব সময় ত্রুটি দেখায় | P1 | 🟦 Fixed | 4247450 |
| FUN-03 | ইনভয়েসের সময় ৩ ঘণ্টা বেশি ছাপে, রাত ৯টার পর তারিখও বদলে যায় | P1 | ✅ Verified | 25518c6 |
| FUN-04 | মোছা না গেলেও "Moved to Recycle Bin" দেখাতে পারে | P1 | ✅ Verified | 4247450, ad547da |
| FUN-05 | ধীর নেটে লোডিং ঘুরতেই থাকে, কোনো সময়সীমা নেই | P1 | ✅ Verified | 5150e60 |
| FUN-06 | দ্রুত লিখলে পুরনো ফল থেকে যায়; বন্ধনী ( ) দিলে খোঁজা ভাঙে | P2 | ✅ Verified | 4247450 |
| FUN-07 | `limit(2000)` লেখা, কিন্তু সার্ভার ১,০০০-এর বেশি দেয় না | P2 | 🟦 Fixed | 4247450 |
| FUN-08 | Purchase-এর "Save & Print" ছাপে না | P2 | 🟦 Fixed | 4247450 |
| FUN-09 | ছবি বা তালিকা লোড না হলে কিছুই বলে না, ফাঁকা দেখায় | P2 | 🟦 Fixed | 4247450 |
| FUN-10 | খোঁজার ফলে চাপলে শুধু পাতা খোলে, ওই রেকর্ড নয় | P2 | 🟦 Fixed | 4247450 |
| FUN-11 | কিছু লোড ও সেভে ত্রুটি ধরা বা দুবার চাপ আটকানো নেই | P2 | 🟦 Fixed | 25518c6 |
| FUN-12 | পুরো সেটিংস একসঙ্গে লেখে; Import-এ যেকোনো ঘর ঢোকে | P2 | ✅ Verified | 25518c6 |
| FUN-13 | ২১০০ সাল পর্যন্ত ভবিষ্যৎ তারিখে এন্ট্রি দেওয়া যায় | P2 | ✅ Verified | 6d88d7c |
| FUN-14 | পণ্য মুছলে সব পুরনো দামসহ চিরতরে যায়, Recycle Bin নেই | P2 | ✅ Verified | 4247450 |
| FUN-15 | একসঙ্গে লেখায় PathNotFound ত্রুটি | P3 | 🟦 Fixed | 5150e60 |
| FUN-16 | দুই ধাপের লেখা মাঝপথে থামলে আধা অবস্থায় থাকে | P3 | ✅ Verified | 4247450 |
| FUN-17 | Load more-এ একই সময়ের এন্ট্রি বাদ যেতে পারে | P3 | 🟦 Fixed | 4247450 |
| FUN-18 | অনুমতি লোড হওয়ার আগে POS-এ crash হতে পারে | P3 | 🟦 Fixed | 4247450 |
| FUN-19 | দু-এক জায়গায় ফোনের সময় ধরে, সৌদি সময় নয় | P3 | 🟦 Fixed | 4247450, c3892e9 |
| FUN-20 | ডেলিভারি এন্ট্রি চিরতরে মোছে, ফেরানো যায় না | P3 | ✅ Verified | 4247450 |
| UX-01 | Back চাপলে আগের পেজ নয়, সোজা Home; ট্যাব বদলালে সব আবার লোড | P1 | ✅ Verified | 4247450 |
| UX-02 | ভুল করে Back বা ✕ চাপলে লেখা হারায় | P1 | ✅ Verified | 6d88d7c, 094092d |
| UX-03 | ডাটাবেসের ইংরেজি ত্রুটি সরাসরি কর্মীর সামনে আসে | P2 | ✅ Verified | 5150e60 |
| UX-04 | ১০টির ১টি গোনা হলেও Approve চালু থাকে | P2 | 🟦 Fixed | 4247450 |
| PERF-01 | সাপ্তাহিক রিপোর্ট খোলা থাকলে প্রতি ১৫ সেকেন্ডে ৭ দিনের সব পয়েন্ট আবার নামে | P2 | 🟦 Fixed | 5b2ae2c |
| PERF-02 | প্রতিবার পুরো ইতিহাস নামিয়ে ফোনে যোগ করা হয় | P2 | 🟦 Fixed | 25518c6 |
| PERF-03 | তালিকার সব সারি একসঙ্গে তৈরি হয় | P2 | ✅ Verified | 5b2ae2c |
| PERF-04 | অফলাইন কপি মূল থ্রেডে খোলে, সব টেবিল মেমরিতে থাকে | P2 | 🟦 Fixed | 5b2ae2c |
| PERF-05 | প্রতি ১৫ সেকেন্ডে সর্বোচ্চ মানের GPS + wake lock | P2 | 🟦 Fixed | 5b2ae2c |
| PERF-06 | APK ৭৫ MB; ভেতরে অচল x86_64 অংশ ৫.৯ MB | P2 | ✅ Verified | 5b2ae2c |
| PERF-07 | ৭৩টি বাড়তি policy, ১১টি ধীর RLS, ১৫২টি অব্যবহৃত index | P2 | 🟨 In Progress | b676c79 |
| PERF-08 | Sheet খোলা থাকলে প্রতি ফ্রেমে পুরো গাছ মাপে | P3 | 🟦 Fixed | 5b2ae2c |
| PERF-09 | ছোট ছবিতেও পুরো মাপের ছবি মেমরিতে নেয় | P3 | 🟦 Fixed | 5b2ae2c |
| ARC-01 | একই সংখ্যার সূত্র ৩-৪ জায়গায় আলাদা লেখা | P2 | ✅ Verified | 25518c6 |
| ARC-02 | ৬১টি স্ক্রিন সরাসরি ডাটাবেস ডাকে, মাঝে কোনো স্তর নেই | P2 | 🟨 In Progress | ad547da |
| ARC-03 | ৬১টি controller বন্ধ করা হয় না, ২৮ জায়গায় await-এর পর mounted দেখা হয় না | P2 | 🟦 Fixed | 4cffb8a, ce9665a |
| ARC-04 | ৩২টি ফাইল ৫০০ লাইনের বেশি, ৮৩৪ লাইন ২০০ অক্ষরের বেশি লম্বা | P2 | 🟨 In Progress | 5520412, 9b67c2e |
| ARC-05 | analyze-এ ২৬০টি info, ৭২টি পুরনো API | P3 | 🟨 In Progress | ce9665a, 6e14d70 |
| DEP-01 | ৩৪টি package পুরনো | P2 | ⛔ Blocked | — |
| TST-01 | সবচেয়ে ঝুঁকির হিসাবগুলোর কোনো টেস্ট নেই | P1 | ✅ Verified | 25518c6 → 64d4019 |
| TST-02 | E2E শুধু এক মাপ, এক ভাষা, তিন রোলে চলে | P2 | ✅ Verified | 094092d, 93da0fb |
| TST-03 | E2E প্রতিবার TEST-এ ডাটা ফেলে যায় (৯০ দোকান, ৮৬ ডকুমেন্ট) | P3 | ✅ Verified | 094092d, 93da0fb |
| UI-01 | ভাসমান + বোতাম টাকার অঙ্ক ও অন্য বোতাম ঢেকে দেয় | P2 | ✅ Verified | 82cc762 |
| UI-02 | বোতাম, নাম ও টাকার অঙ্ক কেটে যায় | P2 | ✅ Verified | 82cc762, 93da0fb, fca3506 |
| UI-03 | লোকসান সবুজ রঙে, ওপরে ওঠা তীরসহ দেখায় | P2 | 🟦 Fixed | 82cc762 |
| UI-04 | মানচিত্রের বোতাম OpenStreetMap-এর নাম ঢেকে দেয় | P2 | ✅ Verified | 82cc762, fca3506 |
| UI-05 | তারিখ ও টাকার লেখা একেক জায়গায় একেক রকম | P2 | ✅ Verified | 82cc762, fca3506 |
| UI-06 | ফন্ট ৩৩ মাপের, কোণা ২২ রকম, ১১৩টি রঙ কোডে লেখা | P2 | ✅ Verified | 82cc762 |
| UI-07 | একা পড়ে থাকা ⋮ বোতাম, কাটা ট্যাব ("Yesterda", "Purchas") | P3 | ✅ Verified | 82cc762 |
| UI-08 | ভেতরের নাম "warehouse_ledger" ও emoji আইকন মেশানো | P3 | 🟦 Fixed | 82cc762 |
| UI-09 | একই কাজের দুই বোতাম: "Refresh Report" ও "Re-generate"; "Receivable" লেখা জায়গায় আসলে Received | P3 | 🟦 Fixed | 82cc762 |
| A11Y-01 | সাদা লেখা ও রঙিন লেখার স্পষ্টতা কম | P2 | 🟦 Fixed | 25518c6 |
| A11Y-02 | TalkBack-এ অনেক বোতামের নাম নেই | P2 | ✅ Verified | 675a361 |
| A11Y-03 | ফোনে লেখা বড় করলে স্থির মাপের জায়গা থেকে লেখা বেরিয়ে যেতে পারে | P2 | 🟦 Fixed | 675a361 |
| A11Y-04 | কিছু বোতাম ৪৮×৪৮-এর চেয়ে ছোট, ১৯১ জায়গায় লেখা ১১ px-এর কম | P2 | 🟦 Fixed | 675a361 |
| I18N-01 | ১,৬৬৮ লেখার ৮৯৩টির বাংলা/আরবি নেই, ইংরেজিই থাকে | P1 | ✅ Verified | 4f53a07, 0597c28, fca3506 |
| ENH-01 | দ্রুত বিক্রি: "নগদে পুরো পরিশোধ" এক বোতামে সেভ | P4 | 🟦 Fixed | 675a361 |
| ENH-02 | নিচের বারের মাঝে বড় "+" দিয়ে সব নতুন এন্ট্রি | P4 | 🟦 Fixed | 675a361 |
| ENH-03 | Dark mode | P4 | ⛔ Blocked | — |
| ENH-04 | স্ক্যানের জানালা ও দরকারি কোড-ধরন বেঁধে দেওয়া | P4 | 🟨 In Progress | 675a361 |
| ENH-05 | বাকি আদায়ের তালিকা: পুরনো বাকি আগে, এক চাপে WhatsApp | P4 | 🟦 Fixed | 675a361 |

## প্রতিটির বিস্তারিত

### SEC-01: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P0 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৫টি)

### SEC-02: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P0 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### SEC-03: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P1 · Status: ⛔ Blocked · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: tools/ci_sign_apk.sh, .github/workflows/protect-signing-key.yml
- Fix: কোড তৈরি। মালিকের একটা GitHub secret ও এক চাপ লাগবে।
- Test: চালানো হয়নি (secret নেই)

### SEC-04: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P1 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৬টি)

### SEC-05: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়), supabase/functions/flutter-employee/security.ts
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক; function type-check পাস, deploy হয়নি

### SEC-06: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়), lib/screens/activity_screen.dart
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৬টি)

### SEC-07: আপডেট ফাইলের উৎস
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: lib/core/app_update.dart, tools/release.json, tools/ci_publish_legacy.sh
- Fix: আপডেট ফাইল যে প্রজেক্টের অ্যাপ, সেখান থেকেই আসে; বাইরের link নেয় না।
- Test: Unit: SEC-07

### SEC-08: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P1 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: lib/core/rules.dart, supabase/functions/flutter-employee/employee.ts, flutter-login/index.ts
- Fix: নিয়ম লোড না হলে শেষ জানা নিয়ম, না থাকলে সবচেয়ে কম অনুমতি।
- Test: কোড ও type-check; ফোনে চালানো হয়নি

### SEC-09: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: lib/core/login_store.dart, tools/ci_prepare_android.sh
- Fix: লগইন token এনক্রিপ্ট করা জায়গায়; ফোনের backup-এ যায় না।
- Test: Release APK তৈরি হয়; আসল ফোনে দেখা হয়নি

### SEC-10: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### SEC-11: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: ⛔ Blocked · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: function-এর অংশ ঠিক করা। ফাঁস-হওয়া-পাসওয়ার্ড যাচাই Supabase-এর পেইড প্ল্যানে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক; বাকি অংশ Blocked

### SEC-12: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ডাটাবেসের নিয়ম ঠিক করা হয়েছে। বিস্তারিত প্রজেক্ট ডকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### SEC-13: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: lib/core/session.dart
- Fix: একটা ধাপ ফেল করলেও ফোনের ডাটা মোছার ধাপ চলে।
- Test: কোড; অফলাইন ফোনে চালানো হয়নি

### SEC-14: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: lib/core/location_tracker.dart
- Fix: জমে থাকা লোকেশন এখন প্রতি ইউজারের আলাদা খাতায়।
- Test: কোড; ফোনে চালানো হয়নি

### SEC-15: নিরাপত্তার কাজ (বিস্তারিত প্রজেক্ট ডকে)
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: প্রজেক্ট ডকে (repo public বলে এখানে নয়)
- Files: supabase/sql/stabilization/03_money.sql
- Fix: নতুন Rules দিয়ে অনুমতি দেখে; কোনো trigger বন্ধ করে না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### REL-01: কর্মীর ফোনে অ্যাপ ক্র্যাশ করলে কেউ জানতে পারে না
- Priority: P1 · Status: ✅ Verified · Commit: 5150e60
- Root cause: FlutterError.onError, runZonedGuarded, Sentry বা Crashlytics কিছুই নেই।
- Files: supabase/sql/stabilization/02_integrity.sql, lib/core/log.dart, lib/main.dart, lib/screens/settings_screen.dart
- Fix: ক্র্যাশ মালিকের কাছে আসে: Settings › App errors। ব্যক্তিগত তথ্য থাকে না।
- Test: Unit: REL-01; DB কপিতে: আগে ভুল, পরে ঠিক

### REL-02: পুরনো ভার্সন বন্ধ করার উপায় নেই
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: minimum version নেই।
- Files: lib/core/app_update.dart, tools/release.json
- Fix: পুরনো ভার্সন বাধ্যতামূলক আপডেট করানো যায়।
- Test: Unit: REL-02

### REL-03: ধাপে ধাপে ছাড়া (staged) বা আগের ভার্সনে ফেরার ব্যবস্থা নেই
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: একটাই channel।
- Files: lib/core/app_update.dart, .github/workflows/build.yml
- Fix: আগে কয়েকজন, পরে সবাই; সমস্যায় আটকে দেওয়া যায়।
- Test: Unit: REL-03; আসল release চালানো হয়নি

### REL-04: LIVE-এর কাজের ইতিহাস ৭ দিন পরেই মুছে যায়, তাই ভুল ধরার প্রমাণও হারাচ্ছে
- Priority: P0 · Status: ✅ Verified · Commit: প্রজেক্ট ডক
- Root cause: retention সেটিং ৭ দিনে রাখা।
- Files: 01_security.sql (প্রজেক্ট ডকে, public repo-তে নয়)
- Fix: ইতিহাস কমপক্ষে ১ বছর; মোছার বদলে আর্কাইভ।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### REL-05: Backup হয়, কিন্তু সেটা দিয়ে পুরো সিস্টেম ফেরানো যাবে না
- Priority: P0 · Status: ⛔ Blocked · Commit: c3892e9
- Root cause: JSON export-ভিত্তিক backup; Supabase Free plan-এ নিজে থেকে backup নেই।
- Files: tools/full_backup.sh, tools/restore_check.sh, tools/backup_manifest.sql
- Fix: পুরো backup (ডাটা, নিয়ম, function, লগইন) ও ফেরানোর পরীক্ষা তৈরি।
- Test: আসল Postgres 16-এ: ১৫৭ টেবিল, ৯৩৩ নমুনা সারি হুবহু ফিরেছে। LIVE-এর আসল backup নেওয়া হয়নি

### DAT-01: ইউজার মুছলে তার তৈরি Price Compare পণ্য ও দামও চিরতরে মুছে যায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: foreign key-তে CASCADE, আর পপআপের লেখা ভুল।
- Files: supabase/sql/stabilization/02_integrity.sql, supabase/functions/flutter-rba/rba.ts, lib/screens/rules_screen.dart
- Fix: ইউজার মুছলে শুধু লগইন বন্ধ হয়; তার নাম ও কাজ থাকে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি); function deploy হয়নি

### DAT-02: পণ্যের নাম বা দাম এডিট করলে স্টক পুরনো সংখ্যায় ফিরে যায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: Save payload-এ সব সময় `stock` যায়, বদলানো না হলেও।
- Files: supabase/sql/stabilization/02_integrity.sql, lib/screens/wholesale/products_product_form.dart, low_stock_screen.dart
- Fix: স্টক পার্থক্য দিয়ে বদলায়, পুরনো সংখ্যা লিখে নয়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### DAT-03: Save-এ দুবার চাপ পড়লে একই পেমেন্ট দুবার সেভ হয়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: ফর্মগুলোতে `busy` বা `saving` অবস্থা নেই।
- Files: lib/core/once.dart, lib/ui/widgets.dart (SaveButton), supabase/sql/stabilization/03_money.sql
- Fix: এক চাপে এক এন্ট্রি; retry একই id দিয়ে যায়।
- Test: Unit ও Widget: DAT-03 (৪টি); DB কপিতে: আগে ভুল, পরে ঠিক

### DAT-04: ছবি আপলোড ফেল করলে আবার Save চাপলে Cash Received দুবার জমা হয়
- Priority: P0 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: insert আর আপলোড আলাদা ধাপ; প্রথম insert-এর id মনে রাখা হয় না।
- Files: lib/screens/purchase_tax_verification_companies_tab.dart
- Fix: প্রথম সেভের id রেখে দেয়, আবার চাপলে সেটাই ঠিক করে।
- Test: কোড; DAT-03-এর পাহারা টেস্টে ধরা; TEST-এ চালানো হয়নি

### DAT-05: অফলাইনের পুরনো এডিট অন্যের নতুন এডিট মুছে দেয়
- Priority: P1 · Status: ✅ Verified · Commit: 5150e60
- Root cause: `updated_at` মিলানো হয় না।
- Files: lib/core/offline.dart, offline_queue.dart, lib/ui/offline_bar.dart
- Fix: অন্যের নতুন এডিট থাকলে জিজ্ঞেস করে: আমারটা না তারটা।
- Test: Unit: DAT-05 (৩টি)

### DAT-06: ডুপ্লিকেট চিহ্ন দেওয়া সারিও ইমপোর্ট হয়
- Priority: P1 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: duplicate-কে বাদ দেওয়ার শর্ত নেই।
- Files: lib/screens/shop/shop_import_page.dart
- Fix: ডুপ্লিকেট সারি বাদ থাকে, টিক দিলে তবেই যায়।
- Test: কোড; TEST-এ চালানো হয়নি

### MON-01: স্টক গোনা শেষ করার পর স্টক দুবার বদলে যেতে পারে
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: `end_stock_count_session` `stock_applied` আপডেট করে না (default false)।
- Files: supabase/sql/stabilization/02_integrity.sql, lib/screens/wholesale/stock_count_session.dart
- Fix: End ও Apply মিলে স্টক একবারই বদলায়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### MON-02: দোকানের "Total Sale" বেশি দেখায়; POS লেখা থাকলে প্রায় দ্বিগুণ
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: এক সংখ্যার চার রকম সূত্র: ফর্ম (shop_form:67), রিপোর্ট (shop_report:26), Reports পেজ (reports_screen:31), Monthly (monthly_screens)।
- Files: lib/logic/shop_totals.dart, shop_report.dart, daily_report_screen.dart, reports_screen.dart
- Fix: Total Sale = Cash + Bank + Credit − পুরনো বাকি আদায়; POS শুধু মেলানো।
- Test: Unit: sale formula

### MON-03: Wholesale Profit রিপোর্টে খরচ ০, তাই পুরো বিক্রিই লাভ দেখায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: দুই জায়গায় ঘরের নাম আলাদা।
- Files: supabase/sql/stabilization/04_totals.sql, lib/screens/reports_txn_report_wholesale_report.dart, pos_view.dart
- Fix: খরচ না জানলে সেটাকে লাভ ধরা হয় না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### MON-04: Net Profit কার্ড ডিসকাউন্ট ও ফ্রি পিস বাদ দেয় না
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: সূত্রে `qty × price`; `discount` ঘর query-তেই নেই; কেনা দাম আজকের দাম থেকে নেয়; তারিখ `created_at` থেকে নেয়, `txn_date` নয়।
- Files: supabase/sql/stabilization/04_totals.sql, lib/logic/profit.dart, wholesale_dashboard.dart
- Fix: ডিসকাউন্ট, ফ্রি পিস ও ফেরত লাভ থেকে বাদ যায়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি); Unit

### MON-05: Advance কাটার বিলে মাল ফেরত এলে বাকি কমে না
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: ফেরতের টাকা শুধু `due_amount` কমায়, আর allocation নিয়ম সেটা মুছে নতুন করে বসায়।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: বাকি = মোট − জমা − ফেরত, সব সময়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৪টি)

### MON-06: খরচের ফর্মে কাস্টমারের বাকি কম দেখায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: function পুরো জমা (৩০০) বাদ দেয়, অথচ allocate করার সময় বিলের due আগেই ৩০০ কমেছে।
- Files: supabase/sql/stabilization/03_money.sql, wholesale_expenses_expense_form.dart
- Fix: ফর্ম ও কাস্টমার পেজে একই বাকি।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### MON-07: ডিসকাউন্ট দেওয়া বিল ফেরত নিলে বেশি টাকা ফেরত যায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: বিলের `discount` হিসাবে নেই। একই পণ্য দুই দামে থাকলে প্রথম দামই ধরে।
- Files: supabase/sql/stabilization/03_money.sql, lib/logic/sale_math.dart, sales_return_view.dart
- Fix: ফেরতে ডিসকাউন্টের ভাগ কাটে; মোট কখনো বিলের বেশি নয়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৫টি); Unit

### MON-08: বেতনের চেয়ে বেশি advance কাটলে কর্মীর বাকি হারিয়ে যায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: deduction-এর কোনো সর্বোচ্চ সীমা নেই; মাসের মোট "given" ধরা হয়, "received" বাদ যায় না।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: কাটা যায় বেতন ও বাকির মধ্যে যেটা কম; বাকিটা পাওনা থেকে যায়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### MON-09: "Total to pay" কম দেখায়, কারণ ঋণাত্মক বেতনও যোগ হয়
- Priority: P0 · Status: ✅ Verified · Commit: 55de61b
- Root cause: `net`-এর সরল যোগফল।
- Files: lib/logic/payroll.dart, lib/screens/payroll_screen.dart
- Fix: একজনের ঋণাত্মক বেতন অন্যদের মোট কমায় না।
- Test: Unit: MON-09

### MON-10: বেতন থেকে advance কাটাকে নগদ টাকা আসা ধরে
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: deduction-কে নগদ লেনদেনের মতো লেখা হয়।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: কাটা advance আর নগদ আসা ধরা হয় না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি)

### MON-11: অফলাইনে মোট হিসাব শুধু শেষ ৯০ দিনের
- Priority: P0 · Status: ✅ Verified · Commit: 5150e60
- Root cause: সীমাহীন তালিকার query-ও ৯০ দিনের কপি দিয়ে উত্তর পায়।
- Files: lib/core/offline.dart, lib/core/calc.dart
- Fix: অফলাইনে আংশিক কপি থেকে মোট দেখায় না, "লোড হয়নি" বলে।
- Test: Unit: MON-11

### MON-12: কোনো অংশ লোড না হলে নীরবে ০ দেখায়, Daily Closing ভুল সেভ হতে পারে
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: অফলাইনের জন্য লেখা সুবিধা সব ত্রুটিতেই কাজ করে।
- Files: lib/ui/load_state.dart, lib/logic/money.dart, summary_view.dart, daily_closing_view.dart
- Fix: লোড না হলে ০ নয়, "—"; অংশ বাদ থাকলে Closing সেভ হয় না।
- Test: Unit ও Widget: MON-12 (৩টি)

### MON-13: Receivable ০ দেখায়, অথচ দুই কাস্টমারের কাছে ৪০৬ পাওনা
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: কাস্টমার ধরে হিসাব না করে সব একসঙ্গে যোগ করে ০-তে আটকানো।
- Files: supabase/sql/stabilization/03_money.sql, supabase/sql/stabilization/04_totals.sql, lib/logic/ledger.dart
- Fix: পাওনা ও অগ্রিম আলাদা দুই সংখ্যা।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (২টি); Unit

### MON-14: একই মাসের লাভ অ্যাডমিনের কাছে −১,৫৩৭, Wholesaler-এর কাছে +৩০৬
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: RLS সারি লুকায়, অ্যাপ সেটাকে ০ ধরে।
- Files: lib/logic/profit.dart, lib/screens/wholesale/wholesale_dashboard.dart
- Fix: খরচ দেখার অনুমতি না থাকলে শুধু Gross profit দেখায়।
- Test: Unit: MON-14

### MON-15: অফলাইনে মোছা এন্ট্রি অপেক্ষায় থাকলে তালিকার বাকি অংশ বাদ পড়ে
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: পাতার আকার দিয়ে শেষ ধরা হয়, আর সেই আকার পরে বদলায়।
- Files: lib/core/calc.dart, supabase/sql/stabilization/04_totals.sql
- Fix: অপেক্ষায় থাকা মোছা এন্ট্রির জন্য তালিকা আর মাঝপথে থামে না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (১,৫০০ সারি)

### MON-16: কোম্পানির opening লোড না হলে নীরবে ১,৭৫,০০০ ধরে
- Priority: P0 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: fallback সংখ্যা কোডে বসানো।
- Files: lib/core/calc.dart
- Fix: বাঁধা ১,৭৫,০০০ বাদ; লোড না হলে ত্রুটি দেখায়।
- Test: কোডে ওই সংখ্যা আর নেই

### MON-17: মাস বেছে নিলে মোট শুধু প্রথম ১,০০০ এন্ট্রির
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: `fetchAllRows` ব্যবহার হয়নি।
- Files: supabase/sql/stabilization/04_totals.sql, lib/screens/employees/employees_screen.dart
- Fix: মোট হিসাব ডাটাবেসে, সব এন্ট্রি ধরে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (১,২০০ সারি)

### MON-18: কাস্টমার রিপোর্টের "Due" আসল বাকি নয়
- Priority: P0 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: সময়ের ফিল্টার ব্যালেন্সের ওপরও বসে।
- Files: lib/screens/reports_txn_report_wholesale_report.dart
- Fix: আসল বাকি "Due now (all time)" নামে, কাস্টমার পেজের একই সূত্রে।
- Test: সূত্র DB কপিতে মিলেছে (ARC-01); পর্দা দেখা হয়নি

### MON-19: কাস্টমারের দেওয়া টাকা "PAYMENT OUT −" হিসেবে লাল দেখায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: শুধু `payment_in` চেনে, বাকি সব Out ধরে।
- Files: lib/logic/payments.dart, wholesale_lists.dart
- Fix: কাস্টমারের দেওয়া টাকা এখন "Payment In +"।
- Test: Unit: MON-19

### MON-20: ভুলভাবে লেখা সংখ্যা চুপচাপ ০ হয়ে সেভ হয়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: `double.tryParse(...) ?? 0`, আর input filter নেই।
- Files: lib/core/num_input.dart, supabase/sql/stabilization/02_integrity.sql
- Fix: ১২,৫ বা ১২.৫ ঠিক পড়ে; অস্পষ্ট সংখ্যায় সেভ থামে।
- Test: Unit: MON-20; DB কপিতে: আগে ভুল, পরে ঠিক

### MON-21: মাস বন্ধ করার পরও বিক্রি, জমা, বেতন, ক্রয় বদলানো যায়
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: trigger বাকি ৭টি টেবিলে নেই: shop_sales, pos_payments, employee_entries, shop_purchases, wholesale_expenses, employee_expenses, daily_closings।
- Files: supabase/sql/stabilization/02_integrity.sql
- Fix: বন্ধ মাসে বিক্রি, জমা, বেতন, ক্রয় কিছুই বদলায় না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৮টি)

### MON-22: ইনভয়েসের মোট আদায়ের চেয়ে ১ হালালা আলাদা হয়
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: VAT ও net আলাদা করে গোল করা।
- Files: lib/logic/vat.dart, invoice.dart
- Fix: মাল + VAT = ঠিক যত নেওয়া হয়েছে।
- Test: Unit: MON-22

### MON-23: VAT-এ ডিসকাউন্ট ধরা হয় না, ইনভয়েসেও ডিসকাউন্টের লাইন নেই
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: VAT subtotal থেকে নেওয়া।
- Files: lib/logic/vat.dart, lib/logic/sale_math.dart, invoice.dart
- Fix: ডিসকাউন্ট আগে, VAT পরে; ইনভয়েসে ডিসকাউন্টের লাইন।
- Test: Unit: MON-23

### MON-24: ১.৫ পরিমাণে চাপ দিলে ২ হয়ে যায়
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: `toStringAsFixed(0)`।
- Files: lib/logic/sale_math.dart, pos_view.dart
- Fix: ১.৫ পরিমাণ ১.৫-ই থাকে।
- Test: Unit: MON-24

### MON-25: চলতি মাস শেষ হওয়ার আগেই Close করা যায়
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: শর্ত নেই।
- Files: supabase/sql/stabilization/02_integrity.sql
- Fix: মাসের শেষ দিনের আগে Close হয় না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### MON-26: ফেরত নেওয়া পরিমাণের নিচে বিক্রি এডিট করা যায়
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: returned qty দেখা হয় না।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: ফেরত নেওয়া পরিমাণের নিচে বিক্রি নামানো যায় না।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### MON-27: বাতিল বিক্রি ও একই পণ্যের দুই লাইনে ফেরতের সীমা ঠিক নেই
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: loop-এর ভেতরে ফেরতের হিসাব আপডেট হয় না।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: বাতিল বিক্রি ও দুই লাইনের ফেরতের সীমা ঠিক।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### MON-28: Opening ঘরে হালালা বাদ দিয়ে দেখায়, Save করলে হারায়
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: `toStringAsFixed(0)`।
- Files: lib/screens/company_transactions_screen.dart, lib/screens/summary_screen.dart
- Fix: Opening ঘরে হালালাসহ পুরো সংখ্যা।
- Test: কোড; পর্দা দেখা হয়নি

### MON-29: কাস্টমারের Credit limit সেট করা যায়, কিন্তু বিক্রির সময় কেউ দেখে না
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: POS কোডে `credit_limit`-এর কোনো ব্যবহার নেই; `shop_sales`-এর trigger-এর নামেও এমন নিয়ম দেখা যায়নি।
- Files: supabase/sql/stabilization/03_money.sql
- Fix: limit-এর বেশি বাকি কর্মী দিতে পারে না, অ্যাডমিন পারে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### MON-30: বেতন দিলে সেটা লাভ বা ক্যাশ কোনোটা থেকেই বাদ যায় না
- Priority: P0 · Status: ✅ Verified · Commit: 25518c6
- Root cause: Mark paid শুধু payslip-এর অবস্থা বদলায় ও advance কাটা লেখে; বেতনের কোনো খরচ লেখে না। Profit Summary-তে "Salary Expense" আলাদা দেখায়, কিন্তু Net Profit থেকে বাদ দেয় না।
- Files: supabase/sql/stabilization/03_money.sql, lib/screens/payroll_screen.dart
- Fix: বেতন দিলে একবার খরচ লেখা হয়; Undo করলে ফেরে। শুরুর মাস মালিক ঠিক করবেন।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৫টি)

### FUN-01: LIVE ডাটাবেসে `track_places` টেবিলই নেই
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: টেবিল শুধু TEST-এ বানানো হয়েছে।
- Files: supabase/sql/stabilization/02_integrity.sql
- Fix: track_places টেবিল ও নিয়ম।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### FUN-02: Sales & Delivery কর্মীর ড্যাশবোর্ড সব সময় ত্রুটি দেখায়
- Priority: P1 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: ঘরের নাম ভুল; আসল নাম `supplier_name`।
- Files: lib/screens/wholesale/wholesale_expenses_expense_form.dart
- Fix: ভুল ঘরের নাম supplier_name করা।
- Test: কোড; ওই পদের TEST account নেই

### FUN-03: ইনভয়েসের সময় ৩ ঘণ্টা বেশি ছাপে, রাত ৯টার পর তারিখও বদলে যায়
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6
- Root cause: সৌদি সময়ে নেওয়া মানে আবার +৩ ঘণ্টা যোগ হয়।
- Files: lib/screens/wholesale/invoice.dart, lib/core/format.dart
- Fix: সৌদি সময় একবারই যোগ হয়।
- Test: Unit: FUN-03

### FUN-04: মোছা না গেলেও "Moved to Recycle Bin" দেখাতে পারে
- Priority: P1 · Status: ✅ Verified · Commit: 4247450, ad547da
- Root cause: update-এর পর কত সারি বদলাল দেখা হয় না।
- Files: lib/core/calc.dart (mustChange), lib/data/books.dart, ৩৩ delete ও ৫২ edit
- Fix: কিছু না বদলালে "Saved" বা "Moved" দেখায় না, ত্রুটি দেখায়।
- Test: Unit: "an edit is never saved when nothing was changed"

### FUN-05: ধীর নেটে লোডিং ঘুরতেই থাকে, কোনো সময়সীমা নেই
- Priority: P1 · Status: ✅ Verified · Commit: 5150e60
- Root cause: timeout শর্তসাপেক্ষ।
- Files: lib/core/offline.dart
- Fix: ৩০ সেকেন্ডে উত্তর না এলে থামে ও জানায়।
- Test: Unit: FUN-05

### FUN-06: দ্রুত লিখলে পুরনো ফল থেকে যায়; বন্ধনী ( ) দিলে খোঁজা ভাঙে
- Priority: P2 · Status: ✅ Verified · Commit: 4247450
- Root cause: `if (loading) return`।
- Files: lib/screens/wholesale/pos_view.dart, lib/core/pc_search.dart
- Fix: শুধু শেষ খোঁজার ফল দেখায়; বন্ধনীতে ভাঙে না।
- Test: Unit: FUN-06

### FUN-07: `limit(2000)` লেখা, কিন্তু সার্ভার ১,০০০-এর বেশি দেয় না
- Priority: P2 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: সার্ভারের সীমা উপেক্ষিত।
- Files: lib/core/calc.dart (fetchAllRows), pos, returns, low stock, price compare
- Fix: ১,০০০-এর বেশি সারিও আসে।
- Test: কোড; বড় ডাটায় DB কপিতে মোট মিলেছে

### FUN-08: Purchase-এর "Save & Print" ছাপে না
- Priority: P2 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: বোতাম দুই মোডেই দেখায়।
- Files: lib/screens/wholesale/pos_view.dart
- Fix: ক্রয়ে Save & Print বোতাম আর নেই।
- Test: কোড; পর্দা দেখা হয়নি

### FUN-09: ছবি বা তালিকা লোড না হলে কিছুই বলে না, ফাঁকা দেখায়
- Priority: P2 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: ত্রুটি গিলে ফেলা।
- Files: lib/ui/attachments.dart, purchase_tax_company_docs.dart, vault_list.dart
- Fix: লোড না হলে বলে, আবার চেষ্টার বোতাম দেয়।
- Test: কোড; পর্দা দেখা হয়নি

### FUN-10: খোঁজার ফলে চাপলে শুধু পাতা খোলে, ওই রেকর্ড নয়
- Priority: P2 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: route-এ id যায় না।
- Files: lib/ui/topbar_global_search.dart
- Fix: চাপলে ওই রেকর্ডই খোলে।
- Test: কোড; পর্দা দেখা হয়নি

### FUN-11: কিছু লোড ও সেভে ত্রুটি ধরা বা দুবার চাপ আটকানো নেই
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: try/catch ও busy নেই।
- Files: sales_return_view.dart, profit_summary_screen.dart
- Fix: ত্রুটি ধরা ও দুবার চাপ আটকানো।
- Test: কোড; SaveButton-এর Widget টেস্ট পাস

### FUN-12: পুরো সেটিংস একসঙ্গে লেখে; Import-এ যেকোনো ঘর ঢোকে
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: পুরো JSON upsert।
- Files: supabase/sql/stabilization/04_totals.sql, website_settings_view.dart
- Fix: শুধু বদলানো ঘর লেখে; Import-এ শুধু চেনা ঘর।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক; Unit: DAT-07

### FUN-13: ২১০০ সাল পর্যন্ত ভবিষ্যৎ তারিখে এন্ট্রি দেওয়া যায়
- Priority: P2 · Status: ✅ Verified · Commit: 6d88d7c
- Root cause: lastDate 2100।
- Files: supabase/sql/stabilization/02_integrity.sql, lib/ui/widgets.dart
- Fix: ভবিষ্যৎ তারিখ বন্ধ; শুধু দোকানের ক্রয় কালকের হতে পারে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি)

### FUN-14: পণ্য মুছলে সব পুরনো দামসহ চিরতরে যায়, Recycle Bin নেই
- Priority: P2 · Status: ✅ Verified · Commit: 4247450
- Root cause: soft delete ঘর নেই।
- Files: supabase/sql/stabilization/02_integrity.sql, settings_screen.dart (Recycle Bin)
- Fix: মোছা পণ্য সব দামসহ ফেরানো যায়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### FUN-15: একসঙ্গে লেখায় PathNotFound ত্রুটি
- Priority: P3 · Status: 🟦 Fixed · Commit: 5150e60
- Root cause: একই tmp নাম।
- Files: lib/core/offline_file_read_cache.dart
- Fix: প্রতি লেখার আলাদা অস্থায়ী ফাইল।
- Test: অফলাইন টেস্টগুলো পাস; আলাদা টেস্ট নেই

### FUN-16: দুই ধাপের লেখা মাঝপথে থামলে আধা অবস্থায় থাকে
- Priority: P3 · Status: ✅ Verified · Commit: 4247450
- Root cause: transaction নেই।
- Files: supabase/sql/stabilization/02_integrity.sql, supabase/sql/stabilization/04_totals.sql, rba.ts, rules_roles.dart
- Fix: পদ ও অনুমতি এক ধাপে লেখা হয়, নয়তো কিছুই নয়।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক (৩টি); function deploy হয়নি

### FUN-17: Load more-এ একই সময়ের এন্ট্রি বাদ যেতে পারে
- Priority: P3 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: cursor-এ id নেই।
- Files: lib/screens/wholesale/wholesale_lists.dart
- Fix: একই সময়ের এন্ট্রিও পরের পাতায় আসে।
- Test: কোড; TEST-এ চালানো হয়নি

### FUN-18: অনুমতি লোড হওয়ার আগে POS-এ crash হতে পারে
- Priority: P3 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: null যাচাই নেই।
- Files: lib/screens/wholesale/pos_view.dart
- Fix: অনুমতি না আসা পর্যন্ত অপেক্ষা করে।
- Test: কোড; পর্দা দেখা হয়নি

### FUN-19: দু-এক জায়গায় ফোনের সময় ধরে, সৌদি সময় নয়
- Priority: P3 · Status: 🟦 Fixed · Commit: 4247450, c3892e9
- Root cause: `DateTime.now()`।
- Files: wh_tools.dart, employee_profile.dart, sales_return_screen.dart
- Fix: ফোনের নয়, সৌদি তারিখ।
- Test: কোড ও build

### FUN-20: ডেলিভারি এন্ট্রি চিরতরে মোছে, ফেরানো যায় না
- Priority: P3 · Status: ✅ Verified · Commit: 4247450
- Root cause: —
- Files: supabase/sql/stabilization/02_integrity.sql
- Fix: মোছা ডেলিভারি Recycle Bin থেকে ফেরে।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক

### UX-01: Back চাপলে আগের পেজ নয়, সোজা Home; ট্যাব বদলালে সব আবার লোড
- Priority: P1 · Status: ✅ Verified · Commit: 4247450
- Root cause: একটিমাত্র পাতা রাখা হয়, ইতিহাস রাখা হয় না।
- Files: lib/ui/kept_pages.dart, lib/screens/shell_view.dart
- Fix: Back আগের পেজে যায়; পেজ আগের জায়গায় থাকে।
- Test: Unit ও Widget: UX-01

### UX-02: ভুল করে Back বা ✕ চাপলে লেখা হারায়
- Priority: P1 · Status: ✅ Verified · Commit: 6d88d7c, 094092d
- Root cause: unsaved guard নেই।
- Files: lib/ui/unsaved.dart, lib/ui/popup.dart
- Fix: লেখা থাকলে জিজ্ঞেস করে; সেভ হলে করে না।
- Test: Widget: UX-02 (৩টি)

### UX-03: ডাটাবেসের ইংরেজি ত্রুটি সরাসরি কর্মীর সামনে আসে
- Priority: P2 · Status: ✅ Verified · Commit: 5150e60
- Root cause: অনুবাদ তালিকা ছোট।
- Files: lib/core/errors.dart
- Fix: সহজ কথায় ত্রুটি।
- Test: Unit: UX-03 (২টি)

### UX-04: ১০টির ১টি গোনা হলেও Approve চালু থাকে
- Priority: P2 · Status: 🟦 Fixed · Commit: 4247450
- Root cause: গোনা সংখ্যার শর্ত নেই।
- Files: lib/screens/wholesale/stock_count_session.dart
- Fix: কতটি গোনা হয়নি লেখে, আলাদা টিক চায়।
- Test: কোড; পর্দা দেখা হয়নি

### PERF-01: সাপ্তাহিক রিপোর্ট খোলা থাকলে প্রতি ১৫ সেকেন্ডে ৭ দিনের সব পয়েন্ট আবার নামে
- Priority: P2 · Status: 🟦 Fixed · Commit: 5b2ae2c
- Root cause: timer পুরো রুট আবার আনে।
- Files: lib/screens/live_tracking_view.dart
- Fix: শুধু নতুন পয়েন্ট নামে।
- Test: track_report টেস্ট পাস; ফোনে মাপা হয়নি

### PERF-02: প্রতিবার পুরো ইতিহাস নামিয়ে ফোনে যোগ করা হয়
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: হিসাব client-এ।
- Files: supabase/sql/stabilization/04_totals.sql, lib/logic/ledger.dart, summary_view.dart
- Fix: যোগ ডাটাবেসে হয়, ফোনে শুধু মোট আসে।
- Test: মোট DB কপিতে মিলেছে; সময় মাপা হয়নি

### PERF-03: তালিকার সব সারি একসঙ্গে তৈরি হয়
- Priority: P2 · Status: ✅ Verified · Commit: 5b2ae2c
- Root cause: builder ব্যবহার কম।
- Files: lib/ui/widgets.dart (MoreRows)
- Fix: প্রথমে অল্প সারি, নামলে বাকি।
- Test: Widget: PERF-03

### PERF-04: অফলাইন কপি মূল থ্রেডে খোলে, সব টেবিল মেমরিতে থাকে
- Priority: P2 · Status: 🟦 Fixed · Commit: 5b2ae2c
- Root cause: নকশা।
- Files: lib/core/offline.dart
- Fix: বড় কপি আলাদা থ্রেডে খোলে।
- Test: অফলাইন টেস্ট পাস; ফোনে মাপা হয়নি

### PERF-05: প্রতি ১৫ সেকেন্ডে সর্বোচ্চ মানের GPS + wake lock
- Priority: P2 · Status: 🟦 Fixed · Commit: 5b2ae2c
- Root cause: গতি দেখে বদলায় না।
- Files: lib/core/location_tracker.dart
- Fix: দাঁড়িয়ে থাকলে GPS অর্ধেক চলে।
- Test: কোড; ব্যাটারি মাপা হয়নি

### PERF-06: APK ৭৫ MB; ভেতরে অচল x86_64 অংশ ৫.৯ MB
- Priority: P2 · Status: ✅ Verified · Commit: 5b2ae2c
- Root cause: fat APK, plugin-এর x86_64 বাদ যায়নি।
- Files: .github/workflows/build.yml, lib/core/app_update.dart
- Fix: প্রতি ফোনের আলাদা ছোট APK; x86 বাদ।
- Test: Unit: PERF-06; release APK তৈরি

### PERF-07: ৭৩টি বাড়তি policy, ১১টি ধীর RLS, ১৫২টি অব্যবহৃত index
- Priority: P2 · Status: 🟨 In Progress · Commit: b676c79
- Root cause: ধাপে ধাপে যোগ হওয়া।
- Files: supabase/sql/stabilization/05_speed.sql
- Fix: ধীর নিয়ম ১৫→০। বাড়তি policy একত্র ও index মোছা বাকি: ভুল হলে অনুমতি ভাঙবে, লাভ কম।
- Test: ৯৭২ ও ৯৬০ অনুমতি-পরীক্ষায় ০ পার্থক্য

### PERF-08: Sheet খোলা থাকলে প্রতি ফ্রেমে পুরো গাছ মাপে
- Priority: P3 · Status: 🟦 Fixed · Commit: 5b2ae2c
- Root cause: —
- Files: lib/ui/popup.dart
- Fix: দরকারে মাপে, প্রতি ফ্রেমে নয়।
- Test: sheet_height টেস্ট পাস; ফোনে মাপা হয়নি

### PERF-09: ছোট ছবিতেও পুরো মাপের ছবি মেমরিতে নেয়
- Priority: P3 · Status: 🟦 Fixed · Commit: 5b2ae2c
- Root cause: cacheWidth নেই।
- Files: lib/core/image_store.dart, ছবি দেখানো পেজগুলো
- Fix: ছোট ছবি ছোট মাপে মেমরিতে নেয়।
- Test: কোড; ফোনে মাপা হয়নি

### ARC-01: একই সংখ্যার সূত্র ৩-৪ জায়গায় আলাদা লেখা
- Priority: P2 · Status: ✅ Verified · Commit: 25518c6
- Root cause: সূত্র UI ফাইলের ভেতরে।
- Files: supabase/sql/stabilization/04_totals.sql, lib/logic/*
- Fix: এক সংখ্যার এক সূত্র।
- Test: DB কপিতে: আগে ভুল, পরে ঠিক; Unit

### ARC-02: ৬১টি স্ক্রিন সরাসরি ডাটাবেস ডাকে, মাঝে কোনো স্তর নেই
- Priority: P2 · Status: 🟨 In Progress · Commit: ad547da
- Root cause: দ্রুত port।
- Files: lib/data/books.dart, ৩৪টি লেখার জায়গা
- Fix: টাকার ১৬ টেবিল এক দরজা দিয়ে লেখে। টাকার বাইরের টেবিল বাকি।
- Test: Unit: ARC-02 (৩টি)

### ARC-03: ৬১টি controller বন্ধ করা হয় না, ২৮ জায়গায় await-এর পর mounted দেখা হয় না
- Priority: P2 · Status: 🟦 Fixed · Commit: 4cffb8a, ce9665a
- Root cause: dispose বাদ।
- Files: lib/screens/**, lib/ui/**
- Fix: controller বন্ধ হয়; বন্ধ পর্দায় আর লেখে না।
- Test: Analyze পাস (এই ধরনের সতর্কতা ০)

### ARC-04: ৩২টি ফাইল ৫০০ লাইনের বেশি, ৮৩৪ লাইন ২০০ অক্ষরের বেশি লম্বা
- Priority: P2 · Status: 🟨 In Progress · Commit: 5520412, 9b67c2e
- Root cause: দ্রুত port।
- Files: lib/** (৬৬ নতুন অংশ-ফাইল)
- Fix: ৫০০+ লাইনের ফাইল ৩২→১৬; ২০০+ অক্ষরের লাইন ৮৫৭→২১। ১৬টি বড় পর্দা এখনও এক class।
- Test: Analyze, ১৬০ টেস্ট ও build পাস

### ARC-05: analyze-এ ২৬০টি info, ৭২টি পুরনো API
- Priority: P3 · Status: 🟨 In Progress · Commit: ce9665a, 6e14d70
- Root cause: —
- Files: analysis_options.yaml, lib/**
- Fix: info ২৬০→৮২। বাকি ৭৩টি Flutter-এর নতুন material_ui package-এ সরা, DEP-01-এর সঙ্গে।
- Test: Analyze: ০ error, ০ warning

### DEP-01: ৩৪টি package পুরনো
- Priority: P2 · Status: ⛔ Blocked · Commit: —
- Root cause: —
- Files: pubspec.yaml
- Fix: বড় ভার্সন বদলে ক্যামেরা, ফাইল ও শেয়ার আসল ফোনে দেখতে হবে।
- Test: আসল ফোন ও অনুমতি লাগবে

### TST-01: সবচেয়ে ঝুঁকির হিসাবগুলোর কোনো টেস্ট নেই
- Priority: P1 · Status: ✅ Verified · Commit: 25518c6 → 64d4019
- Root cause: DB function-এর টেস্ট নেই; কিছু সূত্র UI ফাইলের ভেতরে।
- Files: test/stabilization_test.dart, ledger, profit, vat, payroll
- Fix: টাকার নিয়মে টেস্ট: অ্যাপ ১১৫→১৬০, ডাটাবেস ১০৩টি নতুন।
- Test: সব পাস

### TST-02: E2E শুধু এক মাপ, এক ভাষা, তিন রোলে চলে
- Priority: P2 · Status: ✅ Verified · Commit: 094092d, 93da0fb
- Root cause: —
- Files: integration_test/flows.dart, app_test.dart
- Fix: bn/ar, ৩২০/৩৯০/ট্যাবলেট ও ৫ পদ লেখা হয়েছে।
- Test: চলে: ৫ পদ, ৩ ভাষা, ৩ মাপ। Sales & Delivery পদের TEST account নেই

### TST-03: E2E প্রতিবার TEST-এ ডাটা ফেলে যায় (৯০ দোকান, ৮৬ ডকুমেন্ট)
- Priority: P3 · Status: ✅ Verified · Commit: 094092d, 93da0fb
- Root cause: cleanup নেই।
- Files: integration_test/flows.dart
- Fix: শেষে নিজের বানানো সারি তুলে নেয়।
- Test: চলে: ২৬টি পরিষ্কার-ধাপ পাস

### UI-01: ভাসমান + বোতাম টাকার অঙ্ক ও অন্য বোতাম ঢেকে দেয়
- Priority: P2 · Status: ✅ Verified · Commit: 82cc762
- Root cause: তালিকার নিচে ফাঁকা জায়গা নেই, বোতাম বড়।
- Files: lib/ui/widgets.dart (HideOnScroll)
- Fix: নিচে নামলে + বোতাম সরে যায়।
- Test: Widget: UI-01। পেজের একদম ওপরে থাকলে ছোট ফোনে + বোতাম এখনও একটা অঙ্ক ছুঁতে পারে

### UI-02: বোতাম, নাম ও টাকার অঙ্ক কেটে যায়
- Priority: P2 · Status: ✅ Verified · Commit: 82cc762, 93da0fb, fca3506
- Root cause: এক সারিতে বেশি জিনিস।
- Files: lib/ui/widgets.dart (FitText), পেজগুলো
- Fix: লেখা ও অঙ্ক পুরো দেখায়।
- Test: Emulator: ৫ রকম পর্দা ও ভাষায় ২৪টি পেজে কিছু বাইরে যায়নি (বাকি ২টি পেজ সার্ভারের অপেক্ষায়)

### UI-03: লোকসান সবুজ রঙে, ওপরে ওঠা তীরসহ দেখায়
- Priority: P2 · Status: 🟦 Fixed · Commit: 82cc762
- Root cause: রঙ মান দেখে বদলায় না।
- Files: lib/screens/wholesale/wholesale_dashboard.dart
- Fix: লোকসান লাল, নিচের তীর।
- Test: কোড; পর্দা দেখা হয়নি

### UI-04: মানচিত্রের বোতাম OpenStreetMap-এর নাম ঢেকে দেয়
- Priority: P2 · Status: ✅ Verified · Commit: 82cc762, fca3506
- Root cause: অবস্থান ঠিক করা নেই।
- Files: lib/screens/track_map.dart
- Fix: মানচিত্রের নাম বাঁ-নিচে।
- Test: Emulator-এর ছবিতে নাম পুরো দেখা যায়

### UI-05: তারিখ ও টাকার লেখা একেক জায়গায় একেক রকম
- Priority: P2 · Status: ✅ Verified · Commit: 82cc762, fca3506
- Root cause: একটি format নিয়ম সব জায়গায় নেই।
- Files: lib/core/format.dart, lib/screens/**
- Fix: এক রকম তারিখ, সব টাকায় ২ দশমিক।
- Test: Unit: UI-05; আরবিতে তারিখের ক্রমও ঠিক

### UI-06: ফন্ট ৩৩ মাপের, কোণা ২২ রকম, ১১৩টি রঙ কোডে লেখা
- Priority: P2 · Status: ✅ Verified · Commit: 82cc762
- Root cause: token নেই।
- Files: lib/core/theme.dart, lib/screens/**
- Fix: ফন্ট ১০ মাপ, কোণা ৬ মাপ।
- Test: Unit: UI-06 (বাইরের মাপ দিলে CI ফেল)

### UI-07: একা পড়ে থাকা ⋮ বোতাম, কাটা ট্যাব ("Yesterda", "Purchas")
- Priority: P3 · Status: ✅ Verified · Commit: 82cc762
- Root cause: Wrap।
- Files: lib/ui/widgets.dart (FadeEnd)
- Fix: ট্যাবের শেষে মিলিয়ে যায়; ⋮ সঠিক জায়গায়।
- Test: Emulator-এর ছবিতে দেখা

### UI-08: ভেতরের নাম "warehouse_ledger" ও emoji আইকন মেশানো
- Priority: P3 · Status: 🟦 Fixed · Commit: 82cc762
- Root cause: —
- Files: lib/screens/settings_screen.dart, offline_bar.dart
- Fix: ভেতরের নামের বদলে সহজ নাম। ওয়েবের মতো emoji রাখা হয়েছে।
- Test: কোড; পর্দা দেখা হয়নি

### UI-09: একই কাজের দুই বোতাম: "Refresh Report" ও "Re-generate"; "Receivable" লেখা জায়গায় আসলে Received
- Priority: P3 · Status: 🟦 Fixed · Commit: 82cc762
- Root cause: —
- Files: lib/screens/reports_screen.dart, employees_screen.dart
- Fix: একটাই বোতাম; "Received" নাম ঠিক।
- Test: কোড; পর্দা দেখা হয়নি

### A11Y-01: সাদা লেখা ও রঙিন লেখার স্পষ্টতা কম
- Priority: P2 · Status: 🟦 Fixed · Commit: 25518c6
- Root cause: উজ্জ্বল রঙ।
- Files: lib/core/theme.dart
- Fix: লেখার রং গাঢ়; সবুজ ৫.০:১।
- Test: হিসাবে মাপা; পর্দা দেখা হয়নি

### A11Y-02: TalkBack-এ অনেক বোতামের নাম নেই
- Priority: P2 · Status: ✅ Verified · Commit: 675a361
- Root cause: label দেওয়া হয়নি।
- Files: lib/**
- Fix: সব আইকন বোতামের নাম আছে।
- Test: Unit: A11Y-02 (নাম না দিলে CI ফেল)

### A11Y-03: ফোনে লেখা বড় করলে স্থির মাপের জায়গা থেকে লেখা বেরিয়ে যেতে পারে
- Priority: P2 · Status: 🟦 Fixed · Commit: 675a361
- Root cause: স্থির উচ্চতা।
- Files: lib/main.dart
- Fix: বড় লেখার সীমা ১.০–১.৩।
- Test: কোড; ফোনে বড় লেখায় দেখা হয়নি

### A11Y-04: কিছু বোতাম ৪৮×৪৮-এর চেয়ে ছোট, ১৯১ জায়গায় লেখা ১১ px-এর কম
- Priority: P2 · Status: 🟦 Fixed · Commit: 675a361
- Root cause: ছোট ফোনে সব ধরানোর চেষ্টা।
- Files: lib/ui/widgets.dart, shell
- Fix: চাপার জায়গা ৪৮, লেখা কমপক্ষে ১২।
- Test: লেখার মাপ UI-06 টেস্টে; চাপার জায়গা কোডে

### I18N-01: ১,৬৬৮ লেখার ৮৯৩টির বাংলা/আরবি নেই, ইংরেজিই থাকে
- Priority: P1 · Status: ✅ Verified · Commit: 4f53a07, 0597c28, fca3506
- Root cause: নতুন লেখা অনুবাদ ফাইলে যোগ হয় না, কোনো চেক নেই।
- Files: assets/i18n.tsv
- Fix: ৪,২৮৪ লেখার বাংলা ও আরবি।
- Test: Unit: I18N-01 (২টি; অনুবাদ না থাকলে CI ফেল); Emulator-এর ছবি

### ENH-01: দ্রুত বিক্রি: "নগদে পুরো পরিশোধ" এক বোতামে সেভ
- Priority: P4 · Status: 🟦 Fixed · Commit: 675a361
- Root cause: —
- Files: lib/screens/wholesale/pos_view.dart
- Fix: "নগদে পুরো পরিশোধ: সেভ" এক বোতাম।
- Test: কোড; পর্দা দেখা হয়নি

### ENH-02: নিচের বারের মাঝে বড় "+" দিয়ে সব নতুন এন্ট্রি
- Priority: P4 · Status: 🟦 Fixed · Commit: 675a361
- Root cause: —
- Files: lib/screens/shell_view.dart
- Fix: মাঝের + বোতামে ৪ রকম নতুন এন্ট্রি।
- Test: কোড; পর্দা দেখা হয়নি

### ENH-03: Dark mode
- Priority: P4 · Status: ⛔ Blocked · Commit: —
- Root cause: —
- Files: —
- Fix: Dark mode নতুন ডিজাইন; মালিকের সিদ্ধান্ত লাগবে।
- Test: —

### ENH-04: স্ক্যানের জানালা ও দরকারি কোড-ধরন বেঁধে দেওয়া
- Priority: P4 · Status: 🟨 In Progress · Commit: 675a361
- Root cause: —
- Files: lib/ui/scanner.dart
- Fix: দরকারি কোড-ধরন বাঁধা হয়েছে। স্ক্যানের জানালা আসল ফোনে মেপে দিতে হবে।
- Test: কোড; ক্যামেরা পরীক্ষা হয়নি

### ENH-05: বাকি আদায়ের তালিকা: পুরনো বাকি আগে, এক চাপে WhatsApp
- Priority: P4 · Status: 🟦 Fixed · Commit: 675a361
- Root cause: —
- Files: lib/screens/reports_txn_report_wholesale_report.dart
- Fix: পুরনো বাকি আগে, ৩০/৬০/৯০ দিন, এক চাপে WhatsApp।
- Test: কোড; পর্দা দেখা হয়নি
