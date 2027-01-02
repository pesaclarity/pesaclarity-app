# Changelog

All notable changes to the app. Versions follow [semantic versioning](https://semver.org): until 1.0, a `feat` bumps the minor version and a `fix` the patch. Entries from 0.2.0 on are written by release-please from commit titles (pull request titles until pull requests into `dev` were rebase-merged).

## [0.10.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.9.0...v0.10.0) (2027-01-02)


### Features

* **accounts:** ask whether two lines' savings are two accounts (HX-20, D-31) ([e9d8392](https://github.com/pesaclarity/pesaclarity-app/commit/e9d8392062d247c280602f642b7b8cb978ce033d))
* **accounts:** one Pochi la Biashara per M-Pesa line (D-27) ([c622cb6](https://github.com/pesaclarity/pesaclarity-app/commit/c622cb6a7ec4e944df92adf717d3a15ad7d46c2e))
* **activity:** correct an imported row's type and category (screen 5, D-11) ([9c47911](https://github.com/pesaclarity/pesaclarity-app/commit/9c47911236dff6972b9d9ad5032c13e654fab485))
* **activity:** delete says what changes on each side first (screen 3, D-13) ([6910313](https://github.com/pesaclarity/pesaclarity-app/commit/691031361e59376229f310ddd37b4e6fb2d12494))
* **activity:** edit history and Undo; a type can be chosen (S4) ([2410ea9](https://github.com/pesaclarity/pesaclarity-app/commit/2410ea970cc61d58d70853527c9f5caaa59feab7))
* **activity:** Edit history lists every edit, undone ones too, and restores an earlier value as a new edit (L-10) ([8e2ccb8](https://github.com/pesaclarity/pesaclarity-app/commit/8e2ccb896870d8805b1f23b2547f96416dad88d1))
* **activity:** mark a posted message row not a transaction (screen 5, D-11, S6) ([b529847](https://github.com/pesaclarity/pesaclarity-app/commit/b52984775f59d1ab13435af6b64e49bde2623fea))
* **activity:** Recently deleted restores several, pairs as one, flags conflicts (screen 4, S4) ([3b8055f](https://github.com/pesaclarity/pesaclarity-app/commit/3b8055faeaa95eaabe6f25aed68482b5ac91a72a))
* **db:** schema 112, three additive columns for Phase 2 (D-15, D-17, D-19) ([e0117c3](https://github.com/pesaclarity/pesaclarity-app/commit/e0117c32e5d16e5fb41d302f02db1f9e31e060a5))
* **db:** schema 113, ownership, route source, rate history and measure (D-22) ([7c7c96a](https://github.com/pesaclarity/pesaclarity-app/commit/7c7c96a11314feb9008f5979ae78811963ec9753))
* **db:** schema v108, debts on an account and borrowing items (S2) ([3585d1a](https://github.com/pesaclarity/pesaclarity-app/commit/3585d1a95e2488b8104b5448c90d2aca5cbd46cb))
* **db:** v105 keeps the rate a person got exactly (FX-1, D-4) ([2ea12b6](https://github.com/pesaclarity/pesaclarity-app/commit/2ea12b6680c14e682b348cb4e5484b38e79b11a4))
* **db:** v109 bill_allocations, which bills a payment paid (S3) ([232fc9e](https://github.com/pesaclarity/pesaclarity-app/commit/232fc9e48dbdce4339d88adb418d1ddd91f4582b))
* **db:** v110 deletion lifecycle, full snapshot and purge to tombstone (S4) ([4e59bdd](https://github.com/pesaclarity/pesaclarity-app/commit/4e59bddce8d66b530d08eba4e36a09cb3322a4fd))
* **db:** v111 message rules and balance enquiries as evidence (S5, S6) ([55d76b6](https://github.com/pesaclarity/pesaclarity-app/commit/55d76b687141ae9b753c76083b07d11ce60dbffa))
* **db:** v114 records moves between spaces and owner placement (D-29) ([f1164cd](https://github.com/pesaclarity/pesaclarity-app/commit/f1164cdf097fb869fcf4939355d4f702cebf6626))
* **debts:** ask "Is this one of your debts?" (NW-1, mockup 7) ([c4d3354](https://github.com/pesaclarity/pesaclarity-app/commit/c4d33544fe404e03df61bb56f1843ddf3befe6d0))
* **debts:** Fuliza screen with each repayment split by the records ([8419f0f](https://github.com/pesaclarity/pesaclarity-app/commit/8419f0f84280530217592b9c1da56bfa6e853222))
* financial integrity, hardening and schema 116 ([726f137](https://github.com/pesaclarity/pesaclarity-app/commit/726f1379e4687dd762f78fa750729c017d1471cd))
* **insights:** What you owe on the Health card, beside the score and not in it (L-5) ([ed2cb33](https://github.com/pesaclarity/pesaclarity-app/commit/ed2cb33ec0eb70a2730e5f427b0f779321fb1262))
* Phase 2, schema 112, Same payment with no rate, edit history ([7c1e2c4](https://github.com/pesaclarity/pesaclarity-app/commit/7c1e2c4a0f6f891eb84b4c9cb7594a5a12020108))
* Phase 3 reconciliation and account routing ([7911ae2](https://github.com/pesaclarity/pesaclarity-app/commit/7911ae21dcf9c6fb6c6fe15c1f27e319caed084a))
* **plan:** Which bills? places a payment on its bills (screen 6) ([2612a4d](https://github.com/pesaclarity/pesaclarity-app/commit/2612a4dd32e8253e6e3d495a3d81fa7ea4f08ede))
* **reader:** message patterns with any amount, date, time or code (S5) ([06702c3](https://github.com/pesaclarity/pesaclarity-app/commit/06702c3fe0c1c95019e634be518324e93e718af9))
* **review:** message rules can be kept to one M-Pesa line (L-8, D-17) ([7937fc7](https://github.com/pesaclarity/pesaclarity-app/commit/7937fc7a80d2f294957c5b64c84ffa1aa394ae95))
* **review:** Not money sheet and message rules (screens 1-2, S5, S6, D-14) ([11d2a21](https://github.com/pesaclarity/pesaclarity-app/commit/11d2a21b9b3be99a949f081d2b8473bbbb90a270))
* **review:** refuse message rules with no fixed words or many senders (HX-55) ([95226f7](https://github.com/pesaclarity/pesaclarity-app/commit/95226f7f0ce59415ee164dec8e2f3a94900ce208))
* **review:** Same payment? for a card payment with no rate and its debit (L-9) ([3d0257c](https://github.com/pesaclarity/pesaclarity-app/commit/3d0257c92ea9bec8f0fc30e3593e9774a7210c6e))
* **savings:** add a rate from the day it started ([db46ddc](https://github.com/pesaclarity/pesaclarity-app/commit/db46ddcb8d37ec0e7362680f93a06d3b4d1bd9b6))
* **savings:** Earnings and Rate history on a savings account ([20587af](https://github.com/pesaclarity/pesaclarity-app/commit/20587afeaa1bf1a38ce922a75d775668d986f548))
* **savings:** estimate earnings at the rate in force each day (R-10, D-25) ([3017b93](https://github.com/pesaclarity/pesaclarity-app/commit/3017b936beb32071a4459ec89c94d6199fd8b6f6))
* **savings:** keep each rate set in its history ([8fe5e09](https://github.com/pesaclarity/pesaclarity-app/commit/8fe5e09ced88f3b4a79e868a5cfd819565b24c6a))
* **savings:** one M-Shwari and Ziidi account per M-Pesa line (HX-20, D-31) ([819e448](https://github.com/pesaclarity/pesaclarity-app/commit/819e4488a8d711d3fadbad194de4e23b5654ab26))
* **sms:** keep a balance an enquiry shows as a dated check, with no transaction ([aad49d5](https://github.com/pesaclarity/pesaclarity-app/commit/aad49d5b9563e99624414f855fa4b853b01e6376))
* **spaces:** Account ownership shows an owner change not confirmed ([7513c6b](https://github.com/pesaclarity/pesaclarity-app/commit/7513c6b4e70941920ee9965406519fa00b1a4ddf))
* **spaces:** list, preview, change and undo who owns each account ([c19b6ee](https://github.com/pesaclarity/pesaclarity-app/commit/c19b6ee3b8dc034efb4fbbb20b5eac6b3d8bd9aa))
* **spaces:** mark a payment whose account has no space yet as Owner not confirmed ([d3ce0cc](https://github.com/pesaclarity/pesaclarity-app/commit/d3ce0cccb08d96140d6566287946974f3bfe3d83))
* **spaces:** money between Personal and a business from proven own transfers ([0da30b1](https://github.com/pesaclarity/pesaclarity-app/commit/0da30b1e195a95b53ffb749f6a98390b6b10f8c3))
* **spaces:** Move preview says what stays and how payments arrive ([2a8c606](https://github.com/pesaclarity/pesaclarity-app/commit/2a8c6067b2a62c4dcd5fc9c0377452b395dadc55))
* **spaces:** move whole transfers within one business, preview them as what they become, and keep routing answers ([73d7d94](https://github.com/pesaclarity/pesaclarity-app/commit/73d7d946e4fe19b21e6734149ed168bf110415b4))
* **spaces:** record who owns each account (D-22, D-24) ([c436ab4](https://github.com/pesaclarity/pesaclarity-app/commit/c436ab407834b519a5655336982028e6856a244a))
* **spaces:** route money by who owns each account (R-14, R-16, D-24, D-28) ([a6d9521](https://github.com/pesaclarity/pesaclarity-app/commit/a6d9521c1fda56d0ce52619e2af57af906a5b04e))
* **spaces:** say why each moved payment is where it is (D-22) ([934ab08](https://github.com/pesaclarity/pesaclarity-app/commit/934ab08953d84f8fbafdee78d60e3374ee546f32))
* **spaces:** Space accounts, the Space sheet, Move preview and new accounts ([46c74de](https://github.com/pesaclarity/pesaclarity-app/commit/46c74deb21b4358fe571f9a616fe273bfe3d4b24))
* **wrapped:** count supplier payments and tax in business cash out (HX-61) ([e3efa6e](https://github.com/pesaclarity/pesaclarity-app/commit/e3efa6e4fdddd2e4a175d013eab06445bb114fa1))
* **wrapped:** name the Personal card Income and spending balance (HX-60) ([7da4843](https://github.com/pesaclarity/pesaclarity-app/commit/7da48436a95d08f0fe90b7019b8445a1312302c3))


### Fixes

* **activity:** a reimbursable expense holds its payment from delete (D-16) ([03dfe5a](https://github.com/pesaclarity/pesaclarity-app/commit/03dfe5a6dd84618181d7f134c8c3b933ea49c597))
* **activity:** keep both sides as the default delete, offer one side only (HX-41) ([d5649b4](https://github.com/pesaclarity/pesaclarity-app/commit/d5649b47988b9bacf14ffd84b34b9cf57d33859f))
* **activity:** the linked delete sheet says what happens to a loan (L-3) ([d2be8a7](https://github.com/pesaclarity/pesaclarity-app/commit/d2be8a75ad11419f1fb2bbc884c5d0bd9b026cac))
* approved naming and schema v116, rates and ledger answers in their tables alone ([d53e6cc](https://github.com/pesaclarity/pesaclarity-app/commit/d53e6cca6b6e57a51c6a2dc647e3af2d6de2ec65))
* **ask:** listen to Debts while "How much do I owe?" reads it ([5920ea9](https://github.com/pesaclarity/pesaclarity-app/commit/5920ea9a0abe0ecc11ea3396fa7ab1b447b94175))
* **balances:** a kept balance enquiry is checked like any balance (L-4, D-19) ([cc2c432](https://github.com/pesaclarity/pesaclarity-app/commit/cc2c43241e7a5aef6f700c381103a00d496dab36))
* **balances:** a part of On hand that cannot be read leaves it not known (SB-11) ([8084e94](https://github.com/pesaclarity/pesaclarity-app/commit/8084e946321152be4db77f0fe3675abbfc3303f9))
* **balances:** ask about Fuliza at once after a Fuliza message nobody read ([b0bcb69](https://github.com/pesaclarity/pesaclarity-app/commit/b0bcb69c89311e56d17ce9412c3e19e952aac957))
* **balances:** name accounts with no rate left out of the total ([c21c649](https://github.com/pesaclarity/pesaclarity-app/commit/c21c6496ba71ebd3f4e02ffc1513bdcf3d3ad172))
* **balances:** read only balance rows as kept balances ([2cf1c3b](https://github.com/pesaclarity/pesaclarity-app/commit/2cf1c3bfdd83713832974f6579b43e8f5c220348))
* **books:** a one-off ticked paid counts outside the app in Insights, Home and the books (SB-16, D-20) ([f82af3b](https://github.com/pesaclarity/pesaclarity-app/commit/f82af3b6d1ce0c36e72e95b521b329d7143803bb))
* **books:** keep a consulting line's functional value exactly ([2d763ad](https://github.com/pesaclarity/pesaclarity-app/commit/2d763adc26ebcc58864a1d235a21c2b3249e6db4))
* **books:** spread conversion rounding by largest remainder ([48ed7cb](https://github.com/pesaclarity/pesaclarity-app/commit/48ed7cb0b4c33370cfce85648a96183094ce523d))
* **ci:** one contrast report file per test process ([f704360](https://github.com/pesaclarity/pesaclarity-app/commit/f7043607dd2252e4b896011fb2ef5774dd4918a6))
* **ci:** one contrast report file per test process ([6adadc2](https://github.com/pesaclarity/pesaclarity-app/commit/6adadc203648d24d76cfe5f2430877a88c36299f))
* **consulting:** Record payment and Invoice package stack when they would not fit ([10d8cb4](https://github.com/pesaclarity/pesaclarity-app/commit/10d8cb448b51882afeba7a1a07ac8227e01a5338))
* **currency:** convert at the exact rate a person got (FX-1, C7) ([fb34a93](https://github.com/pesaclarity/pesaclarity-app/commit/fb34a93685e7b96ea7b55edaefb1c5f98d3577e0))
* **currency:** convert at the rates as kept, exactly ([03fe762](https://github.com/pesaclarity/pesaclarity-app/commit/03fe76294d2058e9657270beaaa314096bd15fc1))
* **data:** schema v115, kept aside and carried arrears in their tables alone ([96b1052](https://github.com/pesaclarity/pesaclarity-app/commit/96b1052e0d08ad706f2111e21b4dfcb0916cc31b))
* **data:** schema v115, kept aside and carried arrears in their tables alone (HX-40) ([38c0810](https://github.com/pesaclarity/pesaclarity-app/commit/38c0810c99ee9c4c124e8591a4977e2420f9b8b2))
* **data:** schema v116, rates and ledger answers in their tables alone ([8c1a9b1](https://github.com/pesaclarity/pesaclarity-app/commit/8c1a9b1650742019d6e581cc2ed31302a5aa8d40))
* **db:** add the v105 and v106 columns before earlier steps run ([393d3e8](https://github.com/pesaclarity/pesaclarity-app/commit/393d3e85aed767b6654ac147d667c08e050eebd5))
* **db:** add the version 113 columns before earlier steps read them ([83cd1c1](https://github.com/pesaclarity/pesaclarity-app/commit/83cd1c1eb75931f8227d363e075600a4432985bf))
* **db:** money views follow space_moves (D-29) ([0781eea](https://github.com/pesaclarity/pesaclarity-app/commit/0781eea95c0515e97094fb5e26638208d071ebcb))
* **debts:** a payment's interest reads as a financial cost, or "Interest not given" (HX-35) ([0cbf896](https://github.com/pesaclarity/pesaclarity-app/commit/0cbf89682e2eb6c0c607f5a83e2101593245a3be))
* **debts:** count Fuliza and overdraft debts once, through their account (NW-2, NW-3) ([11871ac](https://github.com/pesaclarity/pesaclarity-app/commit/11871ac68b302bedd3d6a4e650b03e1ac9451d33))
* **debts:** one "What you owe" for Debts, Goals and Ask (NW-4) ([47529ac](https://github.com/pesaclarity/pesaclarity-app/commit/47529ac383472e3dd6f77a389e94ea4d390aac45))
* **debts:** show Fuliza owed on each M-Pesa line (FZ-3) ([eb4fa1e](https://github.com/pesaclarity/pesaclarity-app/commit/eb4fa1ea2469e0174065488e7136958b41660d1f))
* financial integrity, terminology and release hardening ([9da1eca](https://github.com/pesaclarity/pesaclarity-app/commit/9da1ecad0f7f9e7399dede5165e3f35535011b85))
* **fuliza:** a balance typed above zero never clears Fuliza (FZ-2) ([2616819](https://github.com/pesaclarity/pesaclarity-app/commit/2616819b291930ee124c0b7993d9b39b98df62b8))
* **fuliza:** a repayment of debt older than the records counts as repaid (HX-63, D-33) ([5db33aa](https://github.com/pesaclarity/pesaclarity-app/commit/5db33aa4ec655daef2efb09861364340634d1741))
* **fuliza:** ask "Still owed?" for each M-Pesa line (FZ-1, FZ-2) ([082c199](https://github.com/pesaclarity/pesaclarity-app/commit/082c1991f411f57502557018ff2278ddd497984d))
* **health:** the score says records in another currency, rate or not ([8a24ead](https://github.com/pesaclarity/pesaclarity-app/commit/8a24ead537d687bea8c63b92d5909dc872e853ec))
* **home:** no goal dip or make-it-last figure from a partial On hand (HX-30) ([888b0a8](https://github.com/pesaclarity/pesaclarity-app/commit/888b0a8e2c410caeb51a260fbb77dc7bde549258))
* **home:** read Business Home's month from the books (HX-38, HX-39) ([a75642f](https://github.com/pesaclarity/pesaclarity-app/commit/a75642f8750a6680264c22903dfd73f16139111c))
* **home:** withhold Safe to spend while On hand leaves an account out (HX-30) ([8eb6cdd](https://github.com/pesaclarity/pesaclarity-app/commit/8eb6cdd69b59c4efae691e184e740d1f794d7ff1))
* **income:** hold a chosen daily amount to what the money allows (SB-10) ([9873c32](https://github.com/pesaclarity/pesaclarity-app/commit/9873c32caaaca07f84c1a677e9f8591d12a128b3))
* **income:** keep a bill set aside while its mark waits on a tracked account ([67727ec](https://github.com/pesaclarity/pesaclarity-app/commit/67727ec559ffe7a9e49df8269a2a636189860fb0))
* **income:** set aside debt instalments no bill repays ([04d256a](https://github.com/pesaclarity/pesaclarity-app/commit/04d256ae08ba0c538eaa09e65101336074f3475b))
* **income:** set aside undated one-offs and arrears now ([bd218e5](https://github.com/pesaclarity/pesaclarity-app/commit/bd218e5d22a2c9550fd1282e08ffffcaeb2ad615))
* **insights:** convert savings in Financial health and say what is left out (HX-31) ([2a2c20b](https://github.com/pesaclarity/pesaclarity-app/commit/2a2c20b4052e0bae108d51f640fc084029233ebe))
* **insights:** the owed card puts its amount under the title at large text ([6801fd5](https://github.com/pesaclarity/pesaclarity-app/commit/6801fd56d611305da3b0356eac2ad2447c36707e))
* **invoices:** keep a rate typed the other way round exactly (FX-7) ([1e87822](https://github.com/pesaclarity/pesaclarity-app/commit/1e87822465269075b35973f839f2838f0a053538))
* **invoices:** reference rate from exact ratios ([bd3eb78](https://github.com/pesaclarity/pesaclarity-app/commit/bd3eb78431fd9e34bea22553106de0e843083b2d))
* **ledger:** a charge given back reduces fees, not spending (HX-36) ([8592482](https://github.com/pesaclarity/pesaclarity-app/commit/85924826ced5b36bf384370408a40c20f0b83417))
* **ledger:** count Fuliza owed from before the records as repaid, and split each repayment ([14addc6](https://github.com/pesaclarity/pesaclarity-app/commit/14addc639d31fa9250afc4e6e8bf3837fda0cbfe))
* **ledger:** loan interest is a financial cost, never spending (HX-35) ([ce60295](https://github.com/pesaclarity/pesaclarity-app/commit/ce6029524afba4e397a2bd44733c2ac0262999b5))
* **ledger:** money out under an income category reduces income (HX-37) ([3c89503](https://github.com/pesaclarity/pesaclarity-app/commit/3c895032658389b97036869d5d51c8032d4956f3))
* **ledger:** pair a Fuliza repayment read before the money in it came from ([244f30d](https://github.com/pesaclarity/pesaclarity-app/commit/244f30de5ed5865d49a9a014231ead2518100762))
* **ledger:** stand-in interest, Health and spending by category follow HX-35 ([ca90439](https://github.com/pesaclarity/pesaclarity-app/commit/ca90439e149f0118e12adb52f8675a49259367b9))
* **messages:** a rule's sender check looks only at its own institution (HX-55) ([6162074](https://github.com/pesaclarity/pesaclarity-app/commit/6162074d738bcf046f88200b7ae1113b0e0e85bd))
* **net-worth:** add debts up, never the larger of two totals (NW-1) ([b8c650e](https://github.com/pesaclarity/pesaclarity-app/commit/b8c650e838c0747128a4a12ac0507626b1d2f27e))
* Phase 1 financial correctness and transaction management ([d3310c3](https://github.com/pesaclarity/pesaclarity-app/commit/d3310c3b9b0a2a8a3a4525f964601adf3533def0))
* **plan:** a bill is paid by what is placed on it (SB-6b, SB-6c, SB-9) ([1b03512](https://github.com/pesaclarity/pesaclarity-app/commit/1b03512cfca996e029ae5f5f5c0379a544f552c0))
* **plan:** a one-off ticked paid counts its unpaid rest as spending (SB-16, D-15, D-20) ([858785c](https://github.com/pesaclarity/pesaclarity-app/commit/858785cf48f6b6a6a7ca1e680aceb34328a77260))
* **savings:** keep a rate's interest kind and stop estimating interest twice (HX-42) ([08dce1c](https://github.com/pesaclarity/pesaclarity-app/commit/08dce1c32bdf66a83694373d77248529c330fbab))
* **savings:** the estimate stops compounding once real interest lands (HX-42) ([45254ab](https://github.com/pesaclarity/pesaclarity-app/commit/45254abc3e172ec4bc1cd9201ed5edb87bbf422d))
* **sms:** payments read into a business follow their account's owner (HX-4) ([e0b3596](https://github.com/pesaclarity/pesaclarity-app/commit/e0b35963e868a6ec31a07385a179605af511fdf8))
* **spaces:** a paired payment brought back from a business leaves its other half on its own ([8ac5234](https://github.com/pesaclarity/pesaclarity-app/commit/8ac52344fadca6a35af45ccb83024be058c324b5))
* **spaces:** a payment following its account's owner to Personal is not "This was for me" (HX-4) ([2ea039b](https://github.com/pesaclarity/pesaclarity-app/commit/2ea039bad47f4743c6dad0d8f0a5d45b9dd5ba55))
* **spaces:** a space's In, out and profit say what other currencies they leave out (HX-32) ([e2f5db8](https://github.com/pesaclarity/pesaclarity-app/commit/e2f5db8089a78e581adbf33036b33517a9870ab3))
* **spaces:** a typed balance stays on its open item when the row moves (HX-8) ([80b3a61](https://github.com/pesaclarity/pesaclarity-app/commit/80b3a61c50fdb268d3768d17761375555ca274b2))
* **spaces:** an owner change moves payments from the space that keeps the account (HX-4) ([175fda3](https://github.com/pesaclarity/pesaclarity-app/commit/175fda338039e82cd88eea537c2f17beb5cc3fc7))
* **spaces:** an owner change stays not confirmed until its payments move (HX-3) ([06f60d3](https://github.com/pesaclarity/pesaclarity-app/commit/06f60d366fd2399d8ff1044362e3d869ecd9bfb0))
* **spaces:** clearing a date range keeps its transactions in Recently deleted ([3c0d9e7](https://github.com/pesaclarity/pesaclarity-app/commit/3c0d9e780f72064b2710405fce65436d6b79f03d))
* **spaces:** convert a space's balance and say when it could not be read (HX-32) ([adabbfe](https://github.com/pesaclarity/pesaclarity-app/commit/adabbfeb8aab06d2df4f1e67bedf664eaaca89da))
* **spaces:** journaled moves between spaces, finished after a stop ([003a46e](https://github.com/pesaclarity/pesaclarity-app/commit/003a46e007ef03c7af1d57ef2bd78b2a10ae035b))
* **spaces:** money between own spaces survives a stop part way (HX-11) ([ce126fd](https://github.com/pesaclarity/pesaclarity-app/commit/ce126fd4288c11f420431891211822f65cfe1416))
* **spaces:** open every space for the new-account question only when one waits ([65552d2](https://github.com/pesaclarity/pesaclarity-app/commit/65552d2af5d851ec8b20b73f52d13bede72def26))
* **spaces:** Shared or no space keeps a business's account payments there (D-35) ([ce8eebd](https://github.com/pesaclarity/pesaclarity-app/commit/ce8eebdb86bd01ceb7aa9e6c9146f0ec080666d1))
* **tax:** count income at its statutory rate ([cd410d1](https://github.com/pesaclarity/pesaclarity-app/commit/cd410d16fb9248fd75792bb7b3bf4602a758c1db))
* **ui:** approved naming for Create buttons, business expense and invoice appearance ([47e8326](https://github.com/pesaclarity/pesaclarity-app/commit/47e83265be546f6775ca660f7fe06ef54d71cdff))
* **wrapped:** compare years only when both cover the same dates (HX-62) ([b4c399a](https://github.com/pesaclarity/pesaclarity-app/commit/b4c399a41c52bdb57d376bf389eb3facc8a8e311))
* **wrapped:** count suppliers paid from the owner's account as cash out (HX-61) ([d3755c0](https://github.com/pesaclarity/pesaclarity-app/commit/d3755c0ec3b9274c7f1df0e30cc6e619844a8d08))
* **wrapped:** derive Your year from the shared ledger ([b4bb46d](https://github.com/pesaclarity/pesaclarity-app/commit/b4bb46d2377ef5a9dc0d427babf4ca5061b17eef))
* **wrapped:** derive Your year from the shared ledger ([3140d32](https://github.com/pesaclarity/pesaclarity-app/commit/3140d32600f1ba7bb60bba8d4f3b10ee3010f77d))
* **wrapped:** keep wrong quiz answers readable ([86c1274](https://github.com/pesaclarity/pesaclarity-app/commit/86c12743a9bfafb48249b7fcad004fdb9aa9ff7f))
* **wrapped:** the income and spending balance is money in less spending (HX-60) ([2373f4d](https://github.com/pesaclarity/pesaclarity-app/commit/2373f4d3f790cf29a305edcf966a71457d44c082))


### Performance

* **currency:** remember exact rates; 64-bit path for small amounts ([b781bf7](https://github.com/pesaclarity/pesaclarity-app/commit/b781bf7d739caa7bca40ded8d2bc2fb9083b0673))

## [0.9.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.8.2...v0.9.0) (2026-12-27)


### Features

* **balances:** answer "I owe a different amount" to "Still owed?" (FZ-1) ([da143cb](https://github.com/pesaclarity/pesaclarity-app/commit/da143cbdd1fe9e46983c22dcceb3f249e97d3972))
* **balances:** ask whether Fuliza is still owed after three quiet months (FZ-1) ([e0cc6ca](https://github.com/pesaclarity/pesaclarity-app/commit/e0cc6ca16fbad54f774a9ea2b4bd176c97755c0a))
* **balances:** show an account's open items and accept the statement (SS-1) ([5402a2c](https://github.com/pesaclarity/pesaclarity-app/commit/5402a2ceb2722cb4efac0a05cc4a29833dda8d4a))
* **db:** let Fuliza owed have an open item (v104) ([e0d7065](https://github.com/pesaclarity/pesaclarity-app/commit/e0d7065bb2c3c9fa5930115fc6233018a65f5b81))
* **home:** list the three questions in Things to sort ([af0fb72](https://github.com/pesaclarity/pesaclarity-app/commit/af0fb723cb52ffe55f25d75028c8efed3acbc273))
* **plan:** ask "Same payment?" before a guess pays a bill (SB-6) ([ed25be2](https://github.com/pesaclarity/pesaclarity-app/commit/ed25be270ec1d66a186d8dc70b1144458220279f))
* stability release batch 1 ([d58cd11](https://github.com/pesaclarity/pesaclarity-app/commit/d58cd116b669ce6a3498ac72baaa3a321fdaf8bd))


### Fixes

* **backup:** a restore upgrades the backup before it replaces anything (DS-1) ([7092796](https://github.com/pesaclarity/pesaclarity-app/commit/709279624147dc3c2481fc8f5fed50141f69b020))
* **balances:** cash nobody has counted is not safe to spend (SB-5) ([56bdbfb](https://github.com/pesaclarity/pesaclarity-app/commit/56bdbfb9632504436e20e49e219819310856bb4f))
* **balances:** Fuliza owed always comes off On hand and Safe to spend (D-3) ([32f9a7e](https://github.com/pesaclarity/pesaclarity-app/commit/32f9a7efe796a72f3566fc4bc795cbbfbfdae030))
* **fuliza:** what is owed keeps counting after the messages stop (FZ-1) ([d71df3b](https://github.com/pesaclarity/pesaclarity-app/commit/d71df3bf507992620f133f8a6f4361bd5e101c9b))
* **home:** monthly Safe to spend sets bills aside and needs On hand (SB-1, SB-2, SB-3) ([6d2705e](https://github.com/pesaclarity/pesaclarity-app/commit/6d2705eb4a11cc5df94c07abe3603c8b3aa6b9b7))
* **home:** the notification and Ask give the figure Home shows (SB-4) ([44a5939](https://github.com/pesaclarity/pesaclarity-app/commit/44a59396249bb645939b02ca0ffcfdc77e06c9ff))
* **invoices:** withholding with no rate to KES is kept, not dropped (WH-2) ([f15a6f0](https://github.com/pesaclarity/pesaclarity-app/commit/f15a6f00f8118848729f6d915b70590de383dc19))
* **ledger:** unfiled money in waits for review in business spaces too (D15) ([50bfb2d](https://github.com/pesaclarity/pesaclarity-app/commit/50bfb2df26a72f5234891d4dda951dc5c810b17e))
* **plan:** a guessed category never pays a bill on its own (SB-6) ([2af8ef5](https://github.com/pesaclarity/pesaclarity-app/commit/2af8ef5d48922be9582a8602bfb227d1966e9261))
* stability release batch 1 (P0 fixes, open questions, v104) ([9b584e2](https://github.com/pesaclarity/pesaclarity-app/commit/9b584e209a5779fd27ecd1e57f69a797e4181f36))
* **statements:** an earlier statement keeps the opening the person typed (SS-1) ([70aa149](https://github.com/pesaclarity/pesaclarity-app/commit/70aa149be01adc43ad288ec5cedb19126c814034))

## [0.8.2](https://github.com/pesaclarity/pesaclarity-app/compare/v0.8.1...v0.8.2) (2026-12-26)


### Features

* **home:** Safe to spend from usual spending when there is no budget ([d808fac](https://github.com/pesaclarity/pesaclarity-app/commit/d808facb25a2a0bab82425deaf86af374c674262))
* **home:** Safe to spend from usual spending when there is no budget ([5f68d6d](https://github.com/pesaclarity/pesaclarity-app/commit/5f68d6da0944cf66d9792048efb5d5da9fef54c2))


### Fixes

* **activity:** open on the latest transactions when 60 days hold none ([cbda806](https://github.com/pesaclarity/pesaclarity-app/commit/cbda806ea66b88c6cbd4d7e69092e8762ab46fae))
* **activity:** open on the latest transactions when 60 days hold none ([4eea198](https://github.com/pesaclarity/pesaclarity-app/commit/4eea1984b37479c377350d12d6ad9ac9c4e3f027))
* **home:** usual spending sets the bills due before the next money aside ([e3fb82f](https://github.com/pesaclarity/pesaclarity-app/commit/e3fb82f3bfcaef2529c6144943419e411da23eef))
* **home:** usual spending sets the bills due before the next money aside ([b36a209](https://github.com/pesaclarity/pesaclarity-app/commit/b36a209d484876b2c792409a0a11eb71306d05c8))


### Chores

* release 0.8.2 ([9a76055](https://github.com/pesaclarity/pesaclarity-app/commit/9a76055f1192bfe76d718c51619d6425c2b5eca0))

## [0.8.1](https://github.com/pesaclarity/pesaclarity-app/compare/v0.8.0...v0.8.1) (2026-12-25)


### Fixes

* **home:** keep Safe to spend on Home when On hand fails ([a9452f8](https://github.com/pesaclarity/pesaclarity-app/commit/a9452f8c19dd700336b6e904887c975a3616fd82))
* **home:** keep Safe to spend on Home when On hand fails ([b1fc483](https://github.com/pesaclarity/pesaclarity-app/commit/b1fc4831fe55d8ed90450e27e55b9bae822b64f6))

## [0.8.0](https://github.com/pesaclarity/pesaclarity-app/compare/v0.7.0...v0.8.0) (2026-12-22)


### Features

* **accounts:** Ledger Add or remove accounts and Paste messages ([592ce89](https://github.com/pesaclarity/pesaclarity-app/commit/592ce896d7519e8e3c9e740bedb8a8cbe5ab0f3d))
* **accounts:** Ledger My accounts with accounts read, M-Pesa and Change as groups of lines ([28688e1](https://github.com/pesaclarity/pesaclarity-app/commit/28688e19381887c77fc3557423de4b08590ef5c9))
* **activity:** Add transaction can open on money in ([1047eba](https://github.com/pesaclarity/pesaclarity-app/commit/1047ebaa922c2c737e4c82c23abd34950c757d94))
* **activity:** each day shows what it added or took ([9ed79d0](https://github.com/pesaclarity/pesaclarity-app/commit/9ed79d08c82ccfc21e9291e9df9d41839bc74448))
* **activity:** filter by payee ([4e21c66](https://github.com/pesaclarity/pesaclarity-app/commit/4e21c661b6571595cd52dec8723629289148d0e0))
* **activity:** money out shows what its budget has used and has left ([18871be](https://github.com/pesaclarity/pesaclarity-app/commit/18871be10aa352ea6072596904d69cf0178577fe))
* **activity:** rounded search, export as an icon, day headings and round initials ([50f98e7](https://github.com/pesaclarity/pesaclarity-app/commit/50f98e7b147643b024337e5b213aefe34472d2c5))
* **ask:** Ledger Ask settings with lines and hairlines in place of grouped cards ([3aa2354](https://github.com/pesaclarity/pesaclarity-app/commit/3aa2354cdb7ef6d6ff934163e1a02221c4adea14))
* **backup:** Ledger Backup and restore led by the last backup, setup in steps ([c9459ea](https://github.com/pesaclarity/pesaclarity-app/commit/c9459eaf85903b7151dae9276b33f89a5d63e31c))
* **balance-check:** Undo on every one-tap fix ([d79c56f](https://github.com/pesaclarity/pesaclarity-app/commit/d79c56f16037cd653c39ed325d333b5171212a56))
* **balances:** a correction trail that outlives Recently deleted (B7) ([1c2e209](https://github.com/pesaclarity/pesaclarity-app/commit/1c2e209ba8f014a39c2f2501dc5497b45fae052c))
* **balances:** accounts open in place with change, fees and rows ([8bdbaf1](https://github.com/pesaclarity/pesaclarity-app/commit/8bdbaf11913367669f5082efba07c5bc49754cf8))
* **balances:** let a removed copy and a moved payment be put back ([a869726](https://github.com/pesaclarity/pesaclarity-app/commit/a8697268ce503559313845869a2a11c40f02e77b))
* **balances:** one-tap own-move and cash fixes with Undo ([ddd17a7](https://github.com/pesaclarity/pesaclarity-app/commit/ddd17a7682ab3b523639a9f02d4bf9d0295ee0a2))
* **business:** Ledger Money with the month's profit, sales today and the book as lines ([de8d624](https://github.com/pesaclarity/pesaclarity-app/commit/de8d624bb3e7729a146c54f3a40fcfbcafd5f968))
* **business:** Ledger Today with round actions and this month as lines ([c9c7c01](https://github.com/pesaclarity/pesaclarity-app/commit/c9c7c01fd49117b9e59d578b2a188d1feb666dc2))
* **close:** Ledger Close the day led by what the drawer should hold ([29d3903](https://github.com/pesaclarity/pesaclarity-app/commit/29d3903ac725cdbe44ff1c20383a6f06c4d9fcbb))
* **consulting:** Ledger client page led by what the client owes ([f465e0e](https://github.com/pesaclarity/pesaclarity-app/commit/f465e0e07d6a1b59e25c97ca2b7cd80cbf0ab1b6))
* **consulting:** Ledger Clients tab with what each client owes ([eb1792b](https://github.com/pesaclarity/pesaclarity-app/commit/eb1792b6802fbdfb04d8f99aec9c0cc7e2f74cb4))
* **consulting:** Ledger Draft invoice with fees, total and rates as sections ([9363de8](https://github.com/pesaclarity/pesaclarity-app/commit/9363de89bcc796c31558f7e2a11cdca638372ce1))
* **consulting:** Ledger engagement page led by its budget ([fa39123](https://github.com/pesaclarity/pesaclarity-app/commit/fa391235cf040c06b88ce887b1162398d2ff31de))
* **consulting:** Ledger Expenses with reimbursables as lines ([db03ce7](https://github.com/pesaclarity/pesaclarity-app/commit/db03ce7e4f14f78f5c5ae65573448c92980eb478))
* **consulting:** Ledger Home with Outstanding and its aging ([b3bc2e4](https://github.com/pesaclarity/pesaclarity-app/commit/b3bc2e473eedead69d121c65c95b274201975ce7))
* **consulting:** Ledger Import with mapping, preview and imports as lines ([942e4a9](https://github.com/pesaclarity/pesaclarity-app/commit/942e4a976358ca3025e1ef3fac9676c7e6e2a3bb))
* **consulting:** Ledger invoice detail with the amount as its figure ([d9c49ac](https://github.com/pesaclarity/pesaclarity-app/commit/d9c49ac921f803032116f8d5fbbcc21087643bd6))
* **consulting:** Ledger Invoice template in titled groups of lines ([f388cee](https://github.com/pesaclarity/pesaclarity-app/commit/f388ceed111c2bd87dca044f48388e63eb5d6a8e))
* **consulting:** Ledger Invoices with aging, status menu and lines ([56a595e](https://github.com/pesaclarity/pesaclarity-app/commit/56a595e92e720b5977a8a9c0cc428bf0c96c8a7d))
* **consulting:** Ledger look for the consulting tabs ([c27e042](https://github.com/pesaclarity/pesaclarity-app/commit/c27e042841e3143089ed5e267576e09a2a6bb24e))
* **consulting:** Ledger merge review with each client on a line ([e46e989](https://github.com/pesaclarity/pesaclarity-app/commit/e46e989cf047e28c9551701cc10a034ea4a10711))
* **consulting:** Ledger More in Money, Reports and Set-up groups ([954a531](https://github.com/pesaclarity/pesaclarity-app/commit/954a531ed224d3108fb6c770a9cdc92fc816e5ce))
* **consulting:** Ledger new engagement with sections and a schedule as lines ([472341d](https://github.com/pesaclarity/pesaclarity-app/commit/472341d96fad3bf15a7701ffe06646ab8df7047d))
* **consulting:** Ledger New invoice with Client, Period and Found sections ([b20a287](https://github.com/pesaclarity/pesaclarity-app/commit/b20a287e68245215da2e1add19a247d32e4f724f))
* **consulting:** Ledger Older invoices as lines with their Books effect ([c1f52b2](https://github.com/pesaclarity/pesaclarity-app/commit/c1f52b2c57c43b0de03a0c9e2174126082a4405b))
* **consulting:** Ledger Package with its documents and eTIMS as lines ([e91248b](https://github.com/pesaclarity/pesaclarity-app/commit/e91248bb07886e52f74ac3efeca6aa81afb70233))
* **consulting:** Ledger Reconciliation in sections with actions under lines ([dd9c004](https://github.com/pesaclarity/pesaclarity-app/commit/dd9c00403a773832f6e68c05f33e6ebe95215216))
* **consulting:** Ledger Time to invoice with the unbilled hours as lines ([f3af1b4](https://github.com/pesaclarity/pesaclarity-app/commit/f3af1b4f74e5ecab05883a4a037723e9ba09ceb6))
* **consulting:** Ledger Timesheet with the week's hours, bars and clients ([dd3f4b6](https://github.com/pesaclarity/pesaclarity-app/commit/dd3f4b6cb59ed08a9edb69e802b613f6ae09e0ca))
* **consulting:** Ledger Vendors with each vendor on a line ([87b5c2a](https://github.com/pesaclarity/pesaclarity-app/commit/87b5c2a22905a6f21523d2fb78a3dc090a8dbf7e))
* **consulting:** Ledger work calendar with a month grid and client colours ([7ef486b](https://github.com/pesaclarity/pesaclarity-app/commit/7ef486b402b1258562662269b5fb4e84ce7a6ccc))
* **consulting:** Prepare invoice on a client with unbilled time ([4330cb8](https://github.com/pesaclarity/pesaclarity-app/commit/4330cb8dac02f3da5e32648e077debffeb02ec59))
* **consulting:** share a reminder from a late or part-paid invoice ([36027eb](https://github.com/pesaclarity/pesaclarity-app/commit/36027ebc1a0ecfa4e538d3a4e871dd54a1f1d92c))
* **contracts:** Ledger Work tab led by days worked ([7da3f98](https://github.com/pesaclarity/pesaclarity-app/commit/7da3f982de0f644c16d184b3adde9c7d2b40aaee))
* **currency:** Ledger Currency and converter with the answer as the one big figure ([5364878](https://github.com/pesaclarity/pesaclarity-app/commit/53648788f4bc7b36e3d148189493f53157d1d09a))
* **debts:** every debt opens on its loan screen ([92c83af](https://github.com/pesaclarity/pesaclarity-app/commit/92c83af0b568331cd48a47d416fbb0ad22e52a5d))
* **debts:** Record repayment and every repayment on a loan's screen ([f5c3b40](https://github.com/pesaclarity/pesaclarity-app/commit/f5c3b40e524239bb08f1f20a0514b6a75c8d588d))
* **documents:** Ledger Receipts and invoices in titled groups of lines ([d91b216](https://github.com/pesaclarity/pesaclarity-app/commit/d91b216157ca31f510897b7ccbb014701acccdc5))
* **export:** Ledger Export sheet with each format on a line ([12339bb](https://github.com/pesaclarity/pesaclarity-app/commit/12339bbf8cc274a4b9fc4d2eea43b679c783be8a))
* **firefly:** Ledger Firefly III with titled groups and hairlines in place of cards ([66cb349](https://github.com/pesaclarity/pesaclarity-app/commit/66cb3495261599e77aeb4ec31123a399f2348da6))
* **goals:** Add money and Withdraw from a goal's sheet ([514fea5](https://github.com/pesaclarity/pesaclarity-app/commit/514fea5c21df10f1d3673294a427d77d21b6bd26))
* **goals:** Add on the goal bar puts money on top of what is saved ([4f9e05a](https://github.com/pesaclarity/pesaclarity-app/commit/4f9e05a283c43f65449d821d788e9d3b1e1490c9))
* **goals:** goals as lines, then borrowing and lending ([904e103](https://github.com/pesaclarity/pesaclarity-app/commit/904e1030b01c78a8c58ac8f656224f0c60cdd15c))
* **habits:** groceries within their daily share keep the streak ([64683ff](https://github.com/pesaclarity/pesaclarity-app/commit/64683ffc104f229c643b13d2d12c26796c9f268a))
* **habits:** Ledger Habits group with lines in place of the card ([14de871](https://github.com/pesaclarity/pesaclarity-app/commit/14de8714f451bfe349d3b4abb1050c7fb5e583d6))
* **home:** a new space shows how to start, not zeros ([736fc31](https://github.com/pesaclarity/pesaclarity-app/commit/736fc31fe6afbe3f930f589f7e55de5330ba19d9))
* **home:** fees under money out, a signed difference and shorter lines ([4402ad5](https://github.com/pesaclarity/pesaclarity-app/commit/4402ad527dab94f2cc4c418425265542295732ac))
* **home:** Plus opens a menu for the open tab and space ([5c84d63](https://github.com/pesaclarity/pesaclarity-app/commit/5c84d63d8dc77e762aa7b37ca5ab4803404af1cf))
* **home:** safe to spend in a pay cycle says when payday is ([fe1840e](https://github.com/pesaclarity/pesaclarity-app/commit/fe1840e7ebdf803b7db4954e4eeb05fc2768a6a9))
* **income:** Ledger Income sources with each source on a line ([abbca03](https://github.com/pesaclarity/pesaclarity-app/commit/abbca03b4be99ae40fcfce0a92acf43a7d9d866d))
* **income:** Ledger Payday led by the next payday ([dc3ca28](https://github.com/pesaclarity/pesaclarity-app/commit/dc3ca28a422398c36a11ec905713dff051a6cabd))
* **income:** list pay cycles back from today ([c7ff3e4](https://github.com/pesaclarity/pesaclarity-app/commit/c7ff3e48a192626ab1f517ee656efb3fea94c1fb))
* **income:** set payday by date, weekday, window or weeks ([7af545f](https://github.com/pesaclarity/pesaclarity-app/commit/7af545f502ae6769cdd666d702c018bcec3b108d))
* **insights:** add a Pay cycle period ([edaaf27](https://github.com/pesaclarity/pesaclarity-app/commit/edaaf273b74a2653c4ebfa0348db457852b1c0ad))
* **insights:** Ledger business Insights with profit as the lead figure ([9332b23](https://github.com/pesaclarity/pesaclarity-app/commit/9332b23eb16aacfdef12d86c90a8f4a790860de9))
* **insights:** Ledger Full records with lines in place of grouped boxes ([f9919a9](https://github.com/pesaclarity/pesaclarity-app/commit/f9919a9529346feff8a902b4e06d4c68c3af41a0))
* **insights:** On repeat opens that payee's spending ([1ecbada](https://github.com/pesaclarity/pesaclarity-app/commit/1ecbada59c574524a794f4430866ebc7c9403bd3))
* **insights:** period and range on one row, spending as a bar and lines ([94ef644](https://github.com/pesaclarity/pesaclarity-app/commit/94ef644941a3efb44971eb9b4129bc67edaa5e80))
* **insights:** the three biggest categories, then All ([b3115c3](https://github.com/pesaclarity/pesaclarity-app/commit/b3115c339e55b8190f6a4a7167ca758479e45719))
* **invoices:** choose an invoice layout and colour, preview a sample ([81ac041](https://github.com/pesaclarity/pesaclarity-app/commit/81ac041fa9408ccd9f9c34f1b62192f8a3e9f978))
* Ledger redesign, Plan workspace and financial integrity fixes ([d90aa5b](https://github.com/pesaclarity/pesaclarity-app/commit/d90aa5b2e5a9c1076783e4e272befa3106cfd0aa))
* **ledger:** own-move and cash-withdrawal gap leads ([1e560d2](https://github.com/pesaclarity/pesaclarity-app/commit/1e560d2d68eef5d4e6701ec5fa62bd7382b3b3af))
* **look:** Glass look for the tab bar, sheets and Ask bar ([deae066](https://github.com/pesaclarity/pesaclarity-app/commit/deae066e50740d3f42b4a8fe737cf0f69766581b))
* **look:** Ledger Appearance with titled groups for look, accent and text fields ([fc1ae2d](https://github.com/pesaclarity/pesaclarity-app/commit/fc1ae2d2ad52c5808b5eef0cb42032a2a1d470a4))
* **onboarding:** Ledger About you with answers on lines and bills as chips ([a044fe2](https://github.com/pesaclarity/pesaclarity-app/commit/a044fe2adf8778cc662a3e8c8a4a0449bc129d93))
* **payees:** Ledger Categories, a category, Reorganise, Merge and the new structure ([602977d](https://github.com/pesaclarity/pesaclarity-app/commit/602977d02844612da1c3dad5bfa597431370d32b))
* **payees:** Ledger Payees with each payee on a line ([928c5b8](https://github.com/pesaclarity/pesaclarity-app/commit/928c5b8c13347be72a9052572bda75d02ace551f))
* **people:** Ledger customer and supplier statements led by what is owed ([4b863e4](https://github.com/pesaclarity/pesaclarity-app/commit/4b863e4f9dad08428913645722380b72cf341988))
* **people:** Ledger People with what customers owe as the lead figure ([913e759](https://github.com/pesaclarity/pesaclarity-app/commit/913e7599315f9276d6d6d666d92894f931983ef5))
* **plan:** a budget's History, past months and this month's changes ([5270314](https://github.com/pesaclarity/pesaclarity-app/commit/52703140137f118fc56d5502f4f0bf3a10e89bfd))
* **plan:** a payee in a budget opens exactly its transactions ([99dfb00](https://github.com/pesaclarity/pesaclarity-app/commit/99dfb00d9e5f7b3148e02f0dca0ccd684c71fc03))
* **plan:** Adjust a budget; Raise the limit or Leave it when over ([9ffe542](https://github.com/pesaclarity/pesaclarity-app/commit/9ffe5424af6d4ca2f8fd39a016b30251afa007b5))
* **plan:** Break down a budget into parts, and archive or restore it ([206a4ba](https://github.com/pesaclarity/pesaclarity-app/commit/206a4ba78a15fa25585269b2deb6e2548e96e83b))
* **plan:** budget rows open in place, with spending not in a budget ([87aac15](https://github.com/pesaclarity/pesaclarity-app/commit/87aac15c3ee6eac2f06526cb1bce53228ece3c44))
* **plan:** colour only an overspent budget in the lead bar ([9dfa02e](https://github.com/pesaclarity/pesaclarity-app/commit/9dfa02eff856c9de3fd58262f7031faa602706ef))
* **plan:** Mark paid on a bill opened from the calendar or Home ([21d18b6](https://github.com/pesaclarity/pesaclarity-app/commit/21d18b67ed687eceb04c61766fc57184c88b86ee))
* **plan:** move money between day-to-day budgets for one month ([1d30194](https://github.com/pesaclarity/pesaclarity-app/commit/1d3019429f449d93c04c918a8c1b1cb147764d2a))
* **plan:** Move money from an open budget, with undo ([515cc66](https://github.com/pesaclarity/pesaclarity-app/commit/515cc66162dcd313665b32c2a9679dc5407eef26))
* **plan:** My plan as a line under Income and plan ([53e4df2](https://github.com/pesaclarity/pesaclarity-app/commit/53e4df26f13e844e4a4860d73a38c07b043624a0))
* **plan:** New budget and Add bill each open their own form ([c503d06](https://github.com/pesaclarity/pesaclarity-app/commit/c503d0636ab6a41b790f0c445096dd71858039d9))
* **plan:** no budgets yet offers New budget and three starters ([2a26cca](https://github.com/pesaclarity/pesaclarity-app/commit/2a26cca15f0f53481b5f978002eac3a89f6c9e10))
* **plan:** parts and archived budgets in the plan (schema v94) ([c44ebeb](https://github.com/pesaclarity/pesaclarity-app/commit/c44ebebbce6018a5b445f597d4fd7964e5c69ce9))
* **plan:** Roll over what's left, from the budget's more menu ([64199c4](https://github.com/pesaclarity/pesaclarity-app/commit/64199c432a869f91ab1befcccf480241f0e530c5))
* **plan:** rollover for day-to-day budgets (schema v95) ([108e517](https://github.com/pesaclarity/pesaclarity-app/commit/108e517739b4f61c1f52172aa970448da78f283f))
* **plan:** this month says where it is heading ([0013d5b](https://github.com/pesaclarity/pesaclarity-app/commit/0013d5b42e82a94e7ef4e9fbe62e3bfbb90b60a1))
* **plan:** where each category's money went, by payee ([2f25d5d](https://github.com/pesaclarity/pesaclarity-app/commit/2f25d5de015590df424c591088a62271f1b588db))
* **priorities:** Ledger Spending priorities with each category on a line ([54c33cf](https://github.com/pesaclarity/pesaclarity-app/commit/54c33cf3934ea4d67ac1f3e981d91d60f9977b93))
* **privacy:** Ledger Privacy, policy and terms with groups and lines in place of cards and buttons ([859dacd](https://github.com/pesaclarity/pesaclarity-app/commit/859dacda46b308618066af1daee07ba0f1334064))
* **reminders:** Ledger Reminders with titled groups and hairlines in place of cards ([8d0554f](https://github.com/pesaclarity/pesaclarity-app/commit/8d0554f6fbd6fed826817103296fcf6b1a7ae80b))
* **review:** Ledger Sorting and Skipped with each item on a line ([8d7f656](https://github.com/pesaclarity/pesaclarity-app/commit/8d7f6566199e3db09c48bb1d00c231865b52d557))
* **sales:** Ledger Sell with small tiles three to a row ([720154c](https://github.com/pesaclarity/pesaclarity-app/commit/720154cc605a056d4688a88ebcf2c88e1ec0690d))
* **security:** Ledger Security group with icons and hairlines in place of a card ([6114f0b](https://github.com/pesaclarity/pesaclarity-app/commit/6114f0b6c7a0d395ac321507e2bf29a51bf8c9d2))
* **settings:** Ledger Settings hub with search and pages under it ([4135b7d](https://github.com/pesaclarity/pesaclarity-app/commit/4135b7d7794bfeb8b08c56bec6b93a08d7875e53))
* **sharing:** Ledger Add a member in three marked steps, the words in a dashed box ([52b3a32](https://github.com/pesaclarity/pesaclarity-app/commit/52b3a32b0329cd3a53414e682a5d8a1a68909e00))
* **sharing:** Ledger Join a shared space in marked steps, the words in a dashed box ([e6a647f](https://github.com/pesaclarity/pesaclarity-app/commit/e6a647fdb07593edb928d5aa4e669f7a31cd6455))
* **sharing:** Ledger Share this space with members and update files as lines ([847c1d7](https://github.com/pesaclarity/pesaclarity-app/commit/847c1d7dc0d5e379d8f262828767b95cdb277c66))
* **sms:** Ledger Connect messages with numbered lines in place of grouped cards ([7506713](https://github.com/pesaclarity/pesaclarity-app/commit/7506713e7eb71c1d2a5b065efbb7609476aeee17))
* **spaces:** Ledger Add a space with kind, categories and money as sections ([036423c](https://github.com/pesaclarity/pesaclarity-app/commit/036423cce55f01c354455dbc2274a2890fc44e28))
* **spaces:** Ledger Business or personal with each account on a line ([38f16e0](https://github.com/pesaclarity/pesaclarity-app/commit/38f16e0c6b41a0163c7c79e36cc293febd0b595f))
* **spaces:** Ledger Spaces with each space on a line and Add a space under them ([8b6c2db](https://github.com/pesaclarity/pesaclarity-app/commit/8b6c2db90003dbae6754a1c8e3c79da2253b8070))
* **spaces:** Ledger What you sell and How you charge with choices on lines ([b901a0d](https://github.com/pesaclarity/pesaclarity-app/commit/b901a0d87c7e1bfff7cc3c3046666aa90ab7c86c))
* **statements:** Ledger Import statement with what it found as lines ([41d0a58](https://github.com/pesaclarity/pesaclarity-app/commit/41d0a588f0697aca8bc76241ae3f773f1142f80e))
* **stock:** Bought on a low item's row, prefilled with it ([41e5cde](https://github.com/pesaclarity/pesaclarity-app/commit/41e5cde6a86d6835ae9af851f555b2806e3a20cc))
* **stock:** Ledger Count stock with each item on a line ([74daf1c](https://github.com/pesaclarity/pesaclarity-app/commit/74daf1cb551d91bc90b5191f24e1af036c3a062d))
* **stock:** Ledger item led by what is in stock, details as lines ([be20a76](https://github.com/pesaclarity/pesaclarity-app/commit/be20a769c092eafda4b3e69f726b2677f91dbd41))
* **stock:** Ledger Stock with each item on a line ([90efe58](https://github.com/pesaclarity/pesaclarity-app/commit/90efe58c7d69f288d87b56fdf97d0aab50066e1d))
* **storage:** Ledger Storage led by what is on this phone, each part on a line ([cbd3a76](https://github.com/pesaclarity/pesaclarity-app/commit/cbd3a765322a67e8003fcf4fd7dd212f22e22941))
* **subscriptions:** Ledger Subscriptions led by the monthly total ([b2465a6](https://github.com/pesaclarity/pesaclarity-app/commit/b2465a600eb950a344af3f80c471950d457eae14))
* **support:** Ledger Support and Your gifts with lines in place of cards ([a7ec63e](https://github.com/pesaclarity/pesaclarity-app/commit/a7ec63ec75acfacb28b89ea07d0d9f67a6e6b0e7))
* **tax:** Ledger Tax group with lines in place of the card ([c6764d8](https://github.com/pesaclarity/pesaclarity-app/commit/c6764d888ab4b2cfa0ca677b99ba7eef660a2f40))
* **ui:** empty states with one action across lists ([f56d9da](https://github.com/pesaclarity/pesaclarity-app/commit/f56d9da36660f54d9e4db79322fa5bbeef75ee51))
* **ui:** EmptyAction, an empty list's one line and one action ([8191e4a](https://github.com/pesaclarity/pesaclarity-app/commit/8191e4a0cea9a45e1ec786ff6225a684eb368c72))
* **ui:** Ledger top bar on every tab, rows that keep names whole ([548322c](https://github.com/pesaclarity/pesaclarity-app/commit/548322c6988220c05ec68fe8b1856c82ade65d49))
* **ui:** Ledger type scale and spacing, no gradients, Ask on Home only ([064ceb4](https://github.com/pesaclarity/pesaclarity-app/commit/064ceb423636c8e058e07bf7461bba81e63610bf))
* **ui:** top bar stays above a tab's list, tab bar goes small on scroll ([09bb177](https://github.com/pesaclarity/pesaclarity-app/commit/09bb1770917e2ce6ef8d9f81b452368090069a2a))


### Fixes

* **a11y:** full touch targets on Home fees and Plan, one-word invoice layouts ([13b9085](https://github.com/pesaclarity/pesaclarity-app/commit/13b9085ab37811685641a55e9d6ee523ccfe07c0))
* **balance-check:** offer one-tap copy removal only with proof ([26f6db6](https://github.com/pesaclarity/pesaclarity-app/commit/26f6db6d1496c75c6657180e6c048811605185c5))
* **balances:** an entry added for a gap is linked to the gap (B8) ([9ee0538](https://github.com/pesaclarity/pesaclarity-app/commit/9ee05389d5c073ed08196dc6233479db156c6b4c))
* **balances:** an open difference never ages out of the balance check (B4) ([9f6c62d](https://github.com/pesaclarity/pesaclarity-app/commit/9f6c62d12d6defe0cff97379a7602da9795d83ca))
* **balances:** gap leads never offer a guess as the explanation ([58ad40f](https://github.com/pesaclarity/pesaclarity-app/commit/58ad40fecb2b6da6c70045e824f121c3e9db3ccc))
* **balances:** keep a removed copy in Recently deleted and the trail ([aaee55e](https://github.com/pesaclarity/pesaclarity-app/commit/aaee55e57da82a3f58ad65a85f609f69f652242e))
* **balances:** name the account on the own-move fix; lowercase mid-sentence day ([448cbfe](https://github.com/pesaclarity/pesaclarity-app/commit/448cbfee2bb4a2cff6a038493d80a6256e5a1112))
* **balances:** small differences that add up show as rounding (B3) ([38b18b4](https://github.com/pesaclarity/pesaclarity-app/commit/38b18b4a9ce88da0ec1bb9fd19f85a68aa8570de))
* **books:** a typed opening balance is never replaced by the first reported one (B2) ([f50c20d](https://github.com/pesaclarity/pesaclarity-app/commit/f50c20dec9d6a8d9884f42d07b203cc21c127bb5))
* **books:** Money's profit uses the Ledger figure, minus by the number ([ad0ba3e](https://github.com/pesaclarity/pesaclarity-app/commit/ad0ba3e07d13ae9e21cc03b6cd526fe62e42b15b))
* **books:** the cash book's days stay separate rows, so Money ends clear of the bars ([b8eaecd](https://github.com/pesaclarity/pesaclarity-app/commit/b8eaecd45b5619ff2eed07c0926ab0bebcf864da))
* **consulting:** Invoices aging uses Home's four buckets and labels ([f6e29c4](https://github.com/pesaclarity/pesaclarity-app/commit/f6e29c41516a42015988160960c8587ed018478c))
* **consulting:** Timesheet's title fits; overview, invoices and expenses move under More ([8b88a29](https://github.com/pesaclarity/pesaclarity-app/commit/8b88a29bda636d0711b91d768160e237738d79a6))
* **debts:** active Fuliza is listed on Debts with tracking off ([74591d6](https://github.com/pesaclarity/pesaclarity-app/commit/74591d659f3a5e87c83fe053abf669d00277d30a))
* **debts:** active Fuliza is listed on Debts with tracking off ([7381a21](https://github.com/pesaclarity/pesaclarity-app/commit/7381a218804b808472608a86ddf23bdb384797bf))
* **debts:** list active Fuliza on Debts with tracking off ([f41b75f](https://github.com/pesaclarity/pesaclarity-app/commit/f41b75fdda9529579d2d87eaa8ec875017170ef8))
* **debts:** list only earlier repayments under Last payment ([287dcb1](https://github.com/pesaclarity/pesaclarity-app/commit/287dcb1c185ffc7fc6d78c7c20961882a824275c))
* **debts:** one repayment once; overpaid shown; linked repayments never spending (D9, D10) ([e53eee6](https://github.com/pesaclarity/pesaclarity-app/commit/e53eee61c44bbdacf50bf292441d26bd8d843164))
* **dedupe:** a payment typed in by hand is one transaction with its message or statement line (A7) ([da9355b](https://github.com/pesaclarity/pesaclarity-app/commit/da9355b8488d253861b276aeb4bf0aeab73f6b7d))
* **dedupe:** A7 joins only a row the person typed in ([566c288](https://github.com/pesaclarity/pesaclarity-app/commit/566c2883f6fc78a56d72fc53da65e03bfe4896be))
* **dedupe:** only a printed code makes two records one transaction ([be142a4](https://github.com/pesaclarity/pesaclarity-app/commit/be142a45114611752e3078e84d69a4e40a0053a5))
* **fuliza:** a draw pairs with the payment it funded by evidence, not by time ([482cb84](https://github.com/pesaclarity/pesaclarity-app/commit/482cb84629da43ebfb4ed3ffd4c33355ac867f69))
* **fuliza:** a lost draw is not daily charges on the next total ([17df98e](https://github.com/pesaclarity/pesaclarity-app/commit/17df98ee0d04ab72f58912eeb2d13b8efe706453))
* **fuliza:** automatic repayment counts on the Debts screen and in totals (D5) ([3a9bcc4](https://github.com/pesaclarity/pesaclarity-app/commit/3a9bcc497f83559c1aedd373973b0d5572fbae05))
* **fuliza:** charges only from evidence; the rest is opening debt or unexplained (D1, D2, D7, D8) ([8e2952b](https://github.com/pesaclarity/pesaclarity-app/commit/8e2952be6fd2e625e82c0cafc8dc68a90cd3e3fb))
* **fuliza:** daily charges are dated on the days they accrued (D6) ([3213982](https://github.com/pesaclarity/pesaclarity-app/commit/32139825d809d7ec41371e168256175cfd1e7d7e))
* **goals:** line Add money and Withdraw up with the sheet's fields ([8142c6c](https://github.com/pesaclarity/pesaclarity-app/commit/8142c6c4a1c4cdb39e4f9f5f23291e3fd874e64c))
* **health:** a reason that only fits the amount does not explain a gap (B10) ([cae0296](https://github.com/pesaclarity/pesaclarity-app/commit/cae029627627db94cb890d37761af776e1296bce))
* **home:** For you items fit their line on one line ([865770d](https://github.com/pesaclarity/pesaclarity-app/commit/865770de4106f231fccdc859d35a88c2a4327f35))
* **home:** name Home's checks Data checks; count the first scroll ([5f4222d](https://github.com/pesaclarity/pesaclarity-app/commit/5f4222ddd87319facafd03701de321723b71e0bc))
* **insights:** a loss after a profit shows the profit before, not a fall past 100% ([3ba17e7](https://github.com/pesaclarity/pesaclarity-app/commit/3ba17e7660452833581ece529aa79a9f972f248e))
* **insights:** compare only weekdays spent on most weeks ([527a8b5](https://github.com/pesaclarity/pesaclarity-app/commit/527a8b5c98fe836d06bbbbf4654664080c9bb56a))
* **insights:** the money out figure counts the period shown ([def0168](https://github.com/pesaclarity/pesaclarity-app/commit/def016830195163d2b46dd789ad666ba92690b8e))
* **journal:** a confirmed gap posts under the correction that confirmed it (B9) ([6e7e9be](https://github.com/pesaclarity/pesaclarity-app/commit/6e7e9be938f71bb652c9c70899836577f3262532))
* **journal:** open Borrowed owed from before the records (D16) ([66a8216](https://github.com/pesaclarity/pesaclarity-app/commit/66a821602f62ebff1aa580e8948227b5d78e419f))
* **journal:** open gaps as items, answers keyed to their item (B1, B13) ([b4b2315](https://github.com/pesaclarity/pesaclarity-app/commit/b4b23153a604d50bb4e9dfc08c8e4d8dd93c12bf))
* **ledger:** action chips keep to one line ([ac0d903](https://github.com/pesaclarity/pesaclarity-app/commit/ac0d903f2c24bc40f84dab4184e001b5c5c09cb2))
* **loans:** interest the lender's own balances prove is recognised (D15) ([24e96f9](https://github.com/pesaclarity/pesaclarity-app/commit/24e96f941a80d3cc17f8bf63816077a9faf9d460))
* **net-worth:** count borrowed money no debt holds (PF-04) ([21becd2](https://github.com/pesaclarity/pesaclarity-app/commit/21becd2149ca6f8fd9a5e5fcdfefc6defff80dce))
* **net-worth:** count Fuliza owed with tracking off; no Fuliza without a recent message (D12) ([c104f49](https://github.com/pesaclarity/pesaclarity-app/commit/c104f494c6da7fce5136aab03b30338b043310e5))
* **net-worth:** every currency at a rate or named, outside savings counted (E4, E8, E12) ([d1569ea](https://github.com/pesaclarity/pesaclarity-app/commit/d1569ead89ed781b28b98bf94d6a69607bacd7a6))
* **net-worth:** Fuliza registered as a debt counts once (D11) ([f0b1457](https://github.com/pesaclarity/pesaclarity-app/commit/f0b1457cd07f9862708d34c90178ce2e6fff317c))
* **on-hand:** one On hand, in one currency (E3, E13) ([6232a8e](https://github.com/pesaclarity/pesaclarity-app/commit/6232a8e42bdc35a0c86d42f4e49fa4b55c0f9be7))
* **plan:** a bill marked paid is no longer still due on Home ([062bf4c](https://github.com/pesaclarity/pesaclarity-app/commit/062bf4c20a907235ebe0daacbc0a6c2906021a53))
* **plan:** bills marked paid count in month close, health and payday ([6a27a6f](https://github.com/pesaclarity/pesaclarity-app/commit/6a27a6faf14350028a0741321723c47e94f0d648))
* **plan:** keep the plan on screen while it reloads ([5f03f1b](https://github.com/pesaclarity/pesaclarity-app/commit/5f03f1bf6ad9ec3a552592cfbb1db5ad2d8a93c9))
* **repair:** automatic repairs never remove a stored row silently (B11) ([9da6597](https://github.com/pesaclarity/pesaclarity-app/commit/9da65979851b0e1902c80b157c7650b6c7958161))
* **reversals:** pair once by the printed code; charges that left stay money out (A8-A11, A14) ([8d56188](https://github.com/pesaclarity/pesaclarity-app/commit/8d561888494e16f39f978a7c5d624b689f4b95c8))
* **roles:** money back from savings leaves Savings; a tax refund lowers tax (E6, E7) ([a5bea9f](https://github.com/pesaclarity/pesaclarity-app/commit/a5bea9f28ef9d46dc7fb8b2b42e5ccad64f72915))
* **sacco:** new shares include payments since they were last set (E5, schema v96) ([33943d1](https://github.com/pesaclarity/pesaclarity-app/commit/33943d18e4ff2df684b3ef28b5f4a2debb8ccdb9))
* **savings:** balances from messages, first balances and pockets moving apart never become interest ([f0b3033](https://github.com/pesaclarity/pesaclarity-app/commit/f0b3033b15b498b889545b4f637d5aa377e5d8f0))
* **totals:** closed months keep their totals (B5) ([af7b2cb](https://github.com/pesaclarity/pesaclarity-app/commit/af7b2cbb8421a8af147d7ae67acac31ea3ce75b9))
* **transfers:** pending money is never available and never pairs once reversed (C3, C4, C10) ([4c78f19](https://github.com/pesaclarity/pesaclarity-app/commit/4c78f19659b1547b1e9ce1c6ebd57f122629a747))
* **transfers:** what a transfer loses on the way is not yet sorted, never a fee (C2) ([eb42e30](https://github.com/pesaclarity/pesaclarity-app/commit/eb42e30b62abffd524718cf41eed290bfb1a43e5))
* **year:** a row hidden from totals counts in no Your-year total (E10) ([6da87d7](https://github.com/pesaclarity/pesaclarity-app/commit/6da87d7b3ef69bebb10583d41f5ce16dd87b4f11))


### Reverts

* **debts:** keep Fuliza off Debts while it is not tracked ([77fba39](https://github.com/pesaclarity/pesaclarity-app/commit/77fba399f0ea96f2c8d8852d03f8398bec0ead19))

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
