# What the automated tests cover

Run by `node --test app/test/*.test.mjs` and `flutter test` in `flutter_app`. *Phone* marks what only a real phone can show.

| # | Scenario | Test |
| --- | --- | --- |
| 1 | Bill sent again after a timeout | ledger: "an entry sent again after a lost answer is saved once", outbox: "a bill whose answer was lost is sent again under the same id" |
| 2 | Entry sent again after a restart | outbox: `"saved on this phone" is only said when it really is`, ledger as above |
| 3, 4 | Petrol from the past, 401 and 10,000 trips | ledger: "a petrol fill from the past prices all N trips after it" |
| 5, 6 | A month with 601 and 10,000 trips | ledger: "all N trips of a month are counted and can be paged through once each" |
| 7 | 30 refreshes with no change | cache: "30 refreshes and fast tab changes ask nothing" |
| 8 | 200 quick tab changes | cache: "200 quick tab changes and many months stay small" |
| 9 | Two phones at once | cache: "a change on another phone reads only what it touches", ledger: "arrives twice at the same moment, or from two phones" |
| 10 | Offline entries, then connected | outbox: whole file, shell: "a trip made offline is queued" |
| 11 | App killed while a trip ends | outbox: "a trip is safe from the moment it ends" |
| 12 | Another account with entries waiting | outbox: "entries stay with the person who made them" |
| 13 | Sign out, ended session | security, account: "that has ended shows nothing, even offline" |
| 14 | Sign out everywhere | security: "signing out everywhere ends every session and live connection" |
| 15, 16 | Missed news, lost connection | cache: "changes missed while out of reach", "a lost connection comes back by itself" |
| 17 | Answers in the wrong order | cache: "an older answer that arrives late never replaces a newer one" |
| 18 | Server error on a kept page | cache: "a server error is never called live" |
| 19 | Midnight and a new month | cache: "a new month moves the lists on", "yesterday's answer is not right today" |
| 20 | Corrected and deleted entries | ledger, worker: "after any change every kept answer equals a fresh one" |
| 21 | Backup and restore | security: "a backup brings back everything once", backup: whole file |
| 22 | Trip recording during navigation | shell: "a usual place opens its ways and starts the trip there". *Phone*: with real guidance |
| 23 | Installing and updating the APK | CI job on an emulator, updater: whole file. *Phone*: the installer's own screens |
| 24 | A large database | 10,000 trips in ledger, "months, newest readings and newest trips are found by an index" |
| 25 | One account cannot see another | worker: "two people never see each other's data", security: "the owner of the oldest records cannot read other people's files" |

Costs, plans, payments and the admin pages: `app/test/costs.test.mjs`, `app/test/business.test.mjs`, `flutter_app/test/business_test.dart`. The payment company is imitated in these; a run against the Cashfree sandbox needs test keys of the merchant account.
