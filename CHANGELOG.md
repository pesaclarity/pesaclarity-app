# Changelog

All notable changes to the app. Versions follow [semantic versioning](https://semver.org): until 1.0, a `feat` bumps the minor version and a `fix` the patch. Entries from 0.2.0 on are written by release-please from commit titles (pull request titles until pull requests into `dev` were rebase-merged).

## [0.7.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.6.0...v0.7.0) (2026-12-17)


### Features

* **categories:** give a business its list when it says what it sells ([ed524a6](https://github.com/pesaclarity/pesaclarity-app/commit/ed524a6ef372c8425c5c9ec09522af93c1375111))
* **categories:** preview a merge and keep subcategories one level deep ([77ef1af](https://github.com/pesaclarity/pesaclarity-app/commit/77ef1af50549917fc783c934734567d4f6f297ff))
* **categories:** reorganise, move, merge and archive from Categories ([3b4fe9b](https://github.com/pesaclarity/pesaclarity-app/commit/3b4fe9b2352b6cafcd68a063f37318b0534d3a45))
* **insights:** add leakage review queue with evidence ([29e789b](https://github.com/pesaclarity/pesaclarity-app/commit/29e789b5faa80af13b0cf7ddbf1a21c2a801732f))
* **insights:** raise duplicate, withdrawal and Fuliza leakage for review ([21b4c4b](https://github.com/pesaclarity/pesaclarity-app/commit/21b4c4b6af56df6e1e7503597d96873ac63510a6))
* **payees:** stop asking for and showing leak type ([0508351](https://github.com/pesaclarity/pesaclarity-app/commit/0508351e7d37d7d5294ac4363bcc9d4c23114a7c))
* **settings:** space settings rows follow the space's kind ([287a30f](https://github.com/pesaclarity/pesaclarity-app/commit/287a30f19145b78806f9eba3adc4f7e3562393e7))
* **sms:** read NCBA Bank messages ([#635](https://github.com/pesaclarity/pesaclarity-app/issues/635)) ([39f413a](https://github.com/pesaclarity/pesaclarity-app/commit/39f413aab91266df508e86c60f77210055461ac8))


### Fixes

* **categories:** stop offering archived categories for new records ([ebf80d5](https://github.com/pesaclarity/pesaclarity-app/commit/ebf80d5ed6613a803e15dcde4b6b4089e36f2b61))
* **insights:** move the leakage amount under the receipt at large text ([f8c2084](https://github.com/pesaclarity/pesaclarity-app/commit/f8c2084d2bea8542213e1d1dfbfa78ddbd364c8a))
* **settings:** drop leak types from the Payees row ([0827509](https://github.com/pesaclarity/pesaclarity-app/commit/0827509aaa4feddb40dbbb1406345a783ee12f54))

## [0.6.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.26...v0.6.0) (2026-12-16)


### Features

* **ask:** one app-wide Show Ask toggle (D-2) ([dc31955](https://github.com/pesaclarity/pesaclarity-app/commit/dc319551d5772b6e20f5739ce3a62aa741c4943b))
* **categories:** archive, reorder, move and merge with undo; system categories protected ([e3f50eb](https://github.com/pesaclarity/pesaclarity-app/commit/e3f50eb346231cb6c33c2d95389a4bb2ff5f065c))
* **categories:** default template for new spaces; opt-in restructure with preview ([7b32f75](https://github.com/pesaclarity/pesaclarity-app/commit/7b32f75a2ad50b649479a391df5a4246a8188b09))
* **categories:** hide unused system categories; System group in Categories ([121298b](https://github.com/pesaclarity/pesaclarity-app/commit/121298b3feda5ebf6edf006beb3cbac0c1f1a3e7))
* **consulting:** add consulting tabs and the consulting Add menu ([12872bb](https://github.com/pesaclarity/pesaclarity-app/commit/12872bb58e791e874a28758434b81bdddd16370c))
* **consulting:** add the Clients list with create, edit, archive and restore ([fd874f2](https://github.com/pesaclarity/pesaclarity-app/commit/fd874f29a26ee49d08c768a688ae770694aa1fad))
* **consulting:** filter invoices by status, client, currency, period and search ([e22f0b1](https://github.com/pesaclarity/pesaclarity-app/commit/e22f0b1ee0d435848f0b6def5eae6fd02e448fb6))
* **consulting:** Import screen with template, mapping, preview and undo ([174a160](https://github.com/pesaclarity/pesaclarity-app/commit/174a16019f2a2876050c03d93b3b9a2bc96a6534))
* **consulting:** Vendors screen and New vendor from the Add menu ([81f40cc](https://github.com/pesaclarity/pesaclarity-app/commit/81f40cc3c4c7d77beb43da276d9e4dc710b5f9b5))
* **consulting:** work calendar by Day, Week and Month with start, end and timer ([96586a4](https://github.com/pesaclarity/pesaclarity-app/commit/96586a4b20f2905fcca2c0317e98f84f192da078))
* **db:** category controls, priorities, leakage, merges and revisions (v91, v92) ([2d84dd1](https://github.com/pesaclarity/pesaclarity-app/commit/2d84dd1312176892a142f9468e5ee8e0c5cdf50e))
* **db:** import batches and rows for client and vendor imports (v89) ([9fd6d4b](https://github.com/pesaclarity/pesaclarity-app/commit/9fd6d4ba873d805fcac0077f6310c4b4ceb4142a))
* **db:** optional start and end on time entries (v90) ([800fcfd](https://github.com/pesaclarity/pesaclarity-app/commit/800fcfd62c78d18f6ec4a211a66f1c211bad14cc))
* **db:** vendors table and optional vendor on reimbursable expenses (v88) ([3c2c05b](https://github.com/pesaclarity/pesaclarity-app/commit/3c2c05bec5e71dbbbe2ebc4ea2d5534b67288da9))
* **home:** add Calculation and reported issues ([09be667](https://github.com/pesaclarity/pesaclarity-app/commit/09be66715e37de8bce62ec82470c288a16f328d8))
* **home:** put Safe to spend first and add Financial health ([5cc17c7](https://github.com/pesaclarity/pesaclarity-app/commit/5cc17c71657be0be006503d17698f826459deff9))
* **insights:** add spending priorities and financial costs ([928c901](https://github.com/pesaclarity/pesaclarity-app/commit/928c9011ac2851364dddffc3342402460665a93f))
* **insights:** leakage assessments stored with events and read by Insights and Health ([9576ecb](https://github.com/pesaclarity/pesaclarity-app/commit/9576ecb89a11cc4061a426977bc4ca04bbb331c6))
* **insights:** leakage counts confirmed assessments only; fees are financial costs ([9ab8368](https://github.com/pesaclarity/pesaclarity-app/commit/9ab8368340d0974ae57fc280b735a32af7fb6f5e))
* **insights:** spending in Begging is confirmed leakage unless dismissed ([70f65e3](https://github.com/pesaclarity/pesaclarity-app/commit/70f65e3e178a326b0bd61ba63a388e4c33690672))
* **ledger:** grade balance differences by significance ([80b3939](https://github.com/pesaclarity/pesaclarity-app/commit/80b393994a688083b8c4a9913d5b7c2de7835434))
* **plan:** budget revisions with original beside revised at month end (SC-9) ([8bd9513](https://github.com/pesaclarity/pesaclarity-app/commit/8bd9513d1876661af36560459bad41ad21052388))
* **settings:** Settings with space switcher, space and app sections; noun titles ([57f3fd7](https://github.com/pesaclarity/pesaclarity-app/commit/57f3fd7e9a6c4e76497e179e8ca3a9400ef6cdc5))
* **spaces:** choose default or custom categories for a new space ([06fd91f](https://github.com/pesaclarity/pesaclarity-app/commit/06fd91fa8b32b0ea071bc23476c25bff4a04b7c4))
* **tax:** tax computation off for new spaces; one source for withholding clients ([ff1c252](https://github.com/pesaclarity/pesaclarity-app/commit/ff1c252c9b51554335f269f39ec6d60c4aa6ad82))


### Fixes

* **budget:** no share for a zero budget, over by the whole amount ([c6af5f1](https://github.com/pesaclarity/pesaclarity-app/commit/c6af5f118e7534a430e891d933a25e212fad33dc))
* **consulting:** invoice totals fit at 2x text ([976b92c](https://github.com/pesaclarity/pesaclarity-app/commit/976b92ccd581df9d0f94df588fa49ffd5b806d0f))
* **import:** column choices wrap under labels and buttons grow at large text ([29332c4](https://github.com/pesaclarity/pesaclarity-app/commit/29332c4910d089bcf9425f07f1c5ea9039ebc578))
* **insights:** cost and priority lines keep labels whole at large text ([9bdeda2](https://github.com/pesaclarity/pesaclarity-app/commit/9bdeda25c4f41eafa77ab708fcf186177543d1b5))
* **insights:** Financial costs and priorities follow Financial health ([af12fa8](https://github.com/pesaclarity/pesaclarity-app/commit/af12fa8ff90123c8d2b1e6d001c82daa99b6aff2))
* **ledger:** screens recompute once per message scan, not per batch ([016ca60](https://github.com/pesaclarity/pesaclarity-app/commit/016ca60a40a49414fdf12c55ad7f7b783b3430b6))
* **ledger:** separate the current balance gap from earlier differences ([2bd2a27](https://github.com/pesaclarity/pesaclarity-app/commit/2bd2a272d34d1451d047e41b9e58e50f0a3739a3))
* load screens and resume reading on a very large inbox ([14ad2e3](https://github.com/pesaclarity/pesaclarity-app/commit/14ad2e36c2ea87d8c72faf2a7df40c67ab77d412))
* **sms:** keep a scan's place every chunk when the phone sends all at once ([452be6a](https://github.com/pesaclarity/pesaclarity-app/commit/452be6a9c602b9712de06a06b758a3d05605c9ce))
* **sms:** read a large inbox in chunks and resume a stopped scan ([23de07a](https://github.com/pesaclarity/pesaclarity-app/commit/23de07a2e1e38a6bc8abb7a47c9cd105c4383ed8))
* **sms:** read the inbox on the phone a chunk at a time ([b5f7ea3](https://github.com/pesaclarity/pesaclarity-app/commit/b5f7ea3909cb48e2a40c5737581ceee3fbeebf23))

## [0.5.26](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.25...v0.5.26) (2026-12-15)


### Features

* **balances:** add it or delete each balance-check item, deletes kept with a reason ([4c09448](https://github.com/pesaclarity/pesaclarity-app/commit/4c094480b037d870af361388fb99eb19cca54bd3))
* **balances:** loan check, kept gap choices and month close on the balance check ([4a69401](https://github.com/pesaclarity/pesaclarity-app/commit/4a6940116468b003885214e74b3693882e174481))
* **balances:** name journal entries that keep the duplicate guard out ([13739c7](https://github.com/pesaclarity/pesaclarity-app/commit/13739c7fa5db317f1375cd733b9fc60fc4881ed2))
* **balances:** show data health and say what the balance check cannot keep yet ([8828f78](https://github.com/pesaclarity/pesaclarity-app/commit/8828f78588ead49c12918da4499f18379d00f6f0))
* **balances:** show what waits for a category on each account ([aa02fd3](https://github.com/pesaclarity/pesaclarity-app/commit/aa02fd30c34956a1534d5d515b7afad7c4a5fe36))
* **books:** clear cross-currency recoveries and collect posting gaps ([0aefe30](https://github.com/pesaclarity/pesaclarity-app/commit/0aefe303e88e593716541653bf4fc6cb2422ff67))
* **books:** guard null-memo journal entries as schema 85 ([b169b50](https://github.com/pesaclarity/pesaclarity-app/commit/b169b503d54f2f898c2cee3cf0da8c2d23436947))
* **books:** post consulting Books into the space journal once, replacing linked income ([04bcaf9](https://github.com/pesaclarity/pesaclarity-app/commit/04bcaf9c131ded9cf8806897c536c210ec1860f8))
* **books:** post credit sales, purchases, stock, withheld tax and interest adjustments in the journal ([1e714fc](https://github.com/pesaclarity/pesaclarity-app/commit/1e714fcf599f46754bcd30ca01ada2a76a3a15e0))
* **books:** post on-behalf supplier payments to Recoverable from clients ([2db0be7](https://github.com/pesaclarity/pesaclarity-app/commit/2db0be75a96bb44f5a19c971c9eb050e46a2d320))
* **books:** post stock bought to sell, interest paid by hand and owed before in the journal ([2c2c030](https://github.com/pesaclarity/pesaclarity-app/commit/2c2c03084e05aea3104a903687a582eb278a2a68))
* **consulting:** add billing calculation core with October acceptance fixture ([ca57916](https://github.com/pesaclarity/pesaclarity-app/commit/ca579168e68f7252e389da36eb7c28f8858561ba))
* **consulting:** add billing schema steps 71 to 79 ([96850ec](https://github.com/pesaclarity/pesaclarity-app/commit/96850ecd83454fcd0f75149dc095983ba37dfbf9))
* **consulting:** add files and photos to a package and preview the template on A4 ([42fa915](https://github.com/pesaclarity/pesaclarity-app/commit/42fa91535b9db65a671f2d0f61d746ec9e009dcb))
* **consulting:** add the client workspace with merge and undo, engagement detail and time to invoice ([72f0a5f](https://github.com/pesaclarity/pesaclarity-app/commit/72f0a5f2596d6339826441586c4eda1d2c4f57ab))
* **consulting:** add the consulting overview with what is owed by age per currency ([1ba409f](https://github.com/pesaclarity/pesaclarity-app/commit/1ba409f35f78117a4d815224762839b4c1ea660e))
* **consulting:** add the timesheet with timer, bulk edit and month billing ([7fa9bde](https://github.com/pesaclarity/pesaclarity-app/commit/7fa9bdebcbff907ee1ff3bbe3e2c4b36207e438b))
* **consulting:** bill projects at their own rate and post the certificate amount ([d83ac56](https://github.com/pesaclarity/pesaclarity-app/commit/d83ac5621679715118df58b6616c2f45bef8dee1))
* **consulting:** build a draft for a client and period and show its lines ([2d9ae94](https://github.com/pesaclarity/pesaclarity-app/commit/2d9ae94ac8c42f287f2c2f2e1b8d91463599c14f))
* **consulting:** choose each expense's reimbursement basis before issue ([2b52653](https://github.com/pesaclarity/pesaclarity-app/commit/2b52653252daa0f57e6743387a6bf4ed1f03283f))
* **consulting:** create engagements and link drafts to retainer months ([7fa815f](https://github.com/pesaclarity/pesaclarity-app/commit/7fa815f30f4b3edaff708fa53e0fc318bb15ba91))
* **consulting:** date, link, reverse and save payments once, with recoverable rate errors ([5123555](https://github.com/pesaclarity/pesaclarity-app/commit/51235555a5c6e3cb8719aa6d42427c1465948eb4))
* **consulting:** derive each invoice's Books postings per the approved proposal ([5987069](https://github.com/pesaclarity/pesaclarity-app/commit/59870691a13e7fe5992363a25c7e79de0a095af9))
* **consulting:** expenses and invoice reads in the repository ([2470ec4](https://github.com/pesaclarity/pesaclarity-app/commit/2470ec418ae54395e7f4042d3a1d19c7e759309e))
* **consulting:** keep an invoice package's order per invoice and client ([5da7480](https://github.com/pesaclarity/pesaclarity-app/commit/5da7480851b962d892c891aa9465c10d2df131b1))
* **consulting:** list invoices by status, record payments and forfeit ([a766324](https://github.com/pesaclarity/pesaclarity-app/commit/a766324c5e47fcfeab6a8a3289af055ee9ec492b))
* **consulting:** match payments to money in, undo matches and manage client credit ([2dd7aaa](https://github.com/pesaclarity/pesaclarity-app/commit/2dd7aaa072cc70c39adfb43fc27bc729774d99f8))
* **consulting:** offer 5% short as withholding and track WHT certificates ([58a383a](https://github.com/pesaclarity/pesaclarity-app/commit/58a383a83f8e75c5366b8cd84eea3c64b9850e04))
* **consulting:** offer each offline rate apart, online only on request ([4e9d532](https://github.com/pesaclarity/pesaclarity-app/commit/4e9d5326b690660870f282b1dbb09a226aef22ad))
* **consulting:** order and check an invoice package before sharing it ([438da90](https://github.com/pesaclarity/pesaclarity-app/commit/438da90cfa3f48589e821a8e9bd13757a711e4d5))
* **consulting:** pay several invoices of one client from one receipt ([55a7158](https://github.com/pesaclarity/pesaclarity-app/commit/55a715895de2fee2791d9b43e25c0568b16137c0))
* **consulting:** pick and confirm an invoice's rates offline ([4db3c66](https://github.com/pesaclarity/pesaclarity-app/commit/4db3c662edba56d50b68132c70478533f3b103d4))
* **consulting:** pick the engagement on a new time entry ([a7fd166](https://github.com/pesaclarity/pesaclarity-app/commit/a7fd1665d5dd192961776b7682f298617975fd7e))
* **consulting:** plan a monthly retainer and show the budget at current pace ([27e4863](https://github.com/pesaclarity/pesaclarity-app/commit/27e48639135bdac49d8b8cdaeafdee38cf8a2344))
* **consulting:** post client credits and third-currency receipts in the Books ([9647987](https://github.com/pesaclarity/pesaclarity-app/commit/9647987e23b6c247079b4607462ae71bfec51a71))
* **consulting:** price from snapshots, post invoices and choose rates ([22a534c](https://github.com/pesaclarity/pesaclarity-app/commit/22a534c837e8dcba5e4125bc326be9397f988977))
* **consulting:** record a payment with withholding and charges atomically ([87dc6a5](https://github.com/pesaclarity/pesaclarity-app/commit/87dc6a5686c986652a48e2da9fc09c21ff9c0564))
* **consulting:** record and approve reimbursable expenses with a duplicate check ([9341676](https://github.com/pesaclarity/pesaclarity-app/commit/9341676ce592b7002978192aa4c074ca2c9d08b3))
* **consulting:** refuse allocations beyond their transaction and report legacy duplicates ([9625f24](https://github.com/pesaclarity/pesaclarity-app/commit/9625f24f8be6b068e8e7a4957655783199dc579c))
* **consulting:** remember when two clients are not the same ([0101f2b](https://github.com/pesaclarity/pesaclarity-app/commit/0101f2b979f80eb3b768c89c1f8d680acbbaa3ca))
* **consulting:** resolve older invoices on screen and skip resolved credit sales in the Books ([a3658b7](https://github.com/pesaclarity/pesaclarity-app/commit/a3658b7af1c6643325534af7f587b11f541b06e7))
* **consulting:** run monthly billing on the database ([bf8e714](https://github.com/pesaclarity/pesaclarity-app/commit/bf8e71488a15aa01a19720d67c10685d5250f3e6))
* **consulting:** set the invoice template's terms, note and timesheet layout once ([1c1fc71](https://github.com/pesaclarity/pesaclarity-app/commit/1c1fc71a3b182b573d7237ef759e780d9b786427))
* **consulting:** settle invoices by recorded WHT and charges, grace days, forfeit remaining only ([57cedbf](https://github.com/pesaclarity/pesaclarity-app/commit/57cedbf41670df9092981419426103581032b10b))
* **consulting:** show how a foreign-currency payment settled and its realised FX ([d74e3c0](https://github.com/pesaclarity/pesaclarity-app/commit/d74e3c0db4df5f93746c45776eaa37252fdbab61))
* **consulting:** show posting gaps in the Books and on the invoice ([fccffcf](https://github.com/pesaclarity/pesaclarity-app/commit/fccffcf814c8221d1c05c4824227aa5fdcb63476))
* **consulting:** show the draft's tax line ([3436515](https://github.com/pesaclarity/pesaclarity-app/commit/3436515c0be1e699de72796f6e04ab3092fd03a0))
* **consulting:** show the KES split and the number an invoice will be issued as ([9e2ed4c](https://github.com/pesaclarity/pesaclarity-app/commit/9e2ed4cc726610cbe67ecc6238b9b8692611cf59))
* **consulting:** time entries, timer and copy last week in the repository ([4528605](https://github.com/pesaclarity/pesaclarity-app/commit/45286055b58782471dd0092016fafd0821c5f5fc))
* **data:** add the approved Books links as schema version 80 ([22a50b8](https://github.com/pesaclarity/pesaclarity-app/commit/22a50b850e75bfe92bad66153a0dc7291407b85b))
* **database:** add schema 81 ledger controls as one additive step ([01168e4](https://github.com/pesaclarity/pesaclarity-app/commit/01168e42cc8a37c42ca7977796980b22af0125b6))
* **data:** check balances after upgrading ([f703f28](https://github.com/pesaclarity/pesaclarity-app/commit/f703f28483132c07165fdcc7c772efb0acee278b))
* **data:** keep an encrypted copy and upgrade all or nothing ([aa3c4bf](https://github.com/pesaclarity/pesaclarity-app/commit/aa3c4bfc3ab689cc3efdacfc2c3af315ef4abb4f))
* **data:** show a safe screen when an upgrade fails ([8563d7d](https://github.com/pesaclarity/pesaclarity-app/commit/8563d7d286630e6e6a4473e938bbdab48d8ed9f9))
* **db:** add schema 87 filing, project rate and certificate columns ([0185393](https://github.com/pesaclarity/pesaclarity-app/commit/01853935deb6976c38f18c42d9b23f9f95a7e0d1))
* **db:** seed Begging on existing Personal spaces (schema v83) ([ccd0d70](https://github.com/pesaclarity/pesaclarity-app/commit/ccd0d70fcbaccc5e148414cf9776a702a0d2460a))
* **debts:** check a loan against the lender and book one dated interest adjustment ([4b8a65f](https://github.com/pesaclarity/pesaclarity-app/commit/4b8a65f730cca80e4fc6a701b8be5e0108065622))
* **debts:** reconcile a loan against the lender's statement balance ([3221c8a](https://github.com/pesaclarity/pesaclarity-app/commit/3221c8a9f0a58ae694cafb6fae547d4196be05ef))
* financial and consulting rehabilitation ([82755e5](https://github.com/pesaclarity/pesaclarity-app/commit/82755e50bd121a2b2d12fc15794655fdac4f7552))
* **home:** ask what needs the person first and confirm a salary before it plans ([a9c394f](https://github.com/pesaclarity/pesaclarity-app/commit/a9c394f4c6ca690885e3e7438a0f7e876049da93))
* **home:** remember when money in is not salary ([5a6f517](https://github.com/pesaclarity/pesaclarity-app/commit/5a6f517fc46c6940eae4772e968892aa705735a0))
* **insights:** count Begging spending as a leakage ([35c29be](https://github.com/pesaclarity/pesaclarity-app/commit/35c29be6ec69d7a038177e0bbfb91b4f1a68d26b))
* **invoices:** render and share an invoice package in its order ([a570749](https://github.com/pesaclarity/pesaclarity-app/commit/a570749ee788d53fd7a3213ac55d732bf4594c8b))
* **journal:** post changes to a closed month forward with a reason ([47f84f7](https://github.com/pesaclarity/pesaclarity-app/commit/47f84f73c3254bfedf83fce354e6f998075c904e))
* **journal:** value own transfers between currencies at the rate kept ([af6686c](https://github.com/pesaclarity/pesaclarity-app/commit/af6686c9f0a58971e935071b3f3a4de032e4e6aa))
* **ledger:** guard live journal entries against duplicate postings (v82) ([b5a115c](https://github.com/pesaclarity/pesaclarity-app/commit/b5a115c335b0df77ea07ec7a86aab5657938c43f))
* **plan:** attach one photo or PDF as proof when marking paid ([58765c8](https://github.com/pesaclarity/pesaclarity-app/commit/58765c883414d8110394f2a6b22f3e7e95ff7a4b))
* **plan:** mark a bill paid without a transaction and match its message later ([560dc8c](https://github.com/pesaclarity/pesaclarity-app/commit/560dc8ce18e381bb346b6ced351e0b392146ad10))
* **review:** explain income changed by version 66 and list money in to review ([02f8d0b](https://github.com/pesaclarity/pesaclarity-app/commit/02f8d0b20816190385afdb87f552ab293a116053))
* **storage:** add rules for clearing space safely ([8e8e107](https://github.com/pesaclarity/pesaclarity-app/commit/8e8e107434af9829e991a54ce4e8723ffc5f31c1))
* **storage:** show what the app keeps on the phone ([cbead24](https://github.com/pesaclarity/pesaclarity-app/commit/cbead24de63bcd3b65c64021ba06d39497334dc5))
* **tax:** add schema 84 statutory KES conversion columns ([13afe57](https://github.com/pesaclarity/pesaclarity-app/commit/13afe5729ff61807ace1753c2ac33e2bd8eb0723))
* **tax:** add schema 86 auditable tax obligation amendments ([5c04810](https://github.com/pesaclarity/pesaclarity-app/commit/5c04810c01af3e6ca94f137dcf19c67a961d8484))
* **tax:** gate TOT by income class and band, add VAT, WHT and instalment rules ([80d8fa2](https://github.com/pesaclarity/pesaclarity-app/commit/80d8fa297b8a78a8d7bc78bddcd99fee9660e50a))
* **tax:** keep obligations with their pack, allocate KRA payments and ask each income class ([7e2e9b4](https://github.com/pesaclarity/pesaclarity-app/commit/7e2e9b48cd4866d4b1057d0b272183fe55a88576))
* **tax:** list Kenyan rules as dated assumptions to verify with KRA ([c570a0c](https://github.com/pesaclarity/pesaclarity-app/commit/c570a0cc87351b9c9f89212e119538ca6454b982))
* **tax:** mark obligations filed and keep the year's instalments ([eaf2166](https://github.com/pesaclarity/pesaclarity-app/commit/eaf2166d7dacca3f66ecb930f60c79c260e9746d))
* **tax:** show amendment history, amend obligations and filing details ([1e09d40](https://github.com/pesaclarity/pesaclarity-app/commit/1e09d404976fec58323e318125e1ce421c2278d7))
* **tax:** show tax only in business spaces or when turned on ([c11e025](https://github.com/pesaclarity/pesaclarity-app/commit/c11e02576b3093df0d54f73297aff640c415efd3))
* **tax:** turn on tax tracking in Personal space settings ([5e67a13](https://github.com/pesaclarity/pesaclarity-app/commit/5e67a1331f5a10459a172ffc02acfc05afdd61ee))


### Fixes

* **balances:** keep a row's balance line whole at larger text ([595d881](https://github.com/pesaclarity/pesaclarity-app/commit/595d881a5dc3592a4f8c1ecd9f5f37abe3efd854))
* **books:** convert stock bought to sell in another currency as its transaction ([633a3cd](https://github.com/pesaclarity/pesaclarity-app/commit/633a3cdf647344b3f636a74bdb587bd5d562b3be))
* **books:** keep withheld tax in an unmarked database open as a Business space ([e36da37](https://github.com/pesaclarity/pesaclarity-app/commit/e36da37d6366c3f73b51c3633faf791281ffec47))
* **books:** value foreign client credit at its own carrying amount ([41970ed](https://github.com/pesaclarity/pesaclarity-app/commit/41970ed7544298b172676e1cc8f63a8240163305))
* **consulting:** check back-dated settlements against later history ([e895fda](https://github.com/pesaclarity/pesaclarity-app/commit/e895fda46ce6023de55425650b8a16676772ee2e))
* **consulting:** check every money input at run time ([a7dd82e](https://github.com/pesaclarity/pesaclarity-app/commit/a7dd82eda491da3c60f5704e624e393be31e4a3c))
* **consulting:** count only cash as collected ([d52746f](https://github.com/pesaclarity/pesaclarity-app/commit/d52746f4edec5fd197d0c8c9bbfbce3c3f0a86a0))
* **consulting:** keep a typed rate exactly as parsed ([c4af011](https://github.com/pesaclarity/pesaclarity-app/commit/c4af011de5908820c5d8c0113b47d5b7fa38accb))
* **consulting:** keep exchange-rate arithmetic exact and pairs valid ([da2ad7c](https://github.com/pesaclarity/pesaclarity-app/commit/da2ad7cab9810b0d310f99ca52bbaa85065649a2))
* **consulting:** keep payment status apart from overdue ([51dc734](https://github.com/pesaclarity/pesaclarity-app/commit/51dc7349a9a22386498cdd368a375b2c6fe94843))
* **consulting:** never guess what a comma in a rate means ([e0309c5](https://github.com/pesaclarity/pesaclarity-app/commit/e0309c52e146581f12d201bd3454eff279a46284))
* **consulting:** no native multiplication before the exact step ([70c6667](https://github.com/pesaclarity/pesaclarity-app/commit/70c6667939e4ab985d24cf51514512a9ffe6356b))
* **consulting:** pay outside an invoice all or nothing ([2fa337a](https://github.com/pesaclarity/pesaclarity-app/commit/2fa337a9dc12ce2d5affb3ddefa64b3e2e8ee876))
* **consulting:** preview a project's own rate in the time entry sheet ([50f436e](https://github.com/pesaclarity/pesaclarity-app/commit/50f436e9934cadf04d50c1b2ddc7cfb02e65e29e))
* **consulting:** refuse an entry named twice in one bill ([4a401e9](https://github.com/pesaclarity/pesaclarity-app/commit/4a401e90545cdabdc83b58c2565ba80d84ae659e))
* **consulting:** report invoice balances as at a date ([bf7d3be](https://github.com/pesaclarity/pesaclarity-app/commit/bf7d3be893fca21fbd2f591a909fc8ce41b685f3))
* **consulting:** report the billing position as at a date ([e7573be](https://github.com/pesaclarity/pesaclarity-app/commit/e7573bed1f7126b4e82c2f61d8fb715b4eec91bc))
* **consulting:** repost supplier Books on linked transaction changes ([af89b16](https://github.com/pesaclarity/pesaclarity-app/commit/af89b16e64ce0239647000ce75c80d314f490b59))
* **database:** name a full disk, refuse a newer file and verify every upgrade failure path ([3718cc2](https://github.com/pesaclarity/pesaclarity-app/commit/3718cc24c5b0adf7f61ed71664e925ca23840286))
* **domain:** check money values at run time, not by assert ([e40721f](https://github.com/pesaclarity/pesaclarity-app/commit/e40721f0d48f8a9344c491e1e8f679a09b5dbac4))
* **invoices:** bill day-rate hours on the timesheet page ([16e8b88](https://github.com/pesaclarity/pesaclarity-app/commit/16e8b88432cb41416732d2eb596f1bc99a34e8bd))
* **invoices:** never suggest one payment set across currencies ([1760a04](https://github.com/pesaclarity/pesaclarity-app/commit/1760a0447d90acfa566409f6180c3e6b56249802))
* **invoices:** print PDF amounts with the currency's minor digits ([8a4d94b](https://github.com/pesaclarity/pesaclarity-app/commit/8a4d94b60f74788d9d976c778669d991c4a52e3e))
* **ledger:** repost consulting Books on any change to what they are made from ([f6814e0](https://github.com/pesaclarity/pesaclarity-app/commit/f6814e0f1ca8499755770b4b4d5a4ba85b7d181b))
* **onboarding:** stop starting Plan from About you answers ([06875b6](https://github.com/pesaclarity/pesaclarity-app/commit/06875b66a90556231eb4e18b2d7780290c7f62cc))
* **plan:** list only categories the person planned in ([3676eed](https://github.com/pesaclarity/pesaclarity-app/commit/3676eed40be59bb6eb8d66f3b0ee929f386a4538))
* **plan:** require confirmation before inferred income starts a payday ([a40e86e](https://github.com/pesaclarity/pesaclarity-app/commit/a40e86e7e9063ecde59f929428bbcdee2ad58244))
* **plan:** wrap the group legend so twice the text size does not overflow ([ac6247c](https://github.com/pesaclarity/pesaclarity-app/commit/ac6247c59d3507fcb450d44e02de168ad37eabaa))
* **savings:** label interest figures as estimates, never guaranteed ([c9de170](https://github.com/pesaclarity/pesaclarity-app/commit/c9de170c525d703a21f2767910c3776a89340ab9))
* **savings:** name withholding rates and add daily and actual/365 estimates ([c1fba46](https://github.com/pesaclarity/pesaclarity-app/commit/c1fba46ddfbe4eebd0c1769981dcf1aae5066827))
* **storage:** wait for unlock before clearing the cache ([2dbd8dc](https://github.com/pesaclarity/pesaclarity-app/commit/2dbd8dcab198bc67d2691d2b508698dc5f0a8350))
* **tax:** check KRA payment allocations against the transaction ([dcfb350](https://github.com/pesaclarity/pesaclarity-app/commit/dcfb350bece28f0dae5314fc26691da2b67aa65e))
* **tax:** count only classified KRA payments against obligations ([9b909a7](https://github.com/pesaclarity/pesaclarity-app/commit/9b909a75087ed90eddb276be3de7227f63343aa7))


### Performance

* **ledger:** keep the journal duplicate guard on the source index ([4e2239d](https://github.com/pesaclarity/pesaclarity-app/commit/4e2239d689cbad19a3fbe1d765a127f5d1330d3f))

## [0.5.25](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.24...v0.5.25) (2026-12-13)


### Features

* hand-paid loan interest, flat-rate payoff, savings rates in sync and exports ([39e6b25](https://github.com/pesaclarity/pesaclarity-app/commit/39e6b254b3a3545f16237880328f93d0dd7c5739))
* loan interest entry, how interest is charged, savings rates and fixed deposits ([b078900](https://github.com/pesaclarity/pesaclarity-app/commit/b07890006ac52475000c1e171739de39f7ea0473))
* loan interest part, personal-space income rules, opening balance gain ([8a803a0](https://github.com/pesaclarity/pesaclarity-app/commit/8a803a0f93654e71ccc031ff0efdf8b2b4e55d20))


### Fixes

* money correctness: safe to spend, fees, journal balance ([0bae503](https://github.com/pesaclarity/pesaclarity-app/commit/0bae503179a3588898d7cfb2526031f7a4eeda5e))

## [0.5.24](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.23...v0.5.24) (2026-12-11)


### Features

* **app_status:** download code push patches automatically ([#604](https://github.com/pesaclarity/pesaclarity-app/issues/604)) ([5e9f3a8](https://github.com/pesaclarity/pesaclarity-app/commit/5e9f3a88f1c11f2788e6cc70be89970693be1830))
* **ask:** hide the floating Ask bar unless turned on in Profile ([#606](https://github.com/pesaclarity/pesaclarity-app/issues/606)) ([8d181c9](https://github.com/pesaclarity/pesaclarity-app/commit/8d181c90c511b0654b21a0cd55eb81de8fa09c84))


### Fixes

* apply the chosen time zone from the first frame, and count only what stays in a SACCO as saved ([6b752ff](https://github.com/pesaclarity/pesaclarity-app/commit/6b752ff8136160d69e9ca45f0c7ed70fd2b16bd8))
* **ios:** keep list ends and the Ask bar clear of the floating bars ([#605](https://github.com/pesaclarity/pesaclarity-app/issues/605)) ([9c9a0a7](https://github.com/pesaclarity/pesaclarity-app/commit/9c9a0a7bccacdf5b76533e0e8b65d0c8e0118694))

## [0.5.23](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.22...v0.5.23) (2026-12-08)


### Fixes

* **android:** list shorebird.yaml as a plain asset so shorebird release accepts it ([#601](https://github.com/pesaclarity/pesaclarity-app/issues/601)) ([7becf99](https://github.com/pesaclarity/pesaclarity-app/commit/7becf995e4bfcaf6adb7a2004dc331b40712abbb))

## [0.5.22](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.21...v0.5.22) (2026-12-08)


### Features

* **android:** add Shorebird OTA updates and update banner ([#596](https://github.com/pesaclarity/pesaclarity-app/issues/596)) ([932b9e1](https://github.com/pesaclarity/pesaclarity-app/commit/932b9e127277f59db196354a3ff095b14279591c))
* **balances:** bank balances you can trust ([#585](https://github.com/pesaclarity/pesaclarity-app/issues/585)) ([5d6a38a](https://github.com/pesaclarity/pesaclarity-app/commit/5d6a38aa3ec7e3faa04758856650ce614c901c84))


### Fixes

* **fuliza:** keep a split payment's time in UTC on phones outside UTC ([774c12b](https://github.com/pesaclarity/pesaclarity-app/commit/774c12b281a899c70869ca3208d002ab0fc53352))
* **safe-to-spend:** unknown bank balance is unknown, not below zero ([#592](https://github.com/pesaclarity/pesaclarity-app/issues/592)) ([fb6eff4](https://github.com/pesaclarity/pesaclarity-app/commit/fb6eff4ec1d0ad4f84c95cab7adf65434edb0bdf))
* **shell:** lists scroll clear of the tab and goal bars; goal bar can be closed ([#589](https://github.com/pesaclarity/pesaclarity-app/issues/589)) ([e3cb481](https://github.com/pesaclarity/pesaclarity-app/commit/e3cb4816bcced58f6eb0a9d15beb75cbafaf70d8))
* **spaces:** make Delete all my data work on iPhone and Android 12+ ([#587](https://github.com/pesaclarity/pesaclarity-app/issues/587)) ([772f514](https://github.com/pesaclarity/pesaclarity-app/commit/772f51477c017ea3c8e3f2cf98e99867e35b85d5))
* **wrapped:** ledger-level brought in and one kept figure ([#588](https://github.com/pesaclarity/pesaclarity-app/issues/588)) ([8aa7e0b](https://github.com/pesaclarity/pesaclarity-app/commit/8aa7e0b5bea268bd2be04fa5281122a1a208b0da))

## [0.5.21](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.20...v0.5.21) (2026-12-07)


### Fixes

* count Dec-to-Jan conversions in the landing year; keep paybills on their space ([#581](https://github.com/pesaclarity/pesaclarity-app/issues/581)) ([0416f82](https://github.com/pesaclarity/pesaclarity-app/commit/0416f82f2bd9d54d1e69f21e82ebb8c26ff3155b))

## [0.5.20](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.19...v0.5.20) (2026-12-06)


### Fixes

* **split:** post parts in the books and count other-space parts there ([#577](https://github.com/pesaclarity/pesaclarity-app/issues/577)) ([ef79792](https://github.com/pesaclarity/pesaclarity-app/commit/ef797922907ecb0dfc58e205e0b143c8c14c4454))

## [0.5.19](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.18...v0.5.19) (2026-12-05)


### Features

* **home:** your week, for you, on repeat, goal bar, swipe to sort and search suggestions ([#574](https://github.com/pesaclarity/pesaclarity-app/issues/574)) ([e6a7163](https://github.com/pesaclarity/pesaclarity-app/commit/e6a71638aae2bf851df5abab1b5d71df60913152))


### Fixes

* **balances:** M-Pesa shows the balance its messages state; fixing records never moves it ([#572](https://github.com/pesaclarity/pesaclarity-app/issues/572)) ([071bfeb](https://github.com/pesaclarity/pesaclarity-app/commit/071bfeb61600d5151abe179f391b32739401fc3a))

## [0.5.18](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.17...v0.5.18) (2026-12-05)


### Features

* **invoices:** record invoice payments, with what a foreign payment lost to the rate and fees ([#565](https://github.com/pesaclarity/pesaclarity-app/issues/565)) ([3a4abb9](https://github.com/pesaclarity/pesaclarity-app/commit/3a4abb927f3c692c4b5a6b0f5801e4a4b03ecfd5))
* **wrapped:** Your year, a story of any year's money ([#566](https://github.com/pesaclarity/pesaclarity-app/issues/566)) ([9087321](https://github.com/pesaclarity/pesaclarity-app/commit/9087321d9a473b85c764f9579cc3a0ad883cc96b))

## [0.5.17](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.16...v0.5.17) (2026-12-05)


### Features

* **contracts:** consultant contracts, month grid and contract invoices (phase 1) ([#557](https://github.com/pesaclarity/pesaclarity-app/issues/557)) ([9eaf4d1](https://github.com/pesaclarity/pesaclarity-app/commit/9eaf4d10260f49198165c7b7edc2126daca7b35a))
* My plan ([#549](https://github.com/pesaclarity/pesaclarity-app/issues/549)) ([73c0d7d](https://github.com/pesaclarity/pesaclarity-app/commit/73c0d7de0f0ae045cc639632817990620f627b6f))
* **services:** how you charge, monthly retainers and jobs by milestone ([#561](https://github.com/pesaclarity/pesaclarity-app/issues/561)) ([3c2f63e](https://github.com/pesaclarity/pesaclarity-app/commit/3c2f63eb7e72a2e6d56008ce4f48a298f5002229))


### Fixes

* **contracts:** foreign invoices in owed totals, an invoice a currency, bank details ([#558](https://github.com/pesaclarity/pesaclarity-app/issues/558)) ([69c1005](https://github.com/pesaclarity/pesaclarity-app/commit/69c10052a7a7f733ac78975dd77a6d410cf97eb4))
* **contracts:** month grid keeps the day fixed and scrolls projects and Hrs; contrast check measures where text is drawn ([#559](https://github.com/pesaclarity/pesaclarity-app/issues/559)) ([2dcb901](https://github.com/pesaclarity/pesaclarity-app/commit/2dcb9013e0028680ff772431ec5b2cbc8b77ff6d))

## [0.5.16](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.15...v0.5.16) (2026-12-02)


### Features

* act on audit decisions for taps, links and dead ends ([#535](https://github.com/pesaclarity/pesaclarity-app/issues/535)) ([59ea2a9](https://github.com/pesaclarity/pesaclarity-app/commit/59ea2a91935031f1612ecce7cb19e97aa787ac5f))
* **home:** days within your daily amount ([#520](https://github.com/pesaclarity/pesaclarity-app/issues/520)) ([482f760](https://github.com/pesaclarity/pesaclarity-app/commit/482f76043c6cef199c7dcb8df49c6a6591aed15d))
* **home:** keep a daily amount for the monthly figure too ([#533](https://github.com/pesaclarity/pesaclarity-app/issues/533)) ([34025f6](https://github.com/pesaclarity/pesaclarity-app/commit/34025f6949c70d0914ea0f30137769f3f6bde430))
* **home:** store each day's daily amount ([#519](https://github.com/pesaclarity/pesaclarity-app/issues/519)) ([97986d2](https://github.com/pesaclarity/pesaclarity-app/commit/97986d226c6d130340e868d79c3943e24223c8f7))
* **home:** streak freezes and reminders ([#521](https://github.com/pesaclarity/pesaclarity-app/issues/521)) ([e4b116c](https://github.com/pesaclarity/pesaclarity-app/commit/e4b116c5bea4711db7ed4e730051d3f6f545f6f9))
* **insights:** filters ([#527](https://github.com/pesaclarity/pesaclarity-app/issues/527)) ([e17c4f3](https://github.com/pesaclarity/pesaclarity-app/commit/e17c4f37c57017cb802423b956033f22fa3e85c6))
* **insights:** merge Your month into Insights and tidy its controls ([#544](https://github.com/pesaclarity/pesaclarity-app/issues/544)) ([18ba027](https://github.com/pesaclarity/pesaclarity-app/commit/18ba027b32cf6f228132240b2d24fb9572fad3f0))
* **insights:** monthly look-back ([#529](https://github.com/pesaclarity/pesaclarity-app/issues/529)) ([6ac64d3](https://github.com/pesaclarity/pesaclarity-app/commit/6ac64d331107d84cf46509a223051dd8da78c963))
* make small cash that doesn't break a no-spend day a setting ([#540](https://github.com/pesaclarity/pesaclarity-app/issues/540)) ([d39694b](https://github.com/pesaclarity/pesaclarity-app/commit/d39694b97207d83ef0ea7e75f10cf6fbd8c3f38d))
* **review:** Skip ([#531](https://github.com/pesaclarity/pesaclarity-app/issues/531)) ([41671b2](https://github.com/pesaclarity/pesaclarity-app/commit/41671b2af6f43527ea1c4dbc69a23e5cd7fb0c3f))
* **review:** Start sorting from… ([#532](https://github.com/pesaclarity/pesaclarity-app/issues/532)) ([b0cb304](https://github.com/pesaclarity/pesaclarity-app/commit/b0cb304d675e74122bab2e0065a3e9a1f04463da))


### Fixes

* audit clear-cut fixes (links, privacy, dead code) ([#534](https://github.com/pesaclarity/pesaclarity-app/issues/534)) ([c8c0b6e](https://github.com/pesaclarity/pesaclarity-app/commit/c8c0b6ee60ad48c57dcc4ad523b4fa531f94ef92))

## [0.5.15](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.14...v0.5.15) (2026-11-30)


### Features

* **look:** choose the accent colour from five presets ([#507](https://github.com/pesaclarity/pesaclarity-app/issues/507)) ([e00d73c](https://github.com/pesaclarity/pesaclarity-app/commit/e00d73c3834620c80e1e553f8863defd146075da))
* **look:** pick any accent colour on the Colour page ([#508](https://github.com/pesaclarity/pesaclarity-app/issues/508)) ([e96c68c](https://github.com/pesaclarity/pesaclarity-app/commit/e96c68cf7a998ab0d3a5ca91044ea4f8aa485368))
* **profile:** keep a small profile photo in Personal ([#509](https://github.com/pesaclarity/pesaclarity-app/issues/509)) ([ac73371](https://github.com/pesaclarity/pesaclarity-app/commit/ac73371a9989528d04638c17d70c3928c7143563))
* **profile:** show your photo on Profile, Home and Your spaces ([#510](https://github.com/pesaclarity/pesaclarity-app/issues/510)) ([2c48cd3](https://github.com/pesaclarity/pesaclarity-app/commit/2c48cd3547abe8bcf34bb5313f988eb67d0d370d))

## [0.5.14](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.13...v0.5.14) (2026-11-29)


### Features

* **activity:** edit and delete transactions typed in by hand ([#479](https://github.com/pesaclarity/pesaclarity-app/issues/479)) ([07fff84](https://github.com/pesaclarity/pesaclarity-app/commit/07fff843ee8e7346f2ba3652354f8784a68d0bc0))
* **activity:** hide a message's transaction from totals ([#481](https://github.com/pesaclarity/pesaclarity-app/issues/481)) ([4f1e789](https://github.com/pesaclarity/pesaclarity-app/commit/4f1e78973c2cbf0069dd8e6abfb2f9c23f8cf22e))
* **activity:** keep deleted transactions 30 days in Recently deleted ([#482](https://github.com/pesaclarity/pesaclarity-app/issues/482)) ([bb5e264](https://github.com/pesaclarity/pesaclarity-app/commit/bb5e2647a032d680d8c94bd895c1f3b7dce12fa9))
* **activity:** open an unsorted transaction in full from its quick sheet ([#484](https://github.com/pesaclarity/pesaclarity-app/issues/484)) ([a18bb1f](https://github.com/pesaclarity/pesaclarity-app/commit/a18bb1f0b6037af8577ee0e6e98a8807443bb622))
* **categories:** sort a new payee like its nearest sorted match ([#454](https://github.com/pesaclarity/pesaclarity-app/issues/454)) ([ecd7ab8](https://github.com/pesaclarity/pesaclarity-app/commit/ecd7ab8e88847f22e05d57936ed89b5cb4c5b98a))
* **payees:** ask "Same person?" and make two payees of one name one ([#487](https://github.com/pesaclarity/pesaclarity-app/issues/487)) ([13bba6b](https://github.com/pesaclarity/pesaclarity-app/commit/13bba6b70d315ac7684665d1331f6f5944049d45))
* **security:** restore or start again when the secure storage will not open ([#485](https://github.com/pesaclarity/pesaclarity-app/issues/485)) ([1381afe](https://github.com/pesaclarity/pesaclarity-app/commit/1381afea7c63c373706d8e9c2fcbda92480f2391))
* **sharing:** shared spaces say where each transaction came from, and whether it is hidden ([#483](https://github.com/pesaclarity/pesaclarity-app/issues/483)) ([291c39c](https://github.com/pesaclarity/pesaclarity-app/commit/291c39cee1772f4a900759bb0400cf5f856ce34c))
* **sync:** say what the server's quotas mean, and let the owner send a member everything again ([#494](https://github.com/pesaclarity/pesaclarity-app/issues/494)) ([e83ea97](https://github.com/pesaclarity/pesaclarity-app/commit/e83ea97a15e813e5f80d3f01089a867f89094304))
* **sync:** seal each group sync batch whole, so the server sees no size or header ([#490](https://github.com/pesaclarity/pesaclarity-app/issues/490)) ([7d62060](https://github.com/pesaclarity/pesaclarity-app/commit/7d62060c86d692e2c3284afc8476aa6d6c20db65))


### Fixes

* **activity:** let the "Use for all" note go, and say what it changed ([#470](https://github.com/pesaclarity/pesaclarity-app/issues/470)) ([f6d78b8](https://github.com/pesaclarity/pesaclarity-app/commit/f6d78b88d66b74968b7aeffd9f891936c7293ee4))
* **ask:** links under an answer open their tab, and the biggest payment says what it is ([#471](https://github.com/pesaclarity/pesaclarity-app/issues/471)) ([63e471e](https://github.com/pesaclarity/pesaclarity-app/commit/63e471ef48846d04db80d388b6e6577ec4c9b6b2))
* **auth:** stay signed in after an update or a renewal whose answer is lost ([#464](https://github.com/pesaclarity/pesaclarity-app/issues/464)) ([400aa36](https://github.com/pesaclarity/pesaclarity-app/commit/400aa361ac2e5342a1dec227147347137421f233))
* **balances:** keep and check each account in its own currency ([#472](https://github.com/pesaclarity/pesaclarity-app/issues/472)) ([b729e80](https://github.com/pesaclarity/pesaclarity-app/commit/b729e8071d968600ea7f8513178fc12d1d1442d4))
* **books:** count a reversed payment and a customer overpayment right ([#468](https://github.com/pesaclarity/pesaclarity-app/issues/468)) ([f120a56](https://github.com/pesaclarity/pesaclarity-app/commit/f120a56815d5874b7f6ca4d4bf7709ddfcf2b6ef))
* **cash:** keep typed cash, count the float, and close same-minute gaps ([#469](https://github.com/pesaclarity/pesaclarity-app/issues/469)) ([8aa9ae4](https://github.com/pesaclarity/pesaclarity-app/commit/8aa9ae4b2d776dd87728f5442fc083b5c4e67009))
* **categories:** ask before sorting a person like a namesake on another number ([#463](https://github.com/pesaclarity/pesaclarity-app/issues/463)) ([ce65ee8](https://github.com/pesaclarity/pesaclarity-app/commit/ce65ee88f3b3cc9ab9d4ecbfc63094a7c2b39c6d))
* **categories:** keep a category with a monthly budget top-level ([#457](https://github.com/pesaclarity/pesaclarity-app/issues/457)) ([910d727](https://github.com/pesaclarity/pesaclarity-app/commit/910d7274485963218283883a2c8367a7e3da7580))
* **forms:** keep what was typed, and say when backups cannot load ([#475](https://github.com/pesaclarity/pesaclarity-app/issues/475)) ([9f19982](https://github.com/pesaclarity/pesaclarity-app/commit/9f19982c28b8d466a9e21299c6e1e2e5909381a9))
* **goals:** stop a new loan showing as net worth going up ([#458](https://github.com/pesaclarity/pesaclarity-app/issues/458)) ([8ed59ff](https://github.com/pesaclarity/pesaclarity-app/commit/8ed59fff7e5a3d93f4543cac3e4ac5726400fcd5))
* **home:** the daily amount ignores payday and next month's bills ([#456](https://github.com/pesaclarity/pesaclarity-app/issues/456)) ([832bb42](https://github.com/pesaclarity/pesaclarity-app/commit/832bb424ea4bbdec1aa1a348f10cec5d4ada57d2))
* **income:** count a usual week only from the weeks since records began ([#459](https://github.com/pesaclarity/pesaclarity-app/issues/459)) ([b492815](https://github.com/pesaclarity/pesaclarity-app/commit/b492815c71e0b2d0f22313f8725734c170e3c46b))
* **insights:** one spending total, and shares that add up, with a refund ([#460](https://github.com/pesaclarity/pesaclarity-app/issues/460)) ([39e7447](https://github.com/pesaclarity/pesaclarity-app/commit/39e744704dcb3d528b9a1f9072895f95cfb493e4))
* **layout:** whole money figures and titles on narrow phones, and named Insights rows ([#474](https://github.com/pesaclarity/pesaclarity-app/issues/474)) ([2374dc8](https://github.com/pesaclarity/pesaclarity-app/commit/2374dc8e29c4d6ee943c25380f3fa3687d03a7d3))
* **navigation:** back undoes a jump, then goes to Home, then leaves ([#480](https://github.com/pesaclarity/pesaclarity-app/issues/480)) ([f271729](https://github.com/pesaclarity/pesaclarity-app/commit/f271729601f1061bdcb0c19f6f3b841ba457e458))
* **plan:** take an arrear away when the bill's payment shows up late ([#461](https://github.com/pesaclarity/pesaclarity-app/issues/461)) ([edcab99](https://github.com/pesaclarity/pesaclarity-app/commit/edcab99ab4be23e914479713e59c419dc70beade))
* **review:** clear notices like the one that is not money ([#473](https://github.com/pesaclarity/pesaclarity-app/issues/473)) ([aa1d962](https://github.com/pesaclarity/pesaclarity-app/commit/aa1d962478f82e6366d1d1ad5b70bbf0cf140443))
* **review:** say "Not money" in few words, with Undo ([#486](https://github.com/pesaclarity/pesaclarity-app/issues/486)) ([146b36c](https://github.com/pesaclarity/pesaclarity-app/commit/146b36c9f4c2f6ca2d6f89d2a4073421b308b4d7))
* **security:** never delete a secret the phone could not read ([#478](https://github.com/pesaclarity/pesaclarity-app/issues/478)) ([95e64d0](https://github.com/pesaclarity/pesaclarity-app/commit/95e64d0166ea3b85a0f8f534a70c1d9820e979f8))
* **sharing:** keep an update sealed before its sender heard of a removal ([62bcd83](https://github.com/pesaclarity/pesaclarity-app/commit/62bcd83a1969f913db2ba68c30c38026b3dbc650))
* **sharing:** refuse a join request with a member's key, and never remove a key a member holds ([#499](https://github.com/pesaclarity/pesaclarity-app/issues/499)) ([0354d33](https://github.com/pesaclarity/pesaclarity-app/commit/0354d3327b54b2d7a8624f55d01d5bd9244542dc))
* **sms:** tell which messages are one payment ([#465](https://github.com/pesaclarity/pesaclarity-app/issues/465)) ([8c21008](https://github.com/pesaclarity/pesaclarity-app/commit/8c210085f56a56643d9aec1f9046b23bf5e947f8))
* **statements:** end where the statement does, on the account it is for ([#467](https://github.com/pesaclarity/pesaclarity-app/issues/467)) ([1bdba2b](https://github.com/pesaclarity/pesaclarity-app/commit/1bdba2b08bbafea6613f9b8a7b3495666a9789b3))
* **theme:** notes at the foot of the screen look like the app, and read in dark ([#477](https://github.com/pesaclarity/pesaclarity-app/issues/477)) ([894491c](https://github.com/pesaclarity/pesaclarity-app/commit/894491cbe0d7e253efb40e3751c5b17b6c5e5e5a))
* **wording:** a transaction's day and kind, and one count after setup ([#476](https://github.com/pesaclarity/pesaclarity-app/issues/476)) ([ad04ea6](https://github.com/pesaclarity/pesaclarity-app/commit/ad04ea6895b884969ec9d46fc1c55c937a1dfd25))

## [0.5.13](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.12...v0.5.13) (2026-11-28)


### Features

* **review:** tell once when an institution's messages change format ([#447](https://github.com/pesaclarity/pesaclarity-app/issues/447)) ([1629e54](https://github.com/pesaclarity/pesaclarity-app/commit/1629e54d22daeeff69125c42fb47cba5086ecb44))

## [0.5.12](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.11...v0.5.12) (2026-11-27)


### Features

* **categories:** subcategories ([#443](https://github.com/pesaclarity/pesaclarity-app/issues/443)) ([d09cd37](https://github.com/pesaclarity/pesaclarity-app/commit/d09cd372ad06844be5817a8654fc5aa0217774d1))


### Fixes

* **ask:** carry on a dropped model download by itself ([#442](https://github.com/pesaclarity/pesaclarity-app/issues/442)) ([4e12ddd](https://github.com/pesaclarity/pesaclarity-app/commit/4e12dddb208e1678cdec39b31448d6631160cbd8))
* **categories:** change one transaction's category, offer the rest ([#444](https://github.com/pesaclarity/pesaclarity-app/issues/444)) ([0b27c8f](https://github.com/pesaclarity/pesaclarity-app/commit/0b27c8f03fe9d0fb859ab29876ece5cc42d648ea))
* **review:** read waiting messages again once a layout is saved ([#445](https://github.com/pesaclarity/pesaclarity-app/issues/445)) ([3fe0d9f](https://github.com/pesaclarity/pesaclarity-app/commit/3fe0d9fa80be638e555e2dafe7d58c0c4ab9197b))

## [0.5.11](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.10...v0.5.11) (2026-11-27)


### Features

* **ask:** fine-tuned Light money model ([6537d19](https://github.com/pesaclarity/pesaclarity-app/commit/6537d199f46b508cd47a719fa032142a1dbb9c4f))
* **ask:** the fine-tuned Light money model in the catalogue ([3d1c286](https://github.com/pesaclarity/pesaclarity-app/commit/3d1c286d4356b11aa859c8c62be670ddb769c418))

## [0.5.10](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.9...v0.5.10) (2026-11-26)


### Features

* **ask:** local money model for better answers on capable phones ([#431](https://github.com/pesaclarity/pesaclarity-app/issues/431)) ([15ec566](https://github.com/pesaclarity/pesaclarity-app/commit/15ec5667f6750b700135939791c17c02574618fc))
* **categoriser:** transport, salary and money from people ([f6caf25](https://github.com/pesaclarity/pesaclarity-app/commit/f6caf2556a03564721400e7fb153d24015c54063))
* **categoriser:** transport, salary and money from people ([8493fc6](https://github.com/pesaclarity/pesaclarity-app/commit/8493fc68181772b5d3647b7a7fdaea862637efe9))
* on-phone language model experiment (test builds only) ([78e809e](https://github.com/pesaclarity/pesaclarity-app/commit/78e809ee6d9580a0aab96f9da6facec4475276aa))
* on-phone language model experiment for test builds ([d3567e4](https://github.com/pesaclarity/pesaclarity-app/commit/d3567e44a0b8ff07426954ca984a32de098eb7a5))


### Fixes

* **play:** update only through Google Play ([#433](https://github.com/pesaclarity/pesaclarity-app/issues/433)) ([4e0b134](https://github.com/pesaclarity/pesaclarity-app/commit/4e0b134d40e7975822fbd8aefc7f9dbfacd7e7cb))

## [0.5.9](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.8...v0.5.9) (2026-11-25)


### Features

* add group sync client for shared spaces, off by default ([6a0ef07](https://github.com/pesaclarity/pesaclarity-app/commit/6a0ef071c59e89ff178a489148aaa080a20a38d6))
* add group sync client for shared spaces, off by default ([fda7187](https://github.com/pesaclarity/pesaclarity-app/commit/fda7187dc1b41822131e065a5ed97dec96ae5ef5))
* **home:** money since payday ([6bea02c](https://github.com/pesaclarity/pesaclarity-app/commit/6bea02c7e1e17ebf082693195ad3d162d97cfaae))
* **home:** show money since payday instead of the calendar month ([393932c](https://github.com/pesaclarity/pesaclarity-app/commit/393932c657d9a7e881c5eae98bb3500c3c946009))
* rayo-only test builds and Model engine in Profile › About ([bccce39](https://github.com/pesaclarity/pesaclarity-app/commit/bccce3941b96c68d42deacbc246836c806b7a1a6))
* rayo-only test builds, model engine in Profile › About, on-device model test ([349d078](https://github.com/pesaclarity/pesaclarity-app/commit/349d078dbe7fb05e1d774d7b4fb7151c63b2e466))
* **sharing:** group sync screens behind the GROUP_SYNC switch ([d9d662b](https://github.com/pesaclarity/pesaclarity-app/commit/d9d662b0d83aaea7df82ce0499352beb95f4d566))
* **sharing:** group sync screens behind the GROUP_SYNC switch ([aa7dab3](https://github.com/pesaclarity/pesaclarity-app/commit/aa7dab34d044fe63a2eab3af2356c83222a587e7))
* **spaces:** group approvals for shared spaces ([90507d5](https://github.com/pesaclarity/pesaclarity-app/commit/90507d53bfb9c98eed809e99c217ad3df89e28bf))
* **spaces:** group approvals for shared spaces ([c7d7c35](https://github.com/pesaclarity/pesaclarity-app/commit/c7d7c35fbdbec8d5437bb1b92b6968b9cfc8dcd7))
* **spaces:** share a Household or chama space by encrypted file (0031 stage 1) ([58d60a8](https://github.com/pesaclarity/pesaclarity-app/commit/58d60a83813cc7831f3c8640c4fddd03e9052f6d))


### Fixes

* **activity:** keep a row's subtitle words whole at large text ([f5b3c7c](https://github.com/pesaclarity/pesaclarity-app/commit/f5b3c7cb3602de969463781aae04301d31eb4588))
* **balances:** give old agent cash its Cash side, warn when cash is below zero ([657cc09](https://github.com/pesaclarity/pesaclarity-app/commit/657cc099b48df6f18a5e7cc4805ffba063a9e667))
* **balances:** give old agent cash its Cash side, warn when cash is below zero ([c2a1079](https://github.com/pesaclarity/pesaclarity-app/commit/c2a10793cb5dee704dfcf237c3674d6466dd2d69))
* **balances:** totals follow a corrected balance and leave out untracked lines ([22900c2](https://github.com/pesaclarity/pesaclarity-app/commit/22900c20a5f997157976699259f707280bcf758a))
* **balances:** totals follow a corrected balance and leave out untracked lines ([0a6b1c7](https://github.com/pesaclarity/pesaclarity-app/commit/0a6b1c70222dc04f02c92f16a66d21b680e5e677))
* **categoriser:** ship the model trained on payees as statements and SMS give them ([21bfe08](https://github.com/pesaclarity/pesaclarity-app/commit/21bfe080653e98b47845240b361cb5d0f4d276ad))
* **categoriser:** ship the model trained on payees as statements and SMS give them ([ccb0c25](https://github.com/pesaclarity/pesaclarity-app/commit/ccb0c25fdb665914993b05ff2af26b39081332bf))
* **ios:** list privacy permissions in the AltStore source ([4c35200](https://github.com/pesaclarity/pesaclarity-app/commit/4c352002da6edb905a873b9f4e4b56d52192e446))
* **ios:** list privacy permissions in the AltStore source ([eb3f996](https://github.com/pesaclarity/pesaclarity-app/commit/eb3f9962ad2d1c46dbc752da357f3faa44d6099f))
* **ledger:** agent cash goes into a Cash account ([5b031f0](https://github.com/pesaclarity/pesaclarity-app/commit/5b031f0c2a81d71548a45ed668b1fb2855d80ff4))
* **ledger:** agent cash goes into a Cash account ([5d342db](https://github.com/pesaclarity/pesaclarity-app/commit/5d342dbfeb46f3af9b88de41079eb7e7e99de1d8))
* **ledger:** cash at an agent is the person's own money ([f8b7d0e](https://github.com/pesaclarity/pesaclarity-app/commit/f8b7d0eb54da8b75217165012b064a1293883b39))
* **ledger:** cash at an agent is the person's own money ([dae84c3](https://github.com/pesaclarity/pesaclarity-app/commit/dae84c3dd270f18c2f44227fa133c67cc22a5381))
* **ledger:** count Fuliza's access fee once ([9ea1ba5](https://github.com/pesaclarity/pesaclarity-app/commit/9ea1ba51f095b4018c10c045e85c0cca4ba48f2a))
* **ledger:** count Fuliza's access fee once ([a0d89a3](https://github.com/pesaclarity/pesaclarity-app/commit/a0d89a33f4c0b35b2821b4fc7e665a2024e64733))
* safe to spend follows the pay cycle, not the calendar month ([28a60bd](https://github.com/pesaclarity/pesaclarity-app/commit/28a60bd45d32517b8f9a6812b1011d8b213a95e7))
* safe to spend follows the pay cycle, not the calendar month ([d51778e](https://github.com/pesaclarity/pesaclarity-app/commit/d51778e81f75b7380bcf4696b4130c31922a4417))
* **spaces:** join a shared space in two steps; scan codes with the camera ([4383640](https://github.com/pesaclarity/pesaclarity-app/commit/4383640c8de81b0b2690c917e93fdf0022193934))
* **totals:** one spending rule, summary rows that add up, Plan refreshes ([6a0fc5f](https://github.com/pesaclarity/pesaclarity-app/commit/6a0fc5f32a34d98a67eee316f3e2ba49158a6bc8))
* **totals:** one spending rule, summary rows that add up, Plan refreshes ([edf725e](https://github.com/pesaclarity/pesaclarity-app/commit/edf725ecb1a278e60152c249b1a7568f9c541661))

## [0.5.8](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.7...v0.5.8) (2026-11-23)


### Features

* **accounts:** main line first, and a typed number for each line ([5e7de6f](https://github.com/pesaclarity/pesaclarity-app/commit/5e7de6f6fc8a4b7d9aa6abe86dfe07aaf95e63bc))
* **accounts:** manage many M-Pesa lines ([eda2fbb](https://github.com/pesaclarity/pesaclarity-app/commit/eda2fbb7b10cc9b3f031f5435d57c8bd7d8ef88d))


### Fixes

* **release-notes:** stop a note at the footer rule and generated-by lines ([2f6b3bf](https://github.com/pesaclarity/pesaclarity-app/commit/2f6b3bf9edda1703e4c8cdf5114ef4459955d8e3))
* SACCOs in What you own and owe; Plan leaves out family loan repayments ([bd1c50e](https://github.com/pesaclarity/pesaclarity-app/commit/bd1c50ef61efdf1279490ac8205f7634751a2c32))

## [0.5.7](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.6...v0.5.7) (2026-11-22)


### Features

* **accounts:** edit, hide or remove an account ([16ef2b3](https://github.com/pesaclarity/pesaclarity-app/commit/16ef2b3491e99778542541e796af6589220a5b89))
* **accounts:** SACCOs as one account with deposits, shares and loan ([c7de50f](https://github.com/pesaclarity/pesaclarity-app/commit/c7de50fcb63cbc6bbbfa49587b3ef49df145babc))
* **goals:** keep a savings goal aside from Safe to spend and On hand ([b93879d](https://github.com/pesaclarity/pesaclarity-app/commit/b93879df3e226b23e4c50fc6a6fc595929417655))
* **habits:** no-spend days, a plain streak and the Sunday check-in ([9be0bce](https://github.com/pesaclarity/pesaclarity-app/commit/9be0bce6adcac5d125d7a2c4080c4b53fc5a2442))
* keep a goal aside; no-spend days and the Sunday check-in ([fe9e828](https://github.com/pesaclarity/pesaclarity-app/commit/fe9e8281214015170e38c0ef81c9285ff5cd689b))
* paste M-Pesa messages on iPhone, and About you in setup ([59ee20b](https://github.com/pesaclarity/pesaclarity-app/commit/59ee20be079f7c6ebf8c74a482144125a576e5cb))
* paste M-Pesa messages on iPhone, and About you in setup ([ca62d29](https://github.com/pesaclarity/pesaclarity-app/commit/ca62d290bc9d72278db5d1fa9c600d58285680f2))
* **plan:** budget alerts and a bills calendar ([c5929aa](https://github.com/pesaclarity/pesaclarity-app/commit/c5929aa88c3b91c5337f4f27a451d7d85bd162d1))

## [0.5.6](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.5...v0.5.6) (2026-11-22)


### Features

* **accounts:** ask before adding the M-Pesa family (0026 item 5) ([e39a6cd](https://github.com/pesaclarity/pesaclarity-app/commit/e39a6cd7a1962d4614360938ab6ae760d0573e38))
* **accounts:** ask before adding the M-Pesa family (0026 item 5) ([f3332aa](https://github.com/pesaclarity/pesaclarity-app/commit/f3332aa694616770099284e475205f624ba691e3))
* **accounts:** the M-Pesa family of accounts (0026) ([b01473d](https://github.com/pesaclarity/pesaclarity-app/commit/b01473d2a0fefed149a53b765e9959352c215c18))
* **accounts:** the M-Pesa family of accounts (0026) ([8ac1cab](https://github.com/pesaclarity/pesaclarity-app/commit/8ac1cab4cb3abe5cbc4f1a4c6c34a42657473e4c))
* **fuliza:** track Fuliza only for people who use it ([cd53935](https://github.com/pesaclarity/pesaclarity-app/commit/cd539355cb30f1ab6b6c4c3eccabfd868c5b9f8d))
* **fuliza:** track Fuliza only for people who use it ([f41c0ed](https://github.com/pesaclarity/pesaclarity-app/commit/f41c0ed26af49b4dafe813a2feea546d2d0981cb))
* **goals:** show Lent and borrowed under the goals, above net worth ([57011ef](https://github.com/pesaclarity/pesaclarity-app/commit/57011ef81072903d0293c9ab95d14a531b041907))
* **journal:** everything reads the journal, and the replay month (0018 stages 4 and 5) ([56cf5c1](https://github.com/pesaclarity/pesaclarity-app/commit/56cf5c156c296095e059ad546d28d39c632f7bd1))
* **lending:** file a transaction as money lent or borrowed ([ef050c1](https://github.com/pesaclarity/pesaclarity-app/commit/ef050c149d008a08e37ff2c55e9602b0ffda2f47))
* **statements:** import KCB statements ([b29c265](https://github.com/pesaclarity/pesaclarity-app/commit/b29c26564cc417713addc180b8ae0606187ac57f))


### Fixes

* **fuliza:** read the switch apart from the ledger, and say it in the README ([98aab16](https://github.com/pesaclarity/pesaclarity-app/commit/98aab168b0496f0bac01f1f3fa2cec1bba33b266))
* **insights:** follow the ledger, so Insights fills once transactions come ([77cad4b](https://github.com/pesaclarity/pesaclarity-app/commit/77cad4bc4d03d9417b45122b9122164287df8ae6))
* **sms:** read every space's accounts on start and on return ([50a3322](https://github.com/pesaclarity/pesaclarity-app/commit/50a3322bc03716f33d1d6ed96f75f8a5c2251a48))

## [0.5.5](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.4...v0.5.5) (2026-11-22)


### Features

* **ledger:** one rule that stops double entries for every account (0030) ([73b5bf1](https://github.com/pesaclarity/pesaclarity-app/commit/73b5bf1c83ca22ce2eedd6b5024c40b3ba0045ed))
* **sms:** two M-Pesa lines on one phone ([e24eef8](https://github.com/pesaclarity/pesaclarity-app/commit/e24eef8bf730e21036a13b5f92ead87a1e55f1b2))
* **spaces:** money between spaces (decision 0027) ([c3085b4](https://github.com/pesaclarity/pesaclarity-app/commit/c3085b442a35769982a3146f24ebbc541734f6d1))
* **spaces:** put money in, pay yourself by bank, restore check and clear data question (0027) ([47e833e](https://github.com/pesaclarity/pesaclarity-app/commit/47e833e2cdfa8545d158b6a3b04ce3a5ac1af184))
* **spaces:** the rest of money between spaces (0027): put money in, pay by bank, restore check, clear data ([adf6e9e](https://github.com/pesaclarity/pesaclarity-app/commit/adf6e9e27bc1dffb5b367740a9c3d29435adbac5))


### Fixes

* **firefly:** send Held for another space, so a switch adds up there ([a8f1d56](https://github.com/pesaclarity/pesaclarity-app/commit/a8f1d5609a9eb8b58471c39c140d382ac1a3644a))
* **spaces:** every M-Pesa line for Put money in; a restore never fails on its check ([3d6aadc](https://github.com/pesaclarity/pesaclarity-app/commit/3d6aadccc25631b40a6ec093b06d71933dafb878))

## [0.5.4](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.3...v0.5.4) (2026-11-21)


### Features

* **firefly:** Firefly III screen, Profile row and sending on start ([a4b2965](https://github.com/pesaclarity/pesaclarity-app/commit/a4b2965a4f4f9ac3586fdcae3bf4fa24a2dde5d3))
* **firefly:** send a space's transactions to the person's own Firefly III ([acb68d7](https://github.com/pesaclarity/pesaclarity-app/commit/acb68d757b0f6bfcb407fcdd1d1c8bb58f72e4fd))
* **theme:** show the chosen filter pill and count chip as red text, with no fill ([abc2048](https://github.com/pesaclarity/pesaclarity-app/commit/abc204883082ab490af26e88909a048126047eda))


### Fixes

* **firefly:** read nothing more while sending is off ([27dece1](https://github.com/pesaclarity/pesaclarity-app/commit/27dece19bc0fd007b5a79d071f6bd1960bce1f49))
* **privacy:** policy 2.5, sending to your own Firefly III ([d923509](https://github.com/pesaclarity/pesaclarity-app/commit/d9235096a99196b786e677f6e130c11b18e20fc1))
* **spaces:** store each message in one space, and take out copies on update ([69f76d0](https://github.com/pesaclarity/pesaclarity-app/commit/69f76d05564a1e66be8af23b14e5925a9ad5f41d))

## [0.5.3](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.2...v0.5.3) (2026-11-21)


### Features

* **activity:** show own transfers across currencies as the mockups ([2f15c32](https://github.com/pesaclarity/pesaclarity-app/commit/2f15c3247786d90e5eb261f99ae60a09ebfdadfe))
* **app-status:** pin the production signing key ([dcf1847](https://github.com/pesaclarity/pesaclarity-app/commit/dcf1847d9c0e5893124b0a1b5a07e07cc5ba82c8))
* **categoriser:** suggest with the PyTorch categoriser on rayo, fine-tuned in Dart ([a34e8e7](https://github.com/pesaclarity/pesaclarity-app/commit/a34e8e78b4830e9e2b754ac5b0be980e6412e745))
* **categoriser:** the rules decide where they are certain, the model the rest ([414afa4](https://github.com/pesaclarity/pesaclarity-app/commit/414afa466649b1062b9ac772f438922abb4eb082))
* **categoriser:** well-known payees win over the model too ([c2b0778](https://github.com/pesaclarity/pesaclarity-app/commit/c2b0778f5b1231f6d6bc95daf88896a4af7695ac))
* **debts:** show when a loan's next instalment is due ([33366b9](https://github.com/pesaclarity/pesaclarity-app/commit/33366b9531c6f98d19db7e2dc12ee0021f317f6d))
* **goals:** save a goal in a savings app's goal ([8981805](https://github.com/pesaclarity/pesaclarity-app/commit/8981805cfe52c04dc72139b13a43fcc2cb53d173))
* **income:** leave savings accounts out of money arriving ([6b1ddbc](https://github.com/pesaclarity/pesaclarity-app/commit/6b1ddbc3e98faf09945ccc757b99fa8a189eced8))
* **journal:** clear Money in transit when own transfers pair, with fees ([3aaa161](https://github.com/pesaclarity/pesaclarity-app/commit/3aaa1614ca58b2967cb1096fd4dfd5bedb65454c))
* **ledger:** pair own transfers across currencies and post their exchange ([a3b3905](https://github.com/pesaclarity/pesaclarity-app/commit/a3b3905a7f4a3237aa49e82d994b21cc87532197))
* **ledger:** rule for own transfers across currencies ([d7a934e](https://github.com/pesaclarity/pesaclarity-app/commit/d7a934ef9664a7d913a0a5dd9afc53ddd413460e))
* **plan:** count money moved into savings as saved ([c31929b](https://github.com/pesaclarity/pesaclarity-app/commit/c31929b224a478da4e16a5697b43017359b49cc3))
* read KCB's messages into one transfer, debt repayment or payment each ([1941431](https://github.com/pesaclarity/pesaclarity-app/commit/1941431a0efb7943ee658cf96b9ff60b029c9959))
* **savings:** keep Chumz as a savings account fed from M-Pesa ([db82c46](https://github.com/pesaclarity/pesaclarity-app/commit/db82c466f55abe9a254188987850f5b5c7f84cf8))
* **savings:** know Chumz by the paybill its payments print ([4ce1962](https://github.com/pesaclarity/pesaclarity-app/commit/4ce1962423eab526d928c4c290a895bb4a3f3ea5))
* **savings:** store savings accounts, their goals and typed balances ([0449367](https://github.com/pesaclarity/pesaclarity-app/commit/0449367ff88589b8c7b5f7de3ed2e49faf016320))
* **savings:** work out a savings goal's interest from typed balances ([49a41dc](https://github.com/pesaclarity/pesaclarity-app/commit/49a41dc5dc8d2aa36c175739185a9b35d038a618))
* **security:** add a setting to allow screenshots and screen recording ([d759e6b](https://github.com/pesaclarity/pesaclarity-app/commit/d759e6b35c0e49bbbca1d038fc14611b2f6a7ed3))
* **sms:** drop known notices such as KCB's declined card payments ([dda39bb](https://github.com/pesaclarity/pesaclarity-app/commit/dda39bb5f70f8d56bbb7eb6d3ba96add41e91c4c))
* **spaces:** keep a savings account whole when records move or clear ([5f2d460](https://github.com/pesaclarity/pesaclarity-app/commit/5f2d460f227366218ff3572c54624d510c0ce48a))
* **theme:** show the selected side of a switch as red text, with no fill ([3e4f855](https://github.com/pesaclarity/pesaclarity-app/commit/3e4f855bcd53af51f4c0422dc633a4baed08e2fe))


### Fixes

* **a11y:** Ask's tap targets and previews; check Ask's screens again ([2a18cff](https://github.com/pesaclarity/pesaclarity-app/commit/2a18cffb76852d81a8d79b390559eef8a5019804))
* **a11y:** Conversations title and Ask's suggestions whole at large text ([419d05e](https://github.com/pesaclarity/pesaclarity-app/commit/419d05eaf8138d4751b21d1b92ac7e04328040e5))
* **a11y:** keep words whole at large text ([58fd1bf](https://github.com/pesaclarity/pesaclarity-app/commit/58fd1bfa7572af2eb1729e52312ef17643b9c4eb))
* **a11y:** move a row's end part under its title when the title only just fits ([74a418d](https://github.com/pesaclarity/pesaclarity-app/commit/74a418d7a47f8fc67da7d6a05d29ee7e2dad10b2))
* **backup:** restore a backup file only into its own space ([3bf25f3](https://github.com/pesaclarity/pesaclarity-app/commit/3bf25f368eccc169b8cf8796ca7def21db6e8c36))
* **ledger:** count money from KCB into M-Pesa once when both send a message ([9116248](https://github.com/pesaclarity/pesaclarity-app/commit/9116248b065e49a7f480d835dfb887cc86656bdb))
* **ledger:** offer own-transfer sides only in the same currency ([5360ac1](https://github.com/pesaclarity/pesaclarity-app/commit/5360ac165bd202c8d941a34ad21b1fb5d5e3e03d))
* **sms:** let go of only the iPhone messages a scan read ([723a180](https://github.com/pesaclarity/pesaclarity-app/commit/723a180d332fc835d6522319b81d6e0a73078d32))
* **sms:** read missed messages whenever the app returns to the front ([5b843b4](https://github.com/pesaclarity/pesaclarity-app/commit/5b843b4a7e1c71af91e98f3e9eb24cdf2f59648a))
* **sms:** read missed messages whenever the app returns to the front ([215547b](https://github.com/pesaclarity/pesaclarity-app/commit/215547b8cbab9021de72e6a5056ee75ffb8e44ec))
* **sms:** read missed messages whenever the app returns to the front ([#344](https://github.com/pesaclarity/pesaclarity-app/issues/344)) ([5b843b4](https://github.com/pesaclarity/pesaclarity-app/commit/5b843b4a7e1c71af91e98f3e9eb24cdf2f59648a))
* **sms:** read only the open space's accounts right after a switch ([82a72ec](https://github.com/pesaclarity/pesaclarity-app/commit/82a72ecfc99478a91b8e2677992a8c1496945ca8))
* **spaces:** accounts keep their opening balance after Clear data ([2fb2493](https://github.com/pesaclarity/pesaclarity-app/commit/2fb2493f8f8c92bfd45dce605ecb2c8c2488f844))
* **spaces:** keep a two-message payment gone after it is cleared or moved ([e5a6ead](https://github.com/pesaclarity/pesaclarity-app/commit/e5a6eadbb6e3449c4d2e9c7486a5599506fe3126))
* **spaces:** keep the list of spaces when Personal is restored ([a5756aa](https://github.com/pesaclarity/pesaclarity-app/commit/a5756aa64f39289419e56a7a39432010a7222e93))
* **spaces:** leave a moved payment's balance behind ([2d4de42](https://github.com/pesaclarity/pesaclarity-app/commit/2d4de422edbb32d29b73cffca92741e8b6596420))
* **spaces:** leave a payment's debt and goal behind when it moves ([94f63c1](https://github.com/pesaclarity/pesaclarity-app/commit/94f63c1945a1f4a5bdd996d90774d6b1a8b9bed3))
* **spaces:** read each account in one space only ([36793b0](https://github.com/pesaclarity/pesaclarity-app/commit/36793b0a23909e164adbec42fb88fce3057c6a86))
* **spaces:** show each space its own balances after a switch ([a17c894](https://github.com/pesaclarity/pesaclarity-app/commit/a17c894bd9c61a62ca38354c1d4ea560b729da9f))
* **spaces:** stop a deleted business's rules moving money ([4abbb9b](https://github.com/pesaclarity/pesaclarity-app/commit/4abbb9b8ecf12961d30944e9aff5c7209b6df4f4))
* **tool:** create the reader recording's rayo session as the app's rayo reads it ([f4c4b06](https://github.com/pesaclarity/pesaclarity-app/commit/f4c4b06b738d87adf1272b145143e18075c178cf))

## [0.5.2](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.1...v0.5.2) (2026-11-19)


### Features

* a pure, untinted palette in light and dark ([5ddd873](https://github.com/pesaclarity/pesaclarity-app/commit/5ddd873f452efa1404c7659a2505ca07f51fb5f3))
* a softer dark mode ([224b391](https://github.com/pesaclarity/pesaclarity-app/commit/224b3914b0f43f6e74163ffcd91a49a69422dbfe))
* ask before the F-Droid build's daily update check ([cb23d40](https://github.com/pesaclarity/pesaclarity-app/commit/cb23d400c110b866b6f63af048bc799366466bef))
* **ask:** ship the PyTorch Ask reader v4 (run 16) ([542aeec](https://github.com/pesaclarity/pesaclarity-app/commit/542aeec0d28c15b34840bdffeb0839277e4fe0b0))
* crash report sheet and the counting and crash report choices in Privacy ([cd9a4d8](https://github.com/pesaclarity/pesaclarity-app/commit/cd9a4d88233dec96dfa0f032289286d7a2f1d2a8))
* follow the iOS design guidelines ([#307](https://github.com/pesaclarity/pesaclarity-app/issues/307)) ([1afc31d](https://github.com/pesaclarity/pesaclarity-app/commit/1afc31db06167d309b12936ff8065ae23af1cdb3))
* keep crash reports for the next start and send them only as the person chose ([75a577c](https://github.com/pesaclarity/pesaclarity-app/commit/75a577c3183033c91ae8e07346764f5642db3861))
* **privacy:** policy 2.4, the monthly count and crash reports ([e8462a1](https://github.com/pesaclarity/pesaclarity-app/commit/e8462a19bf73e1fbe34e08231f0a51d62f587a9a))
* **privacy:** policy 2.4, the monthly count and crash reports ([9131280](https://github.com/pesaclarity/pesaclarity-app/commit/913128039812000b5d16831d21a48ff3c50b706d))
* **reader:** read messages with the PyTorch reader on rayo ([c2a71eb](https://github.com/pesaclarity/pesaclarity-app/commit/c2a71eb8b1b928aa808940bfd3f01e9cafa52174))
* send a monthly counting token with the update check ([6039ca3](https://github.com/pesaclarity/pesaclarity-app/commit/6039ca31e4a499f4a420aba7ed5e1c4d39fb2832))


### Fixes

* a neutral grey for the second chart colour in dark mode ([04b9180](https://github.com/pesaclarity/pesaclarity-app/commit/04b918088608c40441d43f9fab1db29edf58765d))
* **a11y:** darker small text on tinted cards ([914a023](https://github.com/pesaclarity/pesaclarity-app/commit/914a02307c8c242d055ffb59dc7af9d942faec04))
* **a11y:** draw every tab label at one size ([bcfab9a](https://github.com/pesaclarity/pesaclarity-app/commit/bcfab9ae54f613408619197e615527640f70b20e))
* **a11y:** follow the phone's reduce-motion setting ([b302d18](https://github.com/pesaclarity/pesaclarity-app/commit/b302d1812c0588a82455642868a810d88d5af57e))
* **a11y:** keep an amount's currency code and number on one line ([fa0d8e8](https://github.com/pesaclarity/pesaclarity-app/commit/fa0d8e81fa3f53dade8d676617356168fc48e47b))
* **a11y:** keep screens whole at larger text sizes ([a549498](https://github.com/pesaclarity/pesaclarity-app/commit/a549498936a4993640b161c4f49efdb25af7e019))
* **a11y:** keep Sell tiles in a row the same height ([61c7a7d](https://github.com/pesaclarity/pesaclarity-app/commit/61c7a7d62fdd3ab5096987a9f30ad2481e32895f))
* **a11y:** labels above fields so they stay whole at large text ([abd012b](https://github.com/pesaclarity/pesaclarity-app/commit/abd012b689d2ba960abc8c67bdb3a19bd120eca1))
* **a11y:** labels above fields, names on two lines, darker small text ([#303](https://github.com/pesaclarity/pesaclarity-app/issues/303)) ([9be4136](https://github.com/pesaclarity/pesaclarity-app/commit/9be41360b0a639ec465a0fd34f8ab3f12f26878b))
* **a11y:** labels above fields, two-line names, darker small print ([9be4136](https://github.com/pesaclarity/pesaclarity-app/commit/9be41360b0a639ec465a0fd34f8ab3f12f26878b))
* **a11y:** let names in Activity and Money wrap to two lines ([7267c1a](https://github.com/pesaclarity/pesaclarity-app/commit/7267c1aaaa1d50a3fbd47dc29fae06f18848b16e))
* **a11y:** make small tap targets at least 48 by 48 ([2b7b986](https://github.com/pesaclarity/pesaclarity-app/commit/2b7b986312b9486324206386a8c1c17b1bca26ae))
* **a11y:** read amounts, headers and messages well with screen readers ([f2f4055](https://github.com/pesaclarity/pesaclarity-app/commit/f2f4055d1f1675c156aa3730425a678215a3a99d))
* **a11y:** read the debt what-if slider as an amount, and hide its interest ([5cf3ecd](https://github.com/pesaclarity/pesaclarity-app/commit/5cf3ecd06d73d6d22e89c9ba5bee7ad69182cb5c))
* move to rayo with the security fixes and faster kernels ([883a9f8](https://github.com/pesaclarity/pesaclarity-app/commit/883a9f8e7a5db124e36e0e22261ded3b9d655b8c))
* never let the counting token hold up the update check ([71309eb](https://github.com/pesaclarity/pesaclarity-app/commit/71309eb1cf8417bde522ec3268eb8354f9c675ff))
* **policy:** privacy policy 2.3, the hashed sign-in email, app lock and site search ([7aae60f](https://github.com/pesaclarity/pesaclarity-app/commit/7aae60fb865fcabbf890ce78f161912d14517689))
* put a tab's buttons above its title on iPhone ([#309](https://github.com/pesaclarity/pesaclarity-app/issues/309)) ([df83225](https://github.com/pesaclarity/pesaclarity-app/commit/df83225e33e1307f1b94ecdfbf16240b1d859569))
* show the Plan income bar ([4fea862](https://github.com/pesaclarity/pesaclarity-app/commit/4fea862d8301c031ee86af6f2af16412802bcf65))
* tell Debt and Tax reserve apart on the Plan bar ([#301](https://github.com/pesaclarity/pesaclarity-app/issues/301)) ([54b2f3e](https://github.com/pesaclarity/pesaclarity-app/commit/54b2f3edf240955c65303f73467c80553eacc18f))
* tell the Plan bar's groups apart in dark ([#305](https://github.com/pesaclarity/pesaclarity-app/issues/305)) ([259a52b](https://github.com/pesaclarity/pesaclarity-app/commit/259a52b057227a23d063ae2cb7978cba9c6024bc))
* the iPhone launch screen uses the pure page colours ([8b90c3e](https://github.com/pesaclarity/pesaclarity-app/commit/8b90c3ee2a7e890c7c08051a11b723f5a5d3909e))


### Performance

* build Activity's rows as they scroll in ([d435141](https://github.com/pesaclarity/pesaclarity-app/commit/d435141cb57958196ec2c8c934c30efbebf08f3f))
* build the book account name map once ([07b6284](https://github.com/pesaclarity/pesaclarity-app/commit/07b6284edf7363d8d662a4d80c9a43aba1c6187f))
* decode the logo near the size of its tile ([4d9548e](https://github.com/pesaclarity/pesaclarity-app/commit/4d9548e58ea388cb0652585696ee15195841cf5d))
* index transactions by date ([92a2369](https://github.com/pesaclarity/pesaclarity-app/commit/92a23695decd1711c243f62a97505ac1c38aa440))
* read journal entries and postings column by column ([5ff4ed4](https://github.com/pesaclarity/pesaclarity-app/commit/5ff4ed416b7c6e1c8b4e497149ff89dba6bd34c4))
* read ledger entries column by column ([89f6811](https://github.com/pesaclarity/pesaclarity-app/commit/89f681138b62e357946e62c42bc5185794ecff01))
* read the space and the look at once before the first frame ([fc185ab](https://github.com/pesaclarity/pesaclarity-app/commit/fc185ab967eb8edba430a865acaf88a571049999))
* share one read of the whole ledger per change ([af0ba96](https://github.com/pesaclarity/pesaclarity-app/commit/af0ba965022df42eaf4c08f8b173b365250d6280))
* write a journal repost in one batch ([d84eccd](https://github.com/pesaclarity/pesaclarity-app/commit/d84eccdccab04c11c15716a03db9fb3a5cb10642))

## [0.5.1](https://github.com/pesaclarity/pesaclarity-app/compare/v0.5.0...v0.5.1) (2026-11-18)


### Documentation

* privacy policy 2.2: the website section now says the site keeps your light or dark theme choice in your browser; nothing about the app changed ([#281](https://github.com/pesaclarity/pesaclarity-app/issues/281))

## [0.5.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.4.0...v0.5.0) (2026-11-18)


### Features

* ask reader v3 on rayo a64d855 ([#276](https://github.com/pesaclarity/pesaclarity-app/issues/276)) ([c6d4e54](https://github.com/pesaclarity/pesaclarity-app/commit/c6d4e54dd424c40e001122589a6e0f64358930be))
* run the Ask models on rayo, and remove TFLite ([#275](https://github.com/pesaclarity/pesaclarity-app/issues/275)) ([cf82f84](https://github.com/pesaclarity/pesaclarity-app/commit/cf82f84748006d28dff32653be5be1f340e2131a))

## [0.4.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.3.0...v0.4.0) (2026-11-17)


### Features

* read messages again with newer readers ([#267](https://github.com/pesaclarity/pesaclarity-app/issues/267)) ([8061cb0](https://github.com/pesaclarity/pesaclarity-app/commit/8061cb01b97ac294ce3d9b8a6639da251e318196))
* run the Ask reader in pure Dart in every build ([#268](https://github.com/pesaclarity/pesaclarity-app/issues/268)) ([b3ff09c](https://github.com/pesaclarity/pesaclarity-app/commit/b3ff09c63cd55cb797057766fbe320e9b00819dd))
* show update notices from the server, signed and pinned ([#266](https://github.com/pesaclarity/pesaclarity-app/issues/266)) ([858b569](https://github.com/pesaclarity/pesaclarity-app/commit/858b569b2b4ab775236b62fd4107a0d6bf0f87b9))

## [0.3.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.2.0...v0.3.0) (2026-11-17)


### Features

* Ask reader that catches names and money in ([#259](https://github.com/pesaclarity/pesaclarity-app/issues/259)) ([d341889](https://github.com/pesaclarity/pesaclarity-app/commit/d3418899552b2fd63c9d86907bd8eb360e79a45b))
* Ask replies worded on the phone by the small writer ([#237](https://github.com/pesaclarity/pesaclarity-app/issues/237)) ([bec3092](https://github.com/pesaclarity/pesaclarity-app/commit/bec3092b619da413718d31fdc3774e33c79f8fa9))
* Ask, questions about your money answered on the phone ([#234](https://github.com/pesaclarity/pesaclarity-app/issues/234)) ([2ec9e43](https://github.com/pesaclarity/pesaclarity-app/commit/2ec9e4371709fe953a686fd3ae209a9a8f0c383f))
* refined light and dark theme, red lead cards kept ([#251](https://github.com/pesaclarity/pesaclarity-app/issues/251)) ([#231](https://github.com/pesaclarity/pesaclarity-app/issues/231)) ([071582f](https://github.com/pesaclarity/pesaclarity-app/commit/071582f4d599bb2cd2dc6e0764fc841ffe8d1a5e))
* give through CitaPay, with the amount in cents ([#235](https://github.com/pesaclarity/pesaclarity-app/issues/235)) ([6d24d62](https://github.com/pesaclarity/pesaclarity-app/commit/6d24d622743e2ce56a70c5b368b55aa9d168d211))
* Home shows how much is not yet sorted ([#248](https://github.com/pesaclarity/pesaclarity-app/issues/248)) ([20e05bc](https://github.com/pesaclarity/pesaclarity-app/commit/20e05bcad22e836599b14f61c698785dc4384b5a))


### Fixes

* amounts never split across lines in tiles ([#242](https://github.com/pesaclarity/pesaclarity-app/issues/242)) ([57fb638](https://github.com/pesaclarity/pesaclarity-app/commit/57fb63822172b3f79b1c9d9e44028d31093fb16d))
* Ask answers the question asked (payee counts, money in) ([#240](https://github.com/pesaclarity/pesaclarity-app/issues/240)) ([df2ee5a](https://github.com/pesaclarity/pesaclarity-app/commit/df2ee5af7f19010b2d0f16fcf7c3ee7242039cdd))
* Ask replies read plainly (below zero, no filler, empty months, unsorted, money in) ([#238](https://github.com/pesaclarity/pesaclarity-app/issues/238)) ([b7cc193](https://github.com/pesaclarity/pesaclarity-app/commit/b7cc193647df3bc6f7322330ebb5cfeb35e9a521))
* Health Index counts Fuliza charges from the journal, like Insights ([#230](https://github.com/pesaclarity/pesaclarity-app/issues/230)) ([86fcf9c](https://github.com/pesaclarity/pesaclarity-app/commit/86fcf9ca1ab367617b32349428df58169f08a8f8))
* one way into Debts from empty Goals ([#245](https://github.com/pesaclarity/pesaclarity-app/issues/245)) ([eae38e2](https://github.com/pesaclarity/pesaclarity-app/commit/eae38e24a4a9c2ce06493008f56084e319dd05a8))
* screen headers wrap instead of overflowing at large text ([#243](https://github.com/pesaclarity/pesaclarity-app/issues/243)) ([6f51568](https://github.com/pesaclarity/pesaclarity-app/commit/6f51568c5ede62707275cfaabdea00261f8d61dc))
* tiles two to a row before one, and two-way switches stack instead of breaking words ([#244](https://github.com/pesaclarity/pesaclarity-app/issues/244)) ([0ddc34c](https://github.com/pesaclarity/pesaclarity-app/commit/0ddc34c21eda71484c1a3ffeaafff85d7dca20a3))


### Performance

* read the journal once per change ([#239](https://github.com/pesaclarity/pesaclarity-app/issues/239)) ([0ffe840](https://github.com/pesaclarity/pesaclarity-app/commit/0ffe8404e62d2d8021fee9c8ee3b7ba71539a3d5))

## [0.2.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.1.0...v0.2.0) (2026-11-16)


### Features

* a business day that ends after midnight ([#195](https://github.com/pesaclarity/pesaclarity-app/issues/195)) ([17d4275](https://github.com/pesaclarity/pesaclarity-app/commit/17d4275a93f90c52db6bb496da27823b3001e86c))
* add automatic transaction categorisation and database schema migration ([f276b68](https://github.com/pesaclarity/pesaclarity-app/commit/f276b6818c6334079e47f58168e6b33895dfd029))
* add the terms ([#115](https://github.com/pesaclarity/pesaclarity-app/issues/115)) ([0817fe6](https://github.com/pesaclarity/pesaclarity-app/commit/0817fe6d83c2aca77e72c4274588fa0b48dbf211))
* App Attest for vault uploads on iPhone ([#98](https://github.com/pesaclarity/pesaclarity-app/issues/98)) ([d4e03dd](https://github.com/pesaclarity/pesaclarity-app/commit/d4e03dd35e3518883818a23ef8240ca85ab6af79))
* ask what money from mixed senders was for ([#138](https://github.com/pesaclarity/pesaclarity-app/issues/138)) ([9ff1fbc](https://github.com/pesaclarity/pesaclarity-app/commit/9ff1fbc3762b2015d5d01b0c569a9418afe11c6a))
* back up each space on its own ([#148](https://github.com/pesaclarity/pesaclarity-app/issues/148)) ([2c45774](https://github.com/pesaclarity/pesaclarity-app/commit/2c45774ce422a3ba2f790b80dbd48d287e60cde5))
* base currency, picked at setup and switchable, with public exchange rates ([#82](https://github.com/pesaclarity/pesaclarity-app/issues/82)) ([00a6457](https://github.com/pesaclarity/pesaclarity-app/commit/00a64571fba3d3cf64bea0184ee1204820e7f282))
* Bought, Got paid and Paid on a business's Today ([#163](https://github.com/pesaclarity/pesaclarity-app/issues/163)) ([fa0b43c](https://github.com/pesaclarity/pesaclarity-app/commit/fa0b43c7f05b1b0e91c4c1d032d03b1e6e18a616))
* business bar and the Money tab ([#161](https://github.com/pesaclarity/pesaclarity-app/issues/161)) ([1457725](https://github.com/pesaclarity/pesaclarity-app/commit/1457725571e7327566ebe8c5573d42fdf814b6e3))
* business follow-ups for reports, tax and documents ([#176](https://github.com/pesaclarity/pesaclarity-app/issues/176)) ([1c39305](https://github.com/pesaclarity/pesaclarity-app/commit/1c39305d42af9cad9f2f73c99150f0ab1d163660))
* business insights, full records and reports ([#169](https://github.com/pesaclarity/pesaclarity-app/issues/169)) ([f8ce9ef](https://github.com/pesaclarity/pesaclarity-app/commit/f8ce9efbc8bf2ce6fa1c5a0887c92b507cbac8ff))
* business or personal for each account ([#159](https://github.com/pesaclarity/pesaclarity-app/issues/159)) ([370041d](https://github.com/pesaclarity/pesaclarity-app/commit/370041d208f2f96dca42a5e063206d27836739a7))
* check unmatched messages with the message reader ([49921e0](https://github.com/pesaclarity/pesaclarity-app/commit/49921e05a3a275101e46897a51560d111b8cf429))
* check unmatched messages with the message reader ([#104](https://github.com/pesaclarity/pesaclarity-app/issues/104)) ([46d4158](https://github.com/pesaclarity/pesaclarity-app/commit/46d4158fdc23fc84c715f5be20a36957c3adfbe1))
* choose how far back messages are read ([#125](https://github.com/pesaclarity/pesaclarity-app/issues/125)) ([38db3f7](https://github.com/pesaclarity/pesaclarity-app/commit/38db3f7b519f982c477c064a65c4247d6fbcabe1))
* choose which space the app opens in ([#146](https://github.com/pesaclarity/pesaclarity-app/issues/146)) ([013216e](https://github.com/pesaclarity/pesaclarity-app/commit/013216ee7baaedab064f54e7de75b37134907eb5))
* clear a date range, choose the category when moving ([#213](https://github.com/pesaclarity/pesaclarity-app/issues/213)) ([cfe734a](https://github.com/pesaclarity/pesaclarity-app/commit/cfe734a952d5f28b193fb7ec4dbfa82cb1b4d25b))
* close the day with the drawer count ([#168](https://github.com/pesaclarity/pesaclarity-app/issues/168)) ([93340e2](https://github.com/pesaclarity/pesaclarity-app/commit/93340e2f10d6f649cadee12d84ecba19d9d63a87))
* credit the exchange rates provider ([#85](https://github.com/pesaclarity/pesaclarity-app/issues/85)) ([cfa4885](https://github.com/pesaclarity/pesaclarity-app/commit/cfa48859a1fb3d0fba526bda6c86e98d54986a12))
* documents attached to invoices ([#174](https://github.com/pesaclarity/pesaclarity-app/issues/174)) ([2bf22c8](https://github.com/pesaclarity/pesaclarity-app/commit/2bf22c88406f706710e229b3f1d0a01cd2d4e2c2))
* double-entry books for each space ([#157](https://github.com/pesaclarity/pesaclarity-app/issues/157)) ([8fec9b8](https://github.com/pesaclarity/pesaclarity-app/commit/8fec9b8c195837747008326a776b2262d1d66aed))
* double-entry journal, stage 1 ([#222](https://github.com/pesaclarity/pesaclarity-app/issues/222)) ([35af05c](https://github.com/pesaclarity/pesaclarity-app/commit/35af05cf72c91e5cbb74f72aa2a7873532b50a6c))
* double-entry journal, stage 2 ([#226](https://github.com/pesaclarity/pesaclarity-app/issues/226)) ([8532671](https://github.com/pesaclarity/pesaclarity-app/commit/8532671e0bcfdaacdc224d0ef057dcafce96f370))
* each amount in its own currency, accounts at the same bank, drop-down choices ([#191](https://github.com/pesaclarity/pesaclarity-app/issues/191)) ([a040814](https://github.com/pesaclarity/pesaclarity-app/commit/a040814f914b7fde90bde03a2d19e3e014534f9a))
* email a copy of the privacy policy without an email app ([#153](https://github.com/pesaclarity/pesaclarity-app/issues/153)) ([80d035b](https://github.com/pesaclarity/pesaclarity-app/commit/80d035bbb4e05602c80e47a4cd673215522d3787))
* fine-tune the categoriser on the phone ([#154](https://github.com/pesaclarity/pesaclarity-app/issues/154)) ([a46d605](https://github.com/pesaclarity/pesaclarity-app/commit/a46d60565e09c38f3ba6c7572221fd8c45c8819a))
* give Fuliza and snacks their own categories ([#87](https://github.com/pesaclarity/pesaclarity-app/issues/87)) ([0366397](https://github.com/pesaclarity/pesaclarity-app/commit/03663972e8ed996cbd371208856bb27d248f034d))
* hours logged by day and week ([#172](https://github.com/pesaclarity/pesaclarity-app/issues/172)) ([3a87bdf](https://github.com/pesaclarity/pesaclarity-app/commit/3a87bdfbd5868d58893019a7b2342b9e5b8f1d22))
* Insights findings and drill-down to transactions ([#124](https://github.com/pesaclarity/pesaclarity-app/issues/124)) ([f13e427](https://github.com/pesaclarity/pesaclarity-app/commit/f13e427a84b2a6e629b5e4a2756f9779538364e2))
* invoices from hours or items, with withholding tax ([#173](https://github.com/pesaclarity/pesaclarity-app/issues/173)) ([d0a17a0](https://github.com/pesaclarity/pesaclarity-app/commit/d0a17a092b79f9c888af6f35b269f4ba99c22c3a))
* iPhone app with Shortcuts capture and iOS look ([db0b714](https://github.com/pesaclarity/pesaclarity-app/commit/db0b714b930a811db081bd5ff385210eb3d2f8cb))
* iPhone app with Shortcuts capture and iOS look ([#95](https://github.com/pesaclarity/pesaclarity-app/issues/95)) ([d945995](https://github.com/pesaclarity/pesaclarity-app/commit/d945995c70ff638b1913dbe9384167fefb0ca957))
* iPhone setup offers a statement for past months ([#147](https://github.com/pesaclarity/pesaclarity-app/issues/147)) ([b156918](https://github.com/pesaclarity/pesaclarity-app/commit/b156918f75df0a01db964f47b7098998407c085b))
* iPhone uses the Android design ([#126](https://github.com/pesaclarity/pesaclarity-app/issues/126)) ([a4c20e0](https://github.com/pesaclarity/pesaclarity-app/commit/a4c20e01462622c277cbbc0ce52165806053ece8))
* kinds of space with their own categories and Home ([#143](https://github.com/pesaclarity/pesaclarity-app/issues/143)) ([f0c0f92](https://github.com/pesaclarity/pesaclarity-app/commit/f0c0f92ff56f089f2a6285d8920d8341926f07a8))
* let owners choose the style of reports, documents and fields ([#180](https://github.com/pesaclarity/pesaclarity-app/issues/180)) ([284b497](https://github.com/pesaclarity/pesaclarity-app/commit/284b49794842116093c03a44c6ece476bb734a07))
* make money last until the next money ([#139](https://github.com/pesaclarity/pesaclarity-app/issues/139)) ([83fe2f4](https://github.com/pesaclarity/pesaclarity-app/commit/83fe2f4859cdc3ee51b7dd607088cc148903eec5))
* manage spaces ([#211](https://github.com/pesaclarity/pesaclarity-app/issues/211)) ([a6dd22e](https://github.com/pesaclarity/pesaclarity-app/commit/a6dd22ed535ff558f114675684c74ef1362d9c32))
* move a transaction to another space ([#145](https://github.com/pesaclarity/pesaclarity-app/issues/145)) ([9941f08](https://github.com/pesaclarity/pesaclarity-app/commit/9941f08f41ff28743f86431b36aa53d854bb143b))
* offer Airtel Money in My accounts ([#116](https://github.com/pesaclarity/pesaclarity-app/issues/116)) ([4cacb2b](https://github.com/pesaclarity/pesaclarity-app/commit/4cacb2bc9b95c4e1a4625885f77cea695b7ada02))
* offer Loop in My accounts ([#112](https://github.com/pesaclarity/pesaclarity-app/issues/112)) ([3967756](https://github.com/pesaclarity/pesaclarity-app/commit/3967756e9b5227adb558858bf287c79716d7bdf0))
* one item sold several ways, bought in packs ([#196](https://github.com/pesaclarity/pesaclarity-app/issues/196)) ([fbd7163](https://github.com/pesaclarity/pesaclarity-app/commit/fbd7163e96bd76c478a807f7ee3226b875107aaf))
* open tabs, paid together at the end ([#197](https://github.com/pesaclarity/pesaclarity-app/issues/197)) ([d79a925](https://github.com/pesaclarity/pesaclarity-app/commit/d79a925c876a244c05ede18641f2a26dd45bfbf8))
* Pay yourself, and payments that don't match the sale ([#165](https://github.com/pesaclarity/pesaclarity-app/issues/165)) ([5b015c9](https://github.com/pesaclarity/pesaclarity-app/commit/5b015c96f68e1c493b1c1045170583f81ee79b98))
* People for a business, with statements ([#164](https://github.com/pesaclarity/pesaclarity-app/issues/164)) ([86e837e](https://github.com/pesaclarity/pesaclarity-app/commit/86e837ed5e2793ea3e90cded6c2fcdc29faf665f))
* plan until the next money for every kind of income ([#136](https://github.com/pesaclarity/pesaclarity-app/issues/136)) ([603f509](https://github.com/pesaclarity/pesaclarity-app/commit/603f50975e4b3734290c5a1c3d07230ec87df13b))
* print receipts, invoices, statements, reports and the day's summary ([#193](https://github.com/pesaclarity/pesaclarity-app/issues/193)) ([002100c](https://github.com/pesaclarity/pesaclarity-app/commit/002100c7fc332a63117982d55c67a32c3c495332))
* privacy policy 1.3 and App Attest on iPhone ([399b8aa](https://github.com/pesaclarity/pesaclarity-app/commit/399b8aafde432cf2938dd0bbc75478e703680997))
* promote dev to main (business day, units, tabs) ([ecc7981](https://github.com/pesaclarity/pesaclarity-app/commit/ecc79819d36a3d6ad6b1bec9174d064b7d4e3379))
* promote dev to main (many currencies, drop-down choices, faithful builds) ([d77ffad](https://github.com/pesaclarity/pesaclarity-app/commit/d77ffad265f25c7a254d6012c4eae6e9fd0faa8c))
* promote dev to main (one look across the app) ([cec3ddf](https://github.com/pesaclarity/pesaclarity-app/commit/cec3ddf50de518f75c992df92c06f1737d4514a3))
* promote dev to main (printing) ([b30b988](https://github.com/pesaclarity/pesaclarity-app/commit/b30b98816ea44cf44a11e3692bd52481c087901d))
* read Equity Bank alerts ([#110](https://github.com/pesaclarity/pesaclarity-app/issues/110)) ([a8e52c4](https://github.com/pesaclarity/pesaclarity-app/commit/a8e52c489f54bbd1c49295757a1b680aa0823477))
* read money messages from notifications ([#78](https://github.com/pesaclarity/pesaclarity-app/issues/78)) ([4bf87b6](https://github.com/pesaclarity/pesaclarity-app/commit/4bf87b63f5de4cf633bf00fe060ecded6088401c))
* receipts with document settings ([#171](https://github.com/pesaclarity/pesaclarity-app/issues/171)) ([1506358](https://github.com/pesaclarity/pesaclarity-app/commit/1506358bce3cddd388ea413e92b5ad2a427f327a))
* reminders with messages, country codes and contacts ([#167](https://github.com/pesaclarity/pesaclarity-app/issues/167)) ([7c4d2a7](https://github.com/pesaclarity/pesaclarity-app/commit/7c4d2a7c70dc302411f94cc87f1dd0b125ce6fd5))
* selector fields with most-used categories ([#93](https://github.com/pesaclarity/pesaclarity-app/issues/93)) ([3ccce98](https://github.com/pesaclarity/pesaclarity-app/commit/3ccce98ef7303f4e5bd1a4be6d32edc904723823))
* Sell and Pay for a business ([#162](https://github.com/pesaclarity/pesaclarity-app/issues/162)) ([72dab7c](https://github.com/pesaclarity/pesaclarity-app/commit/72dab7cc4bb0ed879ec5eed7538e059e242baa43))
* show the build version in Profile ([ef7ae4b](https://github.com/pesaclarity/pesaclarity-app/commit/ef7ae4b1ca3ea0a228d957d9536c080895208d98))
* show the build version in Profile ([0018d94](https://github.com/pesaclarity/pesaclarity-app/commit/0018d94947a27acfb7c6a5bbfed005165c0440bd))
* SideStore source for iPhone test builds ([#219](https://github.com/pesaclarity/pesaclarity-app/issues/219)) ([14ed0be](https://github.com/pesaclarity/pesaclarity-app/commit/14ed0be502d90fbb8a82c6fe120645a00af2b80a))
* spaces with their own encrypted data ([#141](https://github.com/pesaclarity/pesaclarity-app/issues/141)) ([e5daad0](https://github.com/pesaclarity/pesaclarity-app/commit/e5daad0923ae0c5bbfa3ded3ce1bd5cb76c24102))
* spending charts on Insights ([#80](https://github.com/pesaclarity/pesaclarity-app/issues/80)) ([415ba0a](https://github.com/pesaclarity/pesaclarity-app/commit/415ba0a9f0ac56151060ac799e6de6645400f4b5))
* stock for a business, with Sell tiles and counts ([#166](https://github.com/pesaclarity/pesaclarity-app/issues/166)) ([6e1c01a](https://github.com/pesaclarity/pesaclarity-app/commit/6e1c01a4f1252edcd63c30736db9fe867f14a43f))
* Support Pesa Clarity in the F-Droid build ([#209](https://github.com/pesaclarity/pesaclarity-app/issues/209)) ([c6187fa](https://github.com/pesaclarity/pesaclarity-app/commit/c6187fabb1af4865477f473dbe168b6b43c88537))
* support, allowance and gift income categories ([#137](https://github.com/pesaclarity/pesaclarity-app/issues/137)) ([b3a50b6](https://github.com/pesaclarity/pesaclarity-app/commit/b3a50b6337cf1443a117946aa8b043fd536d4f8b))
* tax estimates with the tax pack and withheld tax ([#170](https://github.com/pesaclarity/pesaclarity-app/issues/170)) ([a2e69fc](https://github.com/pesaclarity/pesaclarity-app/commit/a2e69fc4bd5053d78bcd5f0a696ec393f3403662))
* the approved look, red only where it counts ([#203](https://github.com/pesaclarity/pesaclarity-app/issues/203)) ([d8c16c5](https://github.com/pesaclarity/pesaclarity-app/commit/d8c16c5eb515e6ef0a91b203fe5a37101cf375ea))
* track subscriptions ([#81](https://github.com/pesaclarity/pesaclarity-app/issues/81)) ([c1efb35](https://github.com/pesaclarity/pesaclarity-app/commit/c1efb352213b8016e10e0acba3c775c14b9dc64f))
* unsigned iPhone build for sideloading ([#218](https://github.com/pesaclarity/pesaclarity-app/issues/218)) ([5a877c6](https://github.com/pesaclarity/pesaclarity-app/commit/5a877c67a88d307d954ad00eefc627ddd431ed0a))
* vault signs in with the account ([3570d44](https://github.com/pesaclarity/pesaclarity-app/commit/3570d44654082f0d5b220e07d3b0ccb29e0a3f82))
* vault signs in with the account ([#102](https://github.com/pesaclarity/pesaclarity-app/issues/102)) ([7625507](https://github.com/pesaclarity/pesaclarity-app/commit/76255079fa715e428c0107c98f13111efe90ae9e))
* week by week with a kibubu for business and gigs ([#140](https://github.com/pesaclarity/pesaclarity-app/issues/140)) ([369a4d8](https://github.com/pesaclarity/pesaclarity-app/commit/369a4d8067881e7de18e9ffd7c6e97528e3c867b))
* what a business sells, and start its records ([#160](https://github.com/pesaclarity/pesaclarity-app/issues/160)) ([ee36c98](https://github.com/pesaclarity/pesaclarity-app/commit/ee36c98ba08506a30b92a3ebac9b2facb39dcde7))


### Fixes

* balances that add up (Fuliza, own transfers, set the balance, cash) ([#220](https://github.com/pesaclarity/pesaclarity-app/issues/220)) ([2ff347a](https://github.com/pesaclarity/pesaclarity-app/commit/2ff347a2fc611639c64b37a57e5b18b3d11fb5c9))
* bring back the details that inform ([#207](https://github.com/pesaclarity/pesaclarity-app/issues/207)) ([9c6adb4](https://github.com/pesaclarity/pesaclarity-app/commit/9c6adb4735a9940c730b95a5ab5fdeb7f0a54985))
* clear Fuliza from M-Pesa balances and resolve balance gaps ([#221](https://github.com/pesaclarity/pesaclarity-app/issues/221)) ([62bda0b](https://github.com/pesaclarity/pesaclarity-app/commit/62bda0bff323c3ee7d8505ec8ca8d5e998209d31))
* long category names no longer split the account, such as M-Pesa ([#205](https://github.com/pesaclarity/pesaclarity-app/issues/205)) ([ba3656f](https://github.com/pesaclarity/pesaclarity-app/commit/ba3656f640be986574e785ee4021f42417211401))
* one way to hide amounts, one eye everywhere ([#201](https://github.com/pesaclarity/pesaclarity-app/issues/201)) ([20819f4](https://github.com/pesaclarity/pesaclarity-app/commit/20819f43d66252e1dca6771d4c1dde6cf94edcf4))
* point Xiaomi phones to Obtainium when SMS is blocked ([#217](https://github.com/pesaclarity/pesaclarity-app/issues/217)) ([2d956b3](https://github.com/pesaclarity/pesaclarity-app/commit/2d956b3360dc315d319962d7a8d74d40ed116f1f))
* promote dev to main (account names stay whole) ([ac9f764](https://github.com/pesaclarity/pesaclarity-app/commit/ac9f7640a2f1b43316345f1b7c95b063fa6bda8b))
* promote dev to main (safe to spend at most a usual day) ([f2d67b7](https://github.com/pesaclarity/pesaclarity-app/commit/f2d67b785178725896668d84c4681fcf1e9c23d0))
* safe to spend is at most a usual day, not everything on hand ([#199](https://github.com/pesaclarity/pesaclarity-app/issues/199)) ([fcdd5aa](https://github.com/pesaclarity/pesaclarity-app/commit/fcdd5aa21f116b06fb31b2e5c50b3c40b46cb49d))
* step-by-step help to allow messages, restricted settings included ([#151](https://github.com/pesaclarity/pesaclarity-app/issues/151)) ([4badd78](https://github.com/pesaclarity/pesaclarity-app/commit/4badd78ae8b93e6300431a134a3a29a8a9cf5453))
* use the user's timezone for dates as well as day starts ([12c47f9](https://github.com/pesaclarity/pesaclarity-app/commit/12c47f9e13d0682151fd3dfa59d0ba42a2305c33))
* wait for unlock before checking learning, so setup can continue ([#156](https://github.com/pesaclarity/pesaclarity-app/issues/156)) ([986a2cb](https://github.com/pesaclarity/pesaclarity-app/commit/986a2cb6f39397d60c8213f2cf8df6844a71de61))


### Performance

* optimize app launching and running on small devices ([37915e9](https://github.com/pesaclarity/pesaclarity-app/commit/37915e96b07c3e5e24035d2e3dd4c59fa48c50ae))


### Reverts

* read money messages from notifications ([#79](https://github.com/pesaclarity/pesaclarity-app/issues/79)) ([0319257](https://github.com/pesaclarity/pesaclarity-app/commit/03192572d107654fd03c2030f1bd04acb834260d))

## 0.1.0

The proof of concept before release notes were generated: SMS capture, Home, Activity, Plan, Goals, Debts, Insights, encrypted backups, sign-in, statement import and the light and dark themes.
