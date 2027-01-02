import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/money/exact_rate.dart';
import '../../core/money/exchange_rates.dart';
import '../../core/perf/startup_timeline.dart';
import '../../domain/accounts/mpesa_family.dart' show pochiAskReason;
import '../../domain/accounts/mpesa_lines.dart' show whichLineReason;
import '../../domain/books/books.dart';
import '../../domain/categories/default_categories.dart';
import '../../domain/categories/system_categories.dart';
import '../../domain/enums.dart';
import '../../domain/goals/goals_aside.dart';
import '../../domain/people/reminder_text.dart';
import '../../domain/plan/month_snapshot.dart';
import '../../domain/reader/notice_format.dart';
import '../../domain/spaces/space.dart';
import '../../domain/spaces/space_categories.dart';
import '../../domain/time/calendar.dart';
import '../repositories/app_settings_repository.dart';
import '../repositories/billing_triggers.dart';
import '../repositories/debt_cascade.dart';
import '../repositories/firefly_triggers.dart';
import '../repositories/journal_guard.dart';
import '../repositories/journal_repository.dart';
import '../repositories/ledger_answers.dart';
import '../repositories/loan_ledger.dart' show observeStatedDebtBalancesSql;
import '../repositories/own_moves.dart'
    show ownMoveAnswersKey, readOwnMoveAnswers;
import '../repositories/plan_repository.dart';
import '../repositories/rate_store.dart';
import '../repositories/sacco_links.dart';
import '../repositories/savings_links.dart' show backfillSavingsItems;
import '../repositories/share_triggers.dart';
import '../repositories/stored_currency.dart';
import '../repositories/withholding_history.dart';
import 'integrity_triggers.dart';
import 'tables.dart';
import 'upgrade_checks.dart';
import 'upgrade_guard.dart';

export '../../domain/enums.dart';
export '../../domain/people/reminder_text.dart' show SendWith;

part 'app_database.g.dart';

/// The on-phone database. Opened through [openEncryptedDatabase] in the app.
@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Tags,
    Payees,
    PayeeIdentifiers,
    PayeeMerges,
    PayeeMergeMoves,
    PayeesApart,
    Debts,
    DebtInstalments,
    Goals,
    LentLoans,
    LoanPayments,
    Transactions,
    MovedTransactions,
    SetAsideMessages,
    DeclinedTransfers,
    TransactionTags,
    Recurring,
    BudgetItems,
    BudgetSnapshots,
    Imports,
    ParserPacks,
    SelectedInstitutions,
    AppSettings,
    ReviewItems,
    ReaderTemplates,
    CategoryCorrections,
    CategoryConfirmations,
    Subscriptions,
    Sales,
    SalePayments,
    QuickRecords,
    Items,
    StockMoves,
    ItemMeasures,
    SaleLines,
    Tabs,
    TabLines,
    Contacts,
    DayCloses,
    WithheldTaxes,
    DocumentFiles,
    HourEntries,
    Contracts,
    ContractProjects,
    Engagements,
    Milestones,
    JobChanges,
    Invoices,
    InvoiceLines,
    InvoicePayments,
    EtimsCosts,
    RateSnapshots,
    JournalEntries,
    Postings,
    JournalDirty,
    AskConversations,
    AskMessages,
    AskShortcuts,
    SavingsPockets,
    SavingsEntries,
    SavingsReadings,
    BalanceRecords,
    FireflyOutbox,
    FireflySent,
    FireflyAccounts,
    SaccoDetails,
    ShareChanges,
    ShareState,
    SharePeers,
    ShareDirty,
    ShareSeen,
    ShareFiles,
    DeletedTransactions,
    DailyAmounts,
    SkippedItems,
    TransactionParts,
    SplitRules,
    BillParts,
    AccountRates,
    AccountRateHistory,
    AccountOwners,
    Clients,
    ClientMerges,
    ClientMergeMoves,
    BillingRates,
    ReimbursableExpenses,
    ExpenseAllocations,
    InvoiceSeries,
    FxSnapshots,
    PreferredFxRates,
    InvoiceWriteOffs,
    CreditNotes,
    CreditNoteLines,
    ClientReceipts,
    ClientReceiptEntries,
    EtimsDocuments,
    InvoicePackageItems,
    ClientPackageDefaults,
    ClientCredits,
    DebtInterestAdjustments,
    ReconciliationExceptions,
    PeriodCloses,
    PlanPayments,
    TaxObligations,
    TaxPaymentAllocations,
    TaxObligationAmendments,
    EngagementProjects,
    ClientMergeDismissals,
    RetainerSchedules,
    Vendors,
    ImportBatches,
    ImportRows,
    CategoryMerges,
    CategoryMergeMoves,
    SpendingPriorities,
    LeakageAssessments,
    LeakageEvents,
    BudgetRevisions,
    BudgetMoves,
    BudgetParts,
    BudgetArchives,
    BudgetRollovers,
    CorrectionTrail,
    TransferEvidence,
    Tombstones,
    MoneyAllocations,
    PendingSettlements,
    BalanceObservations,
    ReconciliationItems,
    DatedRates,
    OwnRates,
    OwnMoveAnswers,
    CarriedArrears,
    KeptAsideGoals,
    DismissedMatches,
    Evidence,
    BillAllocations,
    TransactionVersions,
    MessageRules,
    SpaceMoves,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {this.upgradeGuard});

  /// The code's schema version, before any database is open.
  static const latestSchemaVersion = 117;

  /// Watches upgrades of this database (docs/audit/17-upgrade-safety.md);
  /// null in tests that do not need it.
  final UpgradeGuard? upgradeGuard;

  /// The upgrade step under way: the version it brings the file to.
  int _upgradeStep = 0;

  bool _at(int step) {
    _upgradeStep = step;
    upgradeGuard?.atStep(step);
    return true;
  }

  @override
  int get schemaVersion => latestSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await createJournalTriggers(this);
      await createFireflyTriggers(this);
      await seedDefaultCategories();
      await createShareTriggers(this);
      await createAccountRateShareTriggers(this);
      await createBillingTriggers(this);
      // A new file has no journal to check, so no report either.
      await createJournalGuard(this);
      await createIntegrityTriggers(this);
      await createVersion101Triggers(this);
      await createVersion103Triggers(this);
      await createEvidenceTriggers(this);
      await createCheckpointTriggers(this);
    },
    onUpgrade: (m, from, to) async {
      // All or nothing: drift does not wrap the steps in a transaction, so
      // a step that fails would leave the file half upgraded. Here it rolls
      // back whole and the version stays as it was.
      _upgradeStep = from;
      try {
        // A file from a newer app is never stamped down to this version:
        // in-place downgrade is not supported (RELEASING.md, Rollback).
        if (from > to) {
          throw StateError('Schema $from is newer than this app ($to)');
        }
        await upgradeGuard?.beforeUpgrade(this, from, to);
        await transaction(() async {
          // Earlier steps read payees with every column, so this one goes first.
          if (from < 16 &&
              _at(16) &&
              await _exists('table', payees.actualTableName)) {
            await _addColumnIfMissing(m, payees, payees.askPurpose);
          }
          // Phase 1, FX-1 (D-4): the rate a person got kept exactly beside
          // its millionths. Two columns added; nothing stored changes.
          // Earlier steps read transactions with every column, so it goes
          // first.
          if (from < 105 && _at(105)) {
            await _addColumnIfMissing(m, transactions, transactions.fxRateNum);
            await _addColumnIfMissing(m, transactions, transactions.fxRateDen);
          }
          // Phase 3 (D-22): why a row is in its space, and what a kept
          // figure measures. Earlier steps read transactions and kept
          // figures with every column, so these go first; the version 113
          // step below adds the rest.
          if (from < 113 && _at(113)) {
            if (await _exists('table', transactions.actualTableName)) {
              await _addColumnIfMissing(
                m,
                transactions,
                transactions.routeSource,
              );
            }
            if (await _exists('table', balanceObservations.actualTableName)) {
              await _addColumnIfMissing(
                m,
                balanceObservations,
                balanceObservations.measure,
              );
            }
          }
          // Phase 1, FX-3 (D-4): a consulting posting keeps its functional
          // value exactly. One column added; nothing stored changes. First,
          // as earlier steps read postings with every column; a file from
          // before the journal gets it with the table.
          if (from < 106 &&
              _at(106) &&
              await _exists('table', postings.actualTableName)) {
            await _addColumnIfMissing(m, postings, postings.functionalMinor);
          }
          // Phase 1, FX-7 (approved 28 Dec 2026): a rate typed the other way
          // round keeps the figure as typed. One column added; nothing
          // stored changes. First, as earlier steps read fx_snapshots with
          // every column.
          if (from < 107 &&
              _at(107) &&
              await _exists('table', fxSnapshots.actualTableName)) {
            await _addColumnIfMissing(
              m,
              fxSnapshots,
              fxSnapshots.inverseRateMicros,
            );
          }
          // Phase 1, NW-2/NW-3 (D-4): a debt can name the account it is
          // owed on. One column added; nothing stored changes. First, as
          // earlier steps read debts with every column.
          if (from < 108 &&
              _at(108) &&
              await _exists('table', debts.actualTableName)) {
            await _addColumnIfMissing(m, debts, debts.accountId);
          }
          if (from < 2 && _at(2)) {
            await m.addColumn(transactions, transactions.kind);
            await m.addColumn(transactions, transactions.feeMinor);
          }
          if (from < 3 && _at(3)) {
            await m.alterTable(
              TableMigration(
                budgetSnapshots,
                // Added by version 91; not in the old table yet.
                newColumns: [budgetSnapshots.originalPlannedMinor],
              ),
            );
          }
          if (from < 4 && _at(4)) {
            await m.addColumn(categories, categories.key);
            await m.create(categoriesKey);
            await m.alterTable(
              TableMigration(
                payees,
                columnTransformer: {
                  payees.leakType: const CustomExpression<String>(
                    "COALESCE(leak_type, 'none')",
                  ),
                },
              ),
            );
            await m.addColumn(transactions, transactions.counterpartyKind);
            await m.addColumn(transactions, transactions.counterpartyValue);
            await m.create(transactionsCounterparty);
            await seedDefaultCategories();
          }
          if (from < 5 && _at(5)) {
            await m.createTable(selectedInstitutions);
            await m.createTable(appSettings);
          }
          if (from < 6 && _at(6)) await _addDebtPlanner(m);
          // Checks before each change, like the debt planner step, so it is
          // safe to run more than once.
          if (from < 7 && _at(7)) {
            await _addColumnIfMissing(m, accounts, accounts.institutionId);
            await _createIndexIfMissing(m, accountsInstitution);
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.counterpartyName,
            );
            await _addColumnIfMissing(m, transactions, transactions.dedupeKey);
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.balanceAfterMinor,
            );
            await _createIndexIfMissing(m, transactionsDedupe);
            if (!await _exists('table', reviewItems.actualTableName)) {
              await m.createTable(reviewItems);
            }
          }
          if (from < 8 && _at(8)) {
            for (final column in [
              imports.institutionId,
              imports.openingBalanceMinor,
              imports.transactionCount,
              imports.addedCount,
              imports.duplicateCount,
              imports.unreadCount,
              imports.result,
            ]) {
              await _addColumnIfMissing(m, imports, column);
            }
          }
          if (from < 9 && _at(9)) await _addGoalsAndLending(m);
          if (from < 10 && _at(10)) {
            for (final TableInfo<Table, Object?> table in [
              categoryCorrections,
              categoryConfirmations,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
          }
          if (from < 11 && _at(11)) {
            if (!await _exists('table', subscriptions.actualTableName)) {
              await m.createTable(subscriptions);
            }
            await _createIndexIfMissing(m, subscriptionsPayee);
          }
          if (from < 12 && _at(12)) await _splitLoansAndSnacks();
          if (from < 13 && _at(13)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.autoCategoryId,
            );
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.autoCategorySource,
            );
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.autoCategoryConfidence,
            );
          }
          if (from < 14 &&
              _at(14) &&
              !await _exists('table', readerTemplates.actualTableName)) {
            await m.createTable(readerTemplates);
          }
          // Categories version 3: support, allowance and gifts as income.
          if (from < 15 && _at(15)) await seedDefaultCategories();
          if (from < 18 &&
              _at(18) &&
              !await _exists('table', movedTransactions.actualTableName)) {
            await m.createTable(movedTransactions);
          }
          if (from < 19 &&
              _at(19) &&
              !await _exists('table', sales.actualTableName)) {
            await m.createTable(sales);
            await m.createTable(salePayments);
            await m.create(salePaymentsTransaction);
          }
          if (from < 20 &&
              _at(20) &&
              !await _exists('table', quickRecords.actualTableName)) {
            await m.createTable(quickRecords);
            await m.create(quickRecordsTransaction);
          }
          if (from < 21 &&
              _at(21) &&
              !await _exists('table', items.actualTableName)) {
            await _addColumnIfMissing(m, quickRecords, quickRecords.itemId);
            await m.createTable(items);
            await m.createTable(stockMoves);
            await m.createTable(saleLines);
          }
          if (from < 22 &&
              _at(22) &&
              !await _exists('table', contacts.actualTableName)) {
            await m.createTable(contacts);
          }
          if (from < 23 &&
              _at(23) &&
              !await _exists('table', dayCloses.actualTableName)) {
            await m.createTable(dayCloses);
          }
          if (from < 24 &&
              _at(24) &&
              !await _exists('table', withheldTaxes.actualTableName)) {
            await m.createTable(withheldTaxes);
          }
          if (from < 25 && _at(25)) {
            await _addColumnIfMissing(m, sales, sales.receiptNo);
            if (!await _exists('table', documentFiles.actualTableName)) {
              await m.createTable(documentFiles);
            }
          }
          if (from < 26 &&
              _at(26) &&
              !await _exists('table', hourEntries.actualTableName)) {
            await m.createTable(hourEntries);
          }
          if (from < 27 && _at(27)) {
            await _addColumnIfMissing(
              m,
              documentFiles,
              documentFiles.invoiceId,
            );
            await _addColumnIfMissing(m, documentFiles, documentFiles.position);
            if (!await _exists('table', invoices.actualTableName)) {
              await m.createTable(invoices);
            }
            if (!await _exists('table', invoiceLines.actualTableName)) {
              await m.createTable(invoiceLines);
            }
          }
          if (from < 28 &&
              _at(28) &&
              !await _exists('table', etimsCosts.actualTableName)) {
            await m.createTable(etimsCosts);
          }
          if (from < 29 && _at(29)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.fxRateCurrency,
            );
            if (!await _exists('table', rateSnapshots.actualTableName)) {
              await m.createTable(rateSnapshots);
            }
          }
          // Accounts at the same institution, told apart by account number.
          if (from < 30 && _at(30)) {
            await _addColumnIfMissing(m, accounts, accounts.reference);
            await customStatement('DROP INDEX IF EXISTS accounts_institution');
            await m.createIndex(accountsInstitution);
          }
          if (from < 31 && _at(31)) {
            await m.createTable(itemMeasures);
            await _addColumnIfMissing(m, saleLines, saleLines.measureId);
          }
          if (from < 32 && _at(32)) {
            await m.createTable(tabs);
            await m.createTable(tabLines);
          }
          // Own transfers waiting for their other side, and pairs unmatched.
          if (from < 33 && _at(33)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.transferAccountId,
            );
            if (!await _exists('table', declinedTransfers.actualTableName)) {
              await m.createTable(declinedTransfers);
            }
            // Balances saved from "Check this message" were the reader's guess
            // or typed by hand: they become claims, not checkpoints.
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.claimedBalanceMinor,
            );
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.owedAfterMinor,
            );
            await _addColumnIfMissing(m, transactions, transactions.owedDueAt);
            await customStatement(
              'UPDATE transactions SET claimed_balance_minor = '
              'balance_after_minor, balance_after_minor = NULL '
              'WHERE balance_after_minor IS NOT NULL AND message_hash IN '
              '(SELECT message_hash FROM review_items)',
            );
          }
          // The double-entry journal (decision 0018), built from the records.
          if (from < 34 && _at(34)) {
            for (final TableInfo<Table, Object?> table in [
              journalEntries,
              postings,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
            for (final index in [
              journalEntriesSource,
              journalEntriesReverses,
              postingsEntry,
              postingsAccount,
            ]) {
              await _createIndexIfMissing(m, index);
            }
          }
          // The journal syncs one account at a time (decision 0018, stage 2).
          if (from < 35 && _at(35)) {
            await _addColumnIfMissing(
              m,
              journalEntries,
              journalEntries.accountId,
            );
            await _createIndexIfMissing(m, journalEntriesAccount);
            if (!await _exists('table', journalDirty.actualTableName)) {
              await m.createTable(journalDirty);
            }
            await createJournalTriggers(this);
            if (from == 34) await JournalRepository.tagAccounts(this);
          }
          // Ask's conversations and shortcuts, kept on this phone only.
          if (from < 36 && _at(36)) await _addAsk(m);
          // Reading messages again: which readers read each transaction, and
          // the messages the person set aside.
          if (from < 37 && _at(37)) {
            await _addColumnIfMissing(m, transactions, transactions.readBy);
            await _createIndexIfMissing(m, transactionsMessage);
            if (!await _exists('table', setAsideMessages.actualTableName)) {
              await m.createTable(setAsideMessages);
            }
          }
          // Transactions by date, which most screens read them by.
          if (from < 38 && _at(38)) {
            await _createIndexIfMissing(m, transactionsOccurredAt);
          }
          // Two messages about the same money kept as one transaction.
          if (from < 39 && _at(39)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.twinMessageHash,
            );
          }
          // When a loan's next instalment is due, and where that came from.
          if (from < 40 && _at(40)) {
            await _addColumnIfMissing(m, debts, debts.nextDueDay);
            await _addColumnIfMissing(m, debts, debts.nextDueSetAt);
            await _addColumnIfMissing(m, debts, debts.nextDueTransactionId);
          }
          // Savings accounts the app keeps from the payments into them.
          if (from < 41 && _at(41)) await _addSavingsAccounts(m);
          // Sending to the person's own Firefly III (decision 0029).
          if (from < 42 && _at(42)) await _addFirefly(m);
          // Money on one account that belongs to another space (decision 0027).
          if (from < 43 && _at(43)) await addMoneyBetweenSpaces(m);
          // The other side's code a message prints, which pairs two sides of
          // one own transfer (decision 0030).
          if (from < 44 && _at(44)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.linkedReceiptNo,
            );
          }
          // The M-Pesa family of accounts (decision 0026): a member's wallet,
          // M-Shwari's balance as M-Pesa's message prints it, and balances
          // from messages.
          if (from < 45 && _at(45)) {
            await _addColumnIfMissing(m, accounts, accounts.familyOf);
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.otherBalanceMinor,
            );
            await _addColumnIfMissing(
              m,
              savingsReadings,
              savingsReadings.fromMessage,
            );
          }
          // Money lent from a transaction, and money in that pays it back.
          if (from < 46 && _at(46)) {
            await _addColumnIfMissing(m, transactions, transactions.lentLoanId);
          }
          // Editing accounts, and SACCOs as one account (deposits, shares
          // and their loan).
          if (from < 47 && _at(47)) {
            await _addColumnIfMissing(m, accounts, accounts.hidden);
            await _addColumnIfMissing(m, accounts, accounts.countsOnHand);
            if (!await _exists('table', saccoDetails.actualTableName)) {
              await m.createTable(saccoDetails);
            }
            await mergeSaccos(this, DateTime.now());
          }
          // Sharing a space by file (decision 0031, stage 1): a stable id on
          // every record that can be shared, who added a transaction, and the
          // change log. Each step checks first, so it is safe to run twice.
          if (from < 48 && _at(48)) {
            for (final (table, column)
                in <(TableInfo<Table, Object?>, GeneratedColumn<Object>)>[
                  (accounts, accounts.shareUid),
                  (categories, categories.shareUid),
                  (budgetItems, budgetItems.shareUid),
                  (transactions, transactions.shareUid),
                  (transactions, transactions.addedBy),
                  (transactions, transactions.recordedBy),
                ]) {
              await _addColumnIfMissing(m, table, column);
            }
            for (final TableInfo<Table, Object?> table in [
              shareChanges,
              shareState,
              sharePeers,
              shareDirty,
              shareSeen,
              shareFiles,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
            await createShareTriggers(this);
          }
          // Subcategories: a category can sit under another, such as Uber
          // under Transport. Every existing category stays top-level.
          if (from < 49 && _at(49)) {
            await _addColumnIfMissing(m, categories, categories.parentId);
          }
          // Version 50 changes no table. An automatic category can now come
          // from a similar payee the person sorted
          // (`SuggestionSource.similarPayee`), a word earlier versions cannot
          // read: the new number keeps a backup with it out of them.
          // "Same person?": two payees made one and split again, and the
          // pairs the person said are someone else.
          if (from < 51 && _at(51)) {
            for (final TableInfo<Table, Object?> table in [
              payeeMerges,
              payeeMergeMoves,
              payeesApart,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
          }
          // Rows hidden from totals (decision 0036).
          if (from < 52 && _at(52)) {
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.hiddenFromTotals,
            );
          }
          // Recently deleted transactions (decision 0036).
          if (from < 53 &&
              _at(53) &&
              !await _exists('table', deletedTransactions.actualTableName)) {
            await m.createTable(deletedTransactions);
          }
          if (from < 54 &&
              _at(54) &&
              !await _exists('table', dailyAmounts.actualTableName)) {
            await m.createTable(dailyAmounts);
          }
          if (from < 55 &&
              _at(55) &&
              !await _exists('table', skippedItems.actualTableName)) {
            await m.createTable(skippedItems);
          }
          // Consultant contracts: contracts, their projects, the project hours
          // are logged on, and the account an invoice is paid into.
          if (from < 56 && _at(56)) {
            for (final TableInfo<Table, Object?> table in [
              contracts,
              contractProjects,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
            await _addColumnIfMissing(m, hourEntries, hourEntries.projectId);
            await _addColumnIfMissing(m, invoices, invoices.payTo);
          }
          // The withholding rate an invoice was made with, such as a contract's.
          if (from < 57 && _at(57)) {
            await _addColumnIfMissing(m, invoices, invoices.withholdingRate);
          }
          // Retainers, and jobs priced as a whole with milestones.
          if (from < 58 && _at(58)) {
            for (final column in [
              contracts.feeMinor,
              contracts.includedMinutes,
              contracts.rollover,
              contracts.invoiceDay,
            ]) {
              await _addColumnIfMissing(m, contracts, column);
            }
            await _addColumnIfMissing(m, invoices, invoices.billsFor);
            for (final TableInfo<Table, Object?> table in [
              engagements,
              milestones,
              jobChanges,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
          }
          // Invoice payments with what a foreign one cost, the account an
          // invoice is paid into, and withholding certificates.
          if (from < 59 && _at(59)) {
            await _addColumnIfMissing(m, invoices, invoices.payToAccountId);
            await _addColumnIfMissing(m, invoices, invoices.certificateOn);
            if (!await _exists('table', invoicePayments.actualTableName)) {
              await m.createTable(invoicePayments);
            }
          }
          // Split payments, remembered splits and bills with parts.
          if (from < 60 && _at(60)) {
            for (final TableInfo<Table, Object?> table in [
              transactionParts,
              splitRules,
              billParts,
            ]) {
              if (!await _exists('table', table.actualTableName)) {
                await m.createTable(table);
              }
            }
          }
          // The journal posts a split payment one line per part: the accounts
          // of payments already split are posted again at the next sync.
          if (from < 61 && _at(61)) {
            await customStatement(
              'INSERT INTO journal_dirty (account_id) SELECT DISTINCT '
              't.account_id FROM transactions t WHERE t.id IN (SELECT '
              'transaction_id FROM transaction_parts) AND t.account_id NOT IN '
              '(SELECT account_id FROM journal_dirty)',
            );
          }
          // An opening balance nobody knows is null, never 0: a bank or other
          // account opened at 0 that no balance anchors (no message printed
          // one, and the person set none) becomes unknown. A non-zero opening
          // was typed. M-Pesa, cash and savings keep their 0: M-Pesa's
          // messages carry its balance, cash starts from what the person
          // counts, and savings follow their own records.
          if (from < 62 && _at(62)) {
            await _addColumnIfMissing(
              m,
              accounts,
              accounts.openingBalanceSource,
            );
            await _addColumnIfMissing(
              m,
              transactions,
              transactions.availableBalanceMinor,
            );
            await _addColumnIfMissing(
              m,
              balanceRecords,
              balanceRecords.availableBalanceMinor,
            );
            // Rebuilt so the opening balance may be null.
            await m.alterTable(TableMigration(accounts));
            await customStatement(
              "UPDATE accounts SET opening_balance_source = 'userSet' "
              'WHERE opening_balance_minor IS NOT NULL '
              'AND opening_balance_minor <> 0 AND opening_balance_source IS NULL',
            );
            await customStatement(
              'UPDATE accounts SET opening_balance_minor = NULL, '
              "opening_balance_source = 'unknown' "
              "WHERE type IN ('bank', 'other') AND opening_balance_minor = 0 "
              'AND NOT EXISTS (SELECT 1 FROM transactions t WHERE '
              't.account_id = accounts.id AND t.balance_after_minor IS NOT NULL)',
            );
            // Rebuilding the table dropped its index and triggers.
            await _createIndexIfMissing(m, accountsInstitution);
            await createShareTriggers(this);
            await createJournalTriggers(this);
            await customStatement(
              'INSERT INTO journal_dirty (account_id) SELECT id FROM accounts '
              'WHERE id NOT IN (SELECT account_id FROM journal_dirty)',
            );
          }
          // Bills that repay a debt go with it: link them, and remove those
          // deleted debts left behind. Runs after version 62's bank balances.
          if (from < 63 && _at(63)) {
            await _addColumnIfMissing(m, recurring, recurring.debtId);
            await repairDebtOrphans(this);
          }
          // A day close is kept at UTC midnight of its day, whatever the time
          // zone, not at the day's start at the offset of the session that
          // saved it: each moves to the nearest UTC midnight, which is its day
          // for any offset within 12 hours, and of two that land on one day
          // the later close stays.
          if (from < 64 &&
              _at(64) &&
              await _exists('table', dayCloses.actualTableName)) {
            await customStatement(
              'DELETE FROM day_closes WHERE EXISTS (SELECT 1 FROM day_closes o '
              'WHERE (o.day + 43200) / 86400 = (day_closes.day + 43200) / 86400 '
              'AND (o.closed_at > day_closes.closed_at OR '
              '(o.closed_at = day_closes.closed_at AND o.id > day_closes.id)))',
            );
            await customStatement(
              'UPDATE day_closes SET day = ((day + 43200) / 86400) * 86400',
            );
          }
          // Loan interest (audit PF-02/PF-03): a repayment's interest part, and
          // the Loan received and Loan interest categories. Existing
          // repayments keep a null interest part, read as all principal, so no
          // figure changes until the person says what was interest. Only the
          // two new categories are added: deleted seeded ones stay deleted.
          if (from < 65 && _at(65)) {
            await transaction(() async {
              await _addColumnIfMissing(
                m,
                transactions,
                transactions.interestPartMinor,
              );
              await _seedMissing(loanSeeds);
            });
          }
          // Which kind of space each entry belongs to (audit PF-09, LG-11):
          // every row of a database is its space's, and a database that never
          // recorded its kind is Personal (spaces made since record theirs in
          // becomeSpace). Personal's is written down where it was left unset,
          // nothing else changes, and the journal is posted again, since money
          // in that nobody named or filed no longer posts as income there.
          if (from < 66 && _at(66)) {
            await transaction(() async {
              await customStatement(
                'INSERT OR IGNORE INTO app_settings (key, value) VALUES (?, ?)',
                [spaceKindKey, jsonEncode(SpaceKind.personal.name)],
              );
              if (await spaceKind() == SpaceKind.personal) {
                await JournalRepository.markForRebuild(this);
              }
            });
          }
          // A payment recorded by hand can carry its interest part too. Null
          // for every payment kept so far: all principal, as before.
          if (from < 67 && _at(67)) {
            await transaction(() async {
              await _addColumnIfMissing(
                m,
                loanPayments,
                loanPayments.interestPartMinor,
              );
            });
          }
          // How a loan's rate is charged. Null for every loan kept so far,
          // read as reducing balance.
          if (from < 68 && _at(68)) {
            await transaction(() async {
              await _addColumnIfMissing(m, debts, debts.interestMethod);
            });
          }
          // Rates on savings, for estimates: a money market fund's yield and a
          // fixed deposit's terms. A new table, so nothing else changes.
          if (from < 69 && _at(69)) {
            await transaction(() async {
              if (!await _exists('table', accountRates.actualTableName)) {
                await m.createTable(accountRates);
              }
            });
          }
          // A shared space sends each account's rate with the account: a rate
          // set, changed or cleared marks its account changed. Triggers only,
          // so no row changes; safe to run twice.
          if (from < 70 && _at(70)) {
            await transaction(() async {
              if (await _exists('table', shareDirty.actualTableName)) {
                await createAccountRateShareTriggers(this);
              }
            });
          }
          // Consulting billing (doc 15 §B, §C, §F, approved 2026-12-14): one
          // step per group, each in a transaction, checked before each change
          // so it is safe to run twice, and nothing existing changed or
          // dropped.
          if (from < 71 && _at(71)) {
            await transaction(() => _addClients(m));
          }
          if (from < 72 && _at(72)) {
            await transaction(() => _addClientProjects(m));
          }
          if (from < 73 && _at(73)) {
            await transaction(() => _addBillingRates(m));
          }
          if (from < 74 && _at(74)) {
            await transaction(() => _addTimesheetColumns(m));
          }
          if (from < 75 && _at(75)) {
            await transaction(() => _addReimbursableExpenses(m));
          }
          if (from < 76 && _at(76)) {
            await transaction(() => _addInvoiceIssuance(m));
          }
          if (from < 77 && _at(77)) {
            await transaction(() => _addPaymentRecords(m));
          }
          if (from < 78 && _at(78)) {
            await transaction(() => _addFxSnapshots(m));
          }
          if (from < 79 && _at(79)) {
            await transaction(() => _addEtimsAndPackages(m));
          }
          if (from < 80 && _at(80)) {
            await transaction(() => _addBooksLinks(m));
          }
          if (from < 81 && _at(81)) {
            await transaction(() => _addLedgerControls(m));
          }
          if (from < 82 && _at(82)) {
            await transaction(_addJournalGuard);
          }
          if (from < 83 && _at(83)) {
            await transaction(seedBeggingCategory);
          }
          if (from < 84 && _at(84)) {
            await transaction(() => _addTaxKesColumns(m));
          }
          if (from < 85 && _at(85)) {
            await transaction(_guardNullMemoEntries);
          }
          if (from < 86 && _at(86)) {
            await transaction(() => _addTaxObligationAmendments(m));
          }
          if (from < 87 && _at(87)) {
            await transaction(() => _addFilingRatesAndCertificates(m));
          }
          if (from < 88 && _at(88)) {
            await transaction(() => _addVendors(m));
          }
          if (from < 89 && _at(89)) {
            await transaction(() => _addImports(m));
          }
          if (from < 90 && _at(90)) {
            await transaction(() => _addWorkTimes(m));
          }
          if (from < 91 && _at(91)) {
            await transaction(() => _addCategoryControls(m));
          }
          if (from < 92 && _at(92)) {
            await transaction(() => _addIntelligenceTables(m));
          }
          if (from < 93 && _at(93)) {
            await transaction(() => _createTablesIfMissing(m, [budgetMoves]));
          }
          if (from < 94 && _at(94)) {
            await transaction(
              () => _createTablesIfMissing(m, [budgetParts, budgetArchives]),
            );
          }
          if (from < 95 && _at(95)) {
            await transaction(
              () => _createTablesIfMissing(m, [budgetRollovers]),
            );
          }
          if (from < 96 && _at(96)) {
            await transaction(
              () => _addColumnIfMissing(
                m,
                saccoDetails,
                saccoDetails.sharesSetAt,
              ),
            );
          }
          // Fuliza is posted from evidence only, its daily charges on the
          // days they accrued (audit D1, D2, D6–D8): M-Pesa accounts are
          // posted again at the next sync. Earlier entries are reversed,
          // never deleted.
          if (from < 97 && _at(97)) {
            await transaction(
              () => customStatement(
                'INSERT INTO journal_dirty (account_id) SELECT id FROM '
                "accounts WHERE type = 'mpesa' AND id NOT IN "
                '(SELECT account_id FROM journal_dirty)',
              ),
            );
          }
          // A gap's answer belongs to its journal item, the transaction
          // whose balance it is in (audit B13): one new column, filled for
          // the answers kept so far from the end of their window.
          if (from < 98 && _at(98)) {
            await transaction(() async {
              await _addColumnIfMissing(
                m,
                reconciliationExceptions,
                reconciliationExceptions.checkpointId,
              );
              await customStatement(
                'UPDATE reconciliation_exceptions SET checkpoint_id = '
                '(SELECT t.id FROM transactions t WHERE t.account_id = '
                'reconciliation_exceptions.account_id AND t.occurred_at = '
                'reconciliation_exceptions.period_end AND '
                '(t.balance_after_minor IS NOT NULL OR '
                't.claimed_balance_minor IS NOT NULL) ORDER BY t.id DESC '
                'LIMIT 1) WHERE checkpoint_id IS NULL',
              );
            });
          }
          // What is done to balance corrections is kept for good (audits
          // B7, B9, B11). A confirmed gap's entry now names the correction
          // that confirmed it: accounts with corrections post again at the
          // next sync, the old entries reversed, never deleted.
          if (from < 99 && _at(99)) {
            await transaction(() async {
              await _createTablesIfMissing(m, [correctionTrail]);
              await _createIndexIfMissing(m, correctionTrailTransaction);
              await customStatement(
                'INSERT INTO journal_dirty (account_id) SELECT DISTINCT '
                "account_id FROM transactions WHERE kind = 'correction' AND "
                'account_id NOT IN (SELECT account_id FROM journal_dirty)',
              );
            });
          }
          // How each own-transfer pair was proven (audits C1, C8): pairs
          // kept so far are legacy, none unpaired, a guess among them still
          // asked about. What the person deleted, so a rescan never brings
          // it back (A13), from what Recently deleted keeps. And the rules
          // the money tables keep themselves (T1), on new writes only.
          if (from < 100 && _at(100)) {
            await transaction(() => _addEvidenceAndTombstones(m));
          }
          // A savings rise nobody explained is not interest until the
          // person says so (E1, E2, DB-25); a hand loan repayment names
          // the transaction that carried it (DB-1, DB-2); more rules the
          // money tables keep themselves (DB-10, DB-36); the empty tables
          // later consolidation builds on (doc 20 §5); and calendar
          // colours. Nothing stored changes meaning.
          if (from < 101 && _at(101)) {
            await transaction(() => _addLinksAndFoundations(m));
          }
          // Phase D (doc 20 §5, §6): money facts move into the structure
          // that owns them. Nothing is dropped, deleted or edited: rows are
          // added, copied or derived, and the old tables and settings stay.
          if (from < 102 && _at(102)) {
            await transaction(() => _consolidatePhaseD(m));
          }
          // Phase D, second part (doc 20 §5, §6): loans post per loan, a
          // claim on money is one allocation, evidence is one record, and
          // observations leave the rows they were printed on. Nothing is
          // dropped: the old tables and columns stay, still written or
          // frozen.
          if (from < 103 && _at(103)) {
            await transaction(() => _consolidatePhaseD2(m));
          }
          // Audit FZ-1: Fuliza owed can have an open item, for an amount
          // the person says differs from the records, which the item keeps.
          // The table is rebuilt for its new rule; every row is kept.
          if (from < 104 && _at(104)) {
            await transaction(() => _fulizaItems(m));
          }
          // Phase 1, NW-1 (D-4): borrowing no debt holds can have an item
          // ("Is this one of your debts?"). The table is rebuilt for its
          // new rule; every row is kept.
          if (from < 108 && _at(108)) {
            await transaction(() => _borrowingItems(m));
          }
          // Phase 1, S3 (D-10): payments placed on bills. A new table;
          // nothing stored changes.
          if (from < 109 && _at(109)) {
            await transaction(() async {
              await _createTablesIfMissing(m, [billAllocations]);
              for (final index in [
                billAllocationsTransaction,
                billAllocationsRecurring,
                billAllocationsItem,
              ]) {
                await _createIndexIfMissing(m, index);
              }
            });
          }
          // Phase 1, S4 (D-10, D-12): who deleted a transaction and from
          // where, when it was put back, each edit's earlier values, and a
          // tombstone that can be cut down to what stops reimport. Columns
          // and a table added; tombstones rebuilt with every row kept.
          if (from < 110 && _at(110)) {
            await transaction(() => _deletionLifecycle(m));
          }
          // Phase 1, S5 and S6 (D-10): message rules, with the notice
          // formats remembered so far copied in (the setting stays); and
          // balance observations rebuilt to keep a balance enquiry's
          // balance with no transaction, every row kept.
          if (from < 111 && _at(111)) {
            await transaction(() => _messageRules(m));
          }
          // Phase 2 (D-15, D-17, D-19): the day a one-off was ticked paid,
          // the account a waiting message came in on, and the kept enquiry
          // a gap's answer is for. Columns added; nothing else changes.
          if (from < 112 && _at(112)) {
            await transaction(() => _phase2Columns(m));
          }
          // Phase 3 (D-22): who owns each account identity, why a row is
          // in its space, each rate with the day it took effect (one from
          // each rate kept before), and what a kept figure measures.
          // Tables and columns added; every row kept.
          if (from < 113 && _at(113)) {
            await transaction(() => _phase3Schema(m));
          }
          // Hardening (D-29): a record of each move between spaces, and
          // whether an account's transactions are all where its owner
          // says. Table and column added; every row kept, every owner
          // `placed`.
          if (from < 114 && _at(114)) {
            await transaction(() => _hardeningSchema(m));
          }
          // HX-40: goals kept aside and carried arrears in their tables
          // alone. No table or column changes; a setting leaves only once
          // its table holds the same.
          if (from < 115 && _at(115)) {
            await transaction(_retireSettingCopies);
          }
          // Rates, own rates, own-move answers and dismissed matches in
          // their tables alone, as version 115 did for two others. No table
          // or column changes.
          if (from < 116 && _at(116)) {
            await transaction(_retireRateAndAnswerCopies);
          }
          // Moves keep what the original and its copy held, and how the
          // person settled one that could not finish (D-41). Two empty
          // columns; no row is rewritten.
          if (from < 117 &&
              _at(117) &&
              await _exists('table', spaceMoves.actualTableName)) {
            await _addColumnIfMissing(m, spaceMoves, spaceMoves.fingerprint);
            await _addColumnIfMissing(m, spaceMoves, spaceMoves.resolution);
          }
          // Plain English names: the seeded giving category, unless renamed.
          if (from < 17 && _at(17)) {
            await customStatement(
              "UPDATE categories SET name = 'Church, giving and fundraisers' "
              "WHERE key = 'giving' AND name = 'Church, giving and harambee' "
              'AND NOT EXISTS (SELECT 1 FROM categories '
              "WHERE name = 'Church, giving and fundraisers')",
            );
          }
        });
      } on Object catch (e) {
        upgradeGuard?.failed(from: from, to: to, step: _upgradeStep, error: e);
        rethrow;
      }
    },
    beforeOpen: (details) async {
      // Opened and migrated, as far as startup is concerned.
      StartupTimeline.mark('database open');
      await customStatement('PRAGMA foreign_keys = ON');
      // The journal starts from every existing record, and version 35's
      // posting rules repost what version 34 posted.
      if (details.hadUpgrade && (details.versionBefore ?? 0) < 35) {
        await JournalRepository.backfill(this);
      }
      await upgradeGuard?.opened(this, details);
    },
  );

  /// Version 104 (audit FZ-1): [reconciliationItems] rebuilt to allow a
  /// `fuliza` subject, with [ReconciliationItems.statedMinor] added. Every
  /// row and its index are kept. Skipped when the table already allows it,
  /// as one made at version 101 or later by this app does.
  Future<void> _fulizaItems(Migrator m) async {
    final sql = await customSelect(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = "
      "'reconciliation_items'",
    ).map((r) => r.read<String>('sql')).getSingleOrNull();
    if (sql == null || sql.contains("'fuliza'")) return;
    final hasStated = await customSelect(
      "SELECT 1 FROM pragma_table_info('reconciliation_items') "
      "WHERE name = 'stated_minor'",
    ).get();
    await m.alterTable(
      TableMigration(
        reconciliationItems,
        newColumns: [if (hasStated.isEmpty) reconciliationItems.statedMinor],
      ),
    );
  }

  /// Version 108 (NW-1): [reconciliationItems] rebuilt to allow a
  /// `borrowing` subject. Every row and its index are kept. Skipped when
  /// the table already allows it, as one made or rebuilt by this app at
  /// version 108 does.
  Future<void> _borrowingItems(Migrator m) async {
    final sql = await customSelect(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = "
      "'reconciliation_items'",
    ).map((r) => r.read<String>('sql')).getSingleOrNull();
    if (sql == null || sql.contains("'borrowing'")) return;
    await m.alterTable(TableMigration(reconciliationItems));
  }

  /// Version 112 (Phase 2; D-15, D-17, D-19). Safe to run more than once:
  /// [budgetItems] gains `paid_on`, [reviewItems] `account_id` and
  /// [reconciliationExceptions] `observation_id`, each null on every row,
  /// so a one-off ticked before counts on its month's last day and a
  /// waiting message fits only a rule for its whole institution.
  Future<void> _phase2Columns(Migrator m) async {
    for (final (table, column)
        in <(TableInfo<Table, Object?>, GeneratedColumn<Object>)>[
          (budgetItems, budgetItems.paidOn),
          (reviewItems, reviewItems.accountId),
          (reconciliationExceptions, reconciliationExceptions.observationId),
        ]) {
      if (await _exists('table', table.actualTableName)) {
        await _addColumnIfMissing(m, table, column);
      }
    }
  }

  /// Version 114 (D-29). Safe to run more than once: [spaceMoves] created
  /// and [accountOwners] gains `placement` (`placed` on every row).
  /// Version 115 (HX-40): goals kept aside and carried arrears, kept in
  /// `kept_aside_goals` and `carried_arrears` since version 102 and in the
  /// settings beside them, are kept in the tables alone. Each setting first
  /// gives its table what the table lacks, as version 102 did, never
  /// replacing a row. It is then removed only if the table and the setting,
  /// read as the app read them, now say the same; one that differs stays
  /// where it is, unread, and the table is what the app goes by. An entry
  /// the app could not read is never dropped: when all the rest is in the
  /// table, the setting keeps those entries alone; when nothing else is in
  /// it, it stays as it is. What stays is named, without values, under
  /// [upgradeLeftoversKey]. Safe to run again.
  Future<void> _retireSettingCopies() async {
    final settings = DriftAppSettingsRepository(this);

    const keptKey = LedgerAnswers.keptAsideKey;
    final keptJson = await settings.readJson(keptKey);
    final goals = keptJson?['goals'];
    if (keptJson == null) {
      if (await _hasSetting(keptKey)) await _keptBack(keptKey, _unparsable);
    } else if (goals != null && goals is! Map) {
      await _keptBack(keptKey, _unparsable);
    } else {
      // As KeptAsideSettings.fromJson leaves them out.
      final unread = <String, Object?>{
        if (goals is Map)
          for (final MapEntry(:key, :value) in goals.entries)
            if (int.tryParse('$key') == null || value is! Map) '$key': value,
      };
      final fromSetting = KeptAsideSettings.fromJson(keptJson).byGoal;
      for (final MapEntry(key: id, value: k) in fromSetting.entries) {
        await into(keptAsideGoals).insert(
          KeptAsideGoalsCompanion.insert(
            goalId: Value(id),
            gapMinor: Value(k.gapMinor),
            seenDipMinor: Value(k.seenDipMinor),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
      if (fromSetting.isEmpty && unread.isNotEmpty) {
        await _keptBack(keptKey, _unparsable);
      } else {
        final inTable = (await LedgerAnswers.keptAside(this)).byGoal;
        final same =
            inTable.length == fromSetting.length &&
            fromSetting.entries.every(
              (e) =>
                  inTable[e.key]?.gapMinor == e.value.gapMinor &&
                  inTable[e.key]?.seenDipMinor == e.value.seenDipMinor,
            );
        if (!same) {
          await _keptBack(keptKey, _conflict);
        } else if (unread.isEmpty) {
          await _removeSetting(keptKey);
        } else {
          await settings.writeJson(keptKey, {...keptJson, 'goals': unread});
          await _keptBack(keptKey, _unparsable);
        }
      }
    }

    const arrearsKey = DriftPlanRepository.carriedArrearsKey;
    final arrearsRow = await (select(
      appSettings,
    )..where((s) => s.key.equals(arrearsKey))).getSingleOrNull();
    if (arrearsRow != null) {
      final decoded = _decode(arrearsRow.value);
      final fromSetting = <CarriedArrear>[];
      final unread = <Object?>[];
      for (final json in decoded is List ? decoded : const []) {
        if (CarriedArrear.fromJson(json) case final a?) {
          fromSetting.add(a);
        } else {
          unread.add(json);
        }
      }
      if (decoded is! List || (fromSetting.isEmpty && unread.isNotEmpty)) {
        await _keptBack(arrearsKey, _unparsable);
      } else {
        if (fromSetting.isNotEmpty &&
            (await select(carriedArrears).get()).isEmpty) {
          await writeCarriedArrears(this, fromSetting);
        }
        final inTable = await DriftPlanRepository(this).carriedArrears();
        String text(List<CarriedArrear> list) =>
            jsonEncode([for (final a in list) a.toJson()]);
        if (text(inTable) != text(fromSetting)) {
          await _keptBack(arrearsKey, _conflict);
        } else if (unread.isEmpty) {
          await _removeSetting(arrearsKey);
        } else {
          await _writeSetting(arrearsKey, jsonEncode(unread));
          await _keptBack(arrearsKey, _unparsable);
        }
      }
    }
  }

  /// Version 116: each day's rates (`rate_snapshots`), the latest rates
  /// (`currency.rates`), the person's own rates (in `currency.settings`),
  /// own-move answers (`ledger.ownMoveAnswers`) and dismissed matches
  /// (`plan.notSamePayment`, `debts.notSameRepayment`), kept in their
  /// tables since version 102 and written beside them since, are kept in
  /// the tables alone. As in version 115, each first gives its table what
  /// the table lacks, never replacing a row, and leaves only if the table
  /// then says the same, read as the app read it; one that differs stays,
  /// unread. A day whose rates are partly kept gets the currencies it
  /// lacks, when kept against the same base. A day's snapshot leaves on its
  /// own; own rates leave `currency.settings`, whose other values stay, and
  /// must be against the base it names. Rates the store cannot hold
  /// exactly, and entries the app could not read, are never dropped: the
  /// setting or snapshot keeps them (the unread entries alone, when all the
  /// rest is in the table), named without values under
  /// [upgradeLeftoversKey]. Safe to run again.
  Future<void> _retireRateAndAnswerCopies() async {
    final settings = DriftAppSettingsRepository(this);

    final snapshots = <String, (ExchangeRates, {bool unread})>{};
    final snapshotRows = await _exists('table', rateSnapshots.actualTableName)
        ? await select(rateSnapshots).get()
        : const <RateSnapshotRecord>[];
    const snapshotName = 'rate_snapshots';
    for (final row in snapshotRows) {
      final day = _dayOf(row.day);
      final json = switch (_decode(row.rates)) {
        final Map<String, Object?> json => json,
        _ => null,
      };
      final saved = json == null ? null : ExchangeRates.fromSaved(json);
      if (day == null || json == null || saved == null) {
        await _keptBack(snapshotName, _unparsable);
        continue;
      }
      await RateStore.completeDay(this, day, saved);
      snapshots[row.day] = (saved, unread: _dropsRates(json));
    }
    if (snapshots.isNotEmpty) {
      final kept = {
        for (final d in (await RateStore.days(this)).days)
          d.day.toString(): d.rates,
      };
      for (final MapEntry(key: day, value: (saved, :unread))
          in snapshots.entries) {
        final reason = _whyRatesStay(kept[day], saved, unread: unread);
        if (reason == null) {
          await (delete(rateSnapshots)..where((r) => r.day.equals(day))).go();
        } else {
          await _keptBack(snapshotName, reason);
        }
      }
    }

    if (await settings.readJson(currencyRatesKey) case final json?) {
      if (ExchangeRates.fromSaved(json) case final saved?) {
        final hasLatest =
            await (selectOnly(datedRates)
                  ..addColumns([datedRates.id])
                  ..where(datedRates.kind.equals('latest'))
                  ..limit(1))
                .getSingleOrNull();
        if (hasLatest == null) await RateStore.copyLatest(this, saved);
        final reason = _whyRatesStay(
          await RateStore.latest(this),
          saved,
          unread: _dropsRates(json),
        );
        if (reason == null) {
          await _removeSetting(currencyRatesKey);
        } else {
          await _keptBack(currencyRatesKey, reason);
        }
      } else {
        await _keptBack(currencyRatesKey, _unparsable);
      }
    } else if (await _hasSetting(currencyRatesKey)) {
      await _keptBack(currencyRatesKey, _unparsable);
    }

    final currency = await settings.readJson(currencySettingsKey);
    if (currency != null && currency.containsKey('ownRates')) {
      const name = '$currencySettingsKey ownRates';
      final base = savedBaseCurrency(currency);
      final raw = currency['ownRates'];
      // As savedOwnRates reads them, less any the store cannot hold.
      final saved = <String, double>{};
      final unread = <String, Object?>{};
      final why = <String>{};
      final entries = raw is Map
          ? raw.entries
          : const <MapEntry<Object?, Object?>>[];
      for (final MapEntry(:key, :value) in entries) {
        if (key is String && value is num && value > 0) {
          if (RateStore.unstorable({key: value.toDouble()})) {
            unread[key] = value;
            why.add(_unstorable);
          } else {
            saved[key] = value.toDouble();
          }
        } else {
          unread['$key'] = value;
          why.add(_unparsable);
        }
      }
      if (raw != null && raw is! Map) {
        await _keptBack(name, _unparsable);
      } else if (saved.isEmpty && unread.isNotEmpty) {
        for (final w in why) {
          await _keptBack(name, w);
        }
      } else {
        if (saved.isNotEmpty && (await select(ownRates).get()).isEmpty) {
          await RateStore.setOwn(this, base, saved);
        }
        // The same rates against the same base: a rate kept against
        // another base is another rate.
        final kept = await select(ownRates).get();
        final same =
            kept.length == saved.length &&
            kept.every(
              (r) =>
                  r.base == base &&
                  switch (saved[r.currency]) {
                    final double rate =>
                      ExactRate(r.rateNumerator, r.rateDenominator) ==
                          ExactRate.of(rate),
                    null => false,
                  },
            );
        if (!same) {
          await _keptBack(name, _conflict);
        } else {
          await settings.writeJson(currencySettingsKey, {
            for (final MapEntry(:key, :value) in currency.entries)
              if (key != 'ownRates') key: value,
            if (unread.isNotEmpty) 'ownRates': unread,
          });
          for (final w in why) {
            await _keptBack(name, w);
          }
        }
      }
    }

    if (await settings.readJson(ownMoveAnswersKey) case final json?) {
      final saved = {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is bool) key: value,
      };
      final unread = {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is! bool) key: value,
      };
      if (saved.isEmpty && unread.isNotEmpty) {
        await _keptBack(ownMoveAnswersKey, _unparsable);
      } else {
        for (final MapEntry(key: sender, value: yes) in saved.entries) {
          await into(ownMoveAnswers).insert(
            OwnMoveAnswersCompanion.insert(senderKey: sender, yes: yes),
            mode: InsertMode.insertOrIgnore,
          );
        }
        final kept = await readOwnMoveAnswers(this);
        if (kept.length != saved.length ||
            !saved.entries.every((e) => kept[e.key] == e.value)) {
          await _keptBack(ownMoveAnswersKey, _conflict);
        } else if (unread.isEmpty) {
          await _removeSetting(ownMoveAnswersKey);
        } else {
          await settings.writeJson(ownMoveAnswersKey, unread);
          await _keptBack(ownMoveAnswersKey, _unparsable);
        }
      }
    } else if (await _hasSetting(ownMoveAnswersKey)) {
      await _keptBack(ownMoveAnswersKey, _unparsable);
    }

    for (final (kind, key) in [
      (LedgerAnswers.planPayment, LedgerAnswers.notSamePaymentKey),
      (LedgerAnswers.handRepayment, LedgerAnswers.notSameRepaymentKey),
    ]) {
      final json = await settings.readJson(key);
      final pairs = json?['pairs'];
      if (json == null) {
        if (await _hasSetting(key)) await _keptBack(key, _unparsable);
        continue;
      }
      if (pairs != null && pairs is! List) {
        await _keptBack(key, _unparsable);
        continue;
      }
      (int, int)? pairOf(Object? p) => p is String
          ? switch (p.split(':')) {
              [final a, final b] => switch ((
                int.tryParse(a),
                int.tryParse(b),
              )) {
                (final r?, final t?) => (r, t),
                _ => null,
              },
              _ => null,
            }
          : null;
      final list = pairs is List ? pairs : const <Object?>[];
      final saved = <(int, int)>{for (final p in list) ?pairOf(p)};
      final unread = [
        for (final p in list)
          if (pairOf(p) == null) p,
      ];
      if (saved.isEmpty && unread.isNotEmpty) {
        await _keptBack(key, _unparsable);
        continue;
      }
      for (final (r, t) in saved) {
        await into(dismissedMatches).insert(
          DismissedMatchesCompanion.insert(
            kind: kind,
            recordId: r,
            transactionId: t,
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
      final kept = (await LedgerAnswers.dismissed(this, kind)).toSet();
      if (kept.length != saved.length || !kept.containsAll(saved)) {
        await _keptBack(key, _conflict);
      } else if (unread.isEmpty) {
        await _removeSetting(key);
      } else {
        await settings.writeJson(key, {...json, 'pairs': unread});
        await _keptBack(key, _unparsable);
      }
    }
  }

  /// Why saved rates must stay beside the store's [kept]: null when the
  /// store keeps them all ([RateStore.keeps]).
  static String? _whyRatesStay(
    ExchangeRates? kept,
    ExchangeRates saved, {
    required bool unread,
  }) {
    if (unread) return _unparsable;
    if (RateStore.keeps(kept, saved)) return null;
    return RateStore.unstorable(saved.rates) ? _unstorable : _conflict;
  }

  /// Whether saved rates [json] hold a rate [ExchangeRates.fromJson] leaves
  /// out: not a currency code with a positive number.
  static bool _dropsRates(Map<String, Object?> json) =>
      switch (json['rates'] ?? json['conversion_rates']) {
        final Map<Object?, Object?> rates => rates.entries.any(
          (e) => !(e.key is String && e.value is num && (e.value! as num) > 0),
        ),
        _ => false,
      };

  // Why a setting stayed after an upgrade step, for [upgradeLeftoversKey].
  static const _conflict = 'conflict';
  static const _unparsable = 'unparsable';
  static const _unstorable = 'unstorable';

  /// Names [name] under [upgradeLeftoversKey] as kept for [why]: the
  /// setting (or table) name and the reason, never a value.
  Future<void> _keptBack(String name, String why) async {
    final row = await (select(
      appSettings,
    )..where((s) => s.key.equals(upgradeLeftoversKey))).getSingleOrNull();
    final names = upgradeLeftovers(row?.value);
    if (!names.add('$name: $why')) return;
    await _writeSetting(
      upgradeLeftoversKey,
      jsonEncode({'kept': names.toList()..sort()}),
    );
  }

  Future<bool> _hasSetting(String key) async =>
      await (select(
        appSettings,
      )..where((s) => s.key.equals(key))).getSingleOrNull() !=
      null;

  Future<void> _writeSetting(String key, String value) => into(
    appSettings,
  ).insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));

  static CalendarDate? _dayOf(String text) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    return m == null
        ? null
        : CalendarDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  Future<void> _removeSetting(String key) =>
      (delete(appSettings)..where((s) => s.key.equals(key))).go();

  Future<void> _hardeningSchema(Migrator m) async {
    await _createTablesIfMissing(m, [spaceMoves]);
    await _createIndexIfMissing(m, spaceMovesState);
    if (await _exists('table', accountOwners.actualTableName)) {
      await _addColumnIfMissing(m, accountOwners, accountOwners.placement);
    }
  }

  /// Version 113 (Phase 3, D-22). Safe to run more than once:
  /// [accountOwners] and [accountRateHistory] created, the history given
  /// one `existing` row per [accountRates] row as of its `rate_set_at`
  /// (once), [transactions] gains `route_source` (null on every row) and
  /// [balanceObservations] `measure` (`balance` on every row).
  Future<void> _phase3Schema(Migrator m) async {
    await _createTablesIfMissing(m, [accountOwners, accountRateHistory]);
    await _createIndexIfMissing(m, accountOwnersIdentity);
    await _createIndexIfMissing(m, accountRateHistoryAccount);
    if (await _exists('table', transactions.actualTableName)) {
      await _addColumnIfMissing(m, transactions, transactions.routeSource);
    }
    if (await _exists('table', balanceObservations.actualTableName)) {
      await _addColumnIfMissing(
        m,
        balanceObservations,
        balanceObservations.measure,
      );
    }
    if (await _exists('table', accountRates.actualTableName)) {
      await customStatement(
        'INSERT INTO account_rate_history (account_id, rate_basis_points, '
        'effective_from, source, recorded_at) SELECT r.account_id, '
        "r.rate_basis_points, r.rate_set_at, 'existing', r.rate_set_at FROM "
        'account_rates r WHERE NOT EXISTS (SELECT 1 FROM '
        'account_rate_history h WHERE h.account_id = r.account_id AND '
        'h.effective_from = r.rate_set_at)',
      );
    }
  }

  /// Version 111 (Phase 1, S5, S6). Safe to run more than once:
  /// [messageRules] created, each notice format in the
  /// `review_notice_formats` setting copied in as a rule once (the setting
  /// is left as it was), [reviewItems] gains its rule, and
  /// [balanceObservations] is rebuilt to allow `enquiry` with a message
  /// hash, every row and index kept. Skipped where already done.
  Future<void> _messageRules(Migrator m) async {
    await _createTablesIfMissing(m, [messageRules]);
    await _createIndexIfMissing(m, messageRulesInstitution);
    if (await _exists('table', reviewItems.actualTableName)) {
      await _addColumnIfMissing(m, reviewItems, reviewItems.ruleId);
    }
    if (await _exists('table', appSettings.actualTableName)) {
      await customStatement(
        'INSERT INTO message_rules (institution_id, kind, fingerprint, '
        'action, enabled, created_at, match_count) SELECT i.key, '
        "'other', f.value, 'set_aside', 1, "
        "CAST(strftime('%s', 'now') AS INTEGER), 0 FROM app_settings s, "
        'json_each(s.value) i, json_each(i.value) f WHERE s.key = '
        "'review_notice_formats' AND json_valid(s.value) AND "
        "json_type(s.value) = 'object' AND i.type = 'array' AND f.type = "
        "'text' AND NOT EXISTS (SELECT 1 FROM message_rules r WHERE "
        'r.institution_id = i.key AND r.fingerprint = f.value)',
      );
    }
    await _setAsideByFormats();
    final sql = await customSelect(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = "
      "'balance_observations'",
    ).map((r) => r.read<String>('sql')).getSingleOrNull();
    if (sql == null || sql.contains("'enquiry'")) return;
    // The table is rebuilt from today's definition: a column added after
    // version 111 (measure, version 113) is new here too.
    final hasMeasure = await customSelect(
      "SELECT 1 FROM pragma_table_info('balance_observations') "
      "WHERE name = 'measure'",
    ).get();
    await m.alterTable(
      TableMigration(
        balanceObservations,
        newColumns: [
          balanceObservations.messageHash,
          if (hasMeasure.isEmpty) balanceObservations.measure,
        ],
      ),
    );
  }

  /// The messages waiting that a format copied in as a rule sets aside
  /// (version 111) get that rule, as before they were set aside by it with
  /// no record of which; each rule counts them. Messages a reader read,
  /// waiting for their line or Pochi, never are.
  Future<void> _setAsideByFormats() async {
    final rules = await customSelect(
      'SELECT id, institution_id, fingerprint FROM message_rules WHERE '
      'fingerprint IS NOT NULL',
    ).get();
    if (rules.isEmpty) return;
    final byInstitution = <String, Map<String, int>>{};
    for (final r in rules) {
      (byInstitution[r.read<String>('institution_id')] ??= {})[r.read<String>(
        'fingerprint',
      )] = r.read<int>(
        'id',
      );
    }
    final waiting = await customSelect(
      'SELECT id, institution_id, body FROM review_items WHERE resolved_at '
      'IS NULL AND rule_id IS NULL AND body IS NOT NULL AND reason NOT IN '
      '(?, ?)',
      variables: [
        Variable.withString(whichLineReason),
        Variable.withString(pochiAskReason),
      ],
    ).get();
    final counts = <int, int>{};
    for (final w in waiting) {
      final format = noticeFormat(w.read<String>('body'));
      final rule = byInstitution[w.read<String>('institution_id')]?[format];
      if (rule == null) continue;
      await customStatement(
        'UPDATE review_items SET rule_id = ? WHERE id = ?',
        [rule, w.read<int>('id')],
      );
      counts[rule] = (counts[rule] ?? 0) + 1;
    }
    for (final MapEntry(key: rule, value: n) in counts.entries) {
      await customStatement(
        'UPDATE message_rules SET match_count = match_count + ? WHERE id = ?',
        [n, rule],
      );
    }
  }

  /// Version 110 (Phase 1, S4). Safe to run more than once; nothing
  /// stored changes meaning: [deletedTransactions] gains who deleted, from
  /// where and when put back; [transactionVersions] is created; and
  /// [tombstones] is rebuilt so a purged one can drop its amount and way
  /// (D-12), every row and index kept. Skipped where already done.
  Future<void> _deletionLifecycle(Migrator m) async {
    if (await _exists('table', deletedTransactions.actualTableName)) {
      for (final column in [
        deletedTransactions.deletedBy,
        deletedTransactions.source,
        deletedTransactions.restoredAt,
      ]) {
        await _addColumnIfMissing(m, deletedTransactions, column);
      }
    }
    await _createTablesIfMissing(m, [transactionVersions]);
    await _createIndexIfMissing(m, transactionVersionsTransaction);
    final sql = await customSelect(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = "
      "'tombstones'",
    ).map((r) => r.read<String>('sql')).getSingleOrNull();
    if (sql == null || sql.contains('purged_at')) return;
    await m.alterTable(
      TableMigration(tombstones, newColumns: [tombstones.purgedAt]),
    );
    // Its evidence triggers go with the old table.
    if (await _exists('table', evidence.actualTableName)) {
      await createEvidenceTriggers(this);
    }
  }

  /// Version 100: [transferEvidence] filled with every pair stored so far
  /// as [PairEvidence.legacy], [tombstones] from what Recently deleted
  /// keeps, and [createIntegrityTriggers] (with Plan's rules: one
  /// Uncategorised snapshot a month, one live payment per bill and due
  /// date, one per matched transaction). Nothing stored changes. Safe to
  /// run more than once.
  Future<void> _addEvidenceAndTombstones(Migrator m) async {
    await _createTablesIfMissing(m, [transferEvidence, tombstones]);
    for (final index in [
      tombstonesMessage,
      tombstonesTwin,
      tombstonesReceipt,
      transactionsTransferPair,
    ]) {
      await _createIndexIfMissing(m, index);
    }
    await customStatement(
      'INSERT OR IGNORE INTO transfer_evidence (outflow_id, inflow_id, '
      "evidence, recorded_at) SELECT o.id, i.id, 'legacy', "
      "CAST(strftime('%s', 'now') AS INTEGER) FROM transactions o JOIN "
      'transactions i ON i.id = o.transfer_pair_id AND i.transfer_pair_id = '
      "o.id WHERE o.direction = 'outflow' AND i.direction = 'inflow'",
    );
    String field(String name) => "json_extract(snapshot, '\$.row.$name')";
    await customStatement(
      'INSERT OR IGNORE INTO tombstones (transaction_id, account_id, '
      'message_hash, twin_message_hash, receipt_no, amount_minor, '
      'direction, kind, occurred_at, deleted_at) SELECT transaction_id, '
      "${field('accountId')}, ${field('messageHash')}, "
      "${field('twinMessageHash')}, ${field('receiptNo')}, "
      "${field('amountMinor')}, ${field('direction')}, ${field('kind')}, "
      'occurred_at, deleted_at FROM deleted_transactions WHERE '
      "json_valid(snapshot) AND ${field('source')} <> 'manual' AND "
      "${field('accountId')} IS NOT NULL AND "
      "${field('amountMinor')} IS NOT NULL AND ${field('direction')} IS NOT "
      "NULL AND (${field('messageHash')} IS NOT NULL OR "
      "${field('twinMessageHash')} IS NOT NULL OR "
      "TRIM(COALESCE(${field('receiptNo')}, '')) <> '')",
    );
    await createIntegrityTriggers(this);
  }

  /// Version 101. Safe to run more than once; nothing stored changes
  /// meaning:
  ///
  /// - `savings_readings.gap_is_interest` becomes nullable (null: nobody
  ///   said) by a rebuild that copies every row exactly as stored, so a
  ///   reading kept before keeps its answer. Skipped when the column is
  ///   already nullable.
  /// - `loan_payments.transaction_id`, filled only where exactly one
  ///   transaction on the same loan, of the same amount and on the same
  ///   local day, could be the hand record's, and that transaction could be
  ///   no other hand record's: the rule the Debts register already merged
  ///   them by (D9). An interest part typed on the hand record moves to
  ///   that transaction only when the transaction has none.
  /// - `recurring.colour` and `hour_entries.colour`.
  /// - `quick_records.lent_loan_id` (DB-33), empty: nothing is backfilled.
  /// - [moneyAllocations], [pendingSettlements], [balanceObservations] and
  ///   [reconciliationItems], empty.
  /// - The triggers of [createVersion101Triggers], on new writes only.
  Future<void> _addLinksAndFoundations(Migrator m) async {
    if (await _exists('table', savingsReadings.actualTableName)) {
      final notNull = await customSelect(
        "SELECT \"notnull\" AS n FROM pragma_table_info('savings_readings') "
        "WHERE name = 'gap_is_interest'",
      ).map((r) => r.read<int>('n')).getSingleOrNull();
      if (notNull == 1) await m.alterTable(TableMigration(savingsReadings));
    }
    await _addColumnIfMissing(m, loanPayments, loanPayments.transactionId);
    await _addColumnIfMissing(m, recurring, recurring.colour);
    await _addColumnIfMissing(m, hourEntries, hourEntries.colour);
    await _addColumnIfMissing(m, quickRecords, quickRecords.lentLoanId);
    await _createTablesIfMissing(m, [
      moneyAllocations,
      pendingSettlements,
      balanceObservations,
      reconciliationItems,
    ]);
    for (final index in [
      moneyAllocationsTransaction,
      moneyAllocationsTarget,
      balanceObservationsAccount,
      balanceObservationsDebt,
      reconciliationItemsSubject,
    ]) {
      await _createIndexIfMissing(m, index);
    }
    // Links made before the triggers exist, so the backfill is not refused
    // by its own rules.
    await customStatement(backfillHandRepaymentLinksSql);
    await customStatement(moveHandInterestToLinkedSql);
    await createVersion101Triggers(this);
  }

  /// Version 102, Phase D. Safe to run more than once:
  ///
  /// - D6 (DB-31): withholding posted as a tax expense before DB-31 moves
  ///   to the Withholding tax credit by a dated correction in the open
  ///   month ([moveLegacyWithholdingToCredit]); closed and filed months
  ///   are never written into.
  /// - D4 (DB-42, DB-43, C7): money facts held in settings blobs copied
  ///   into tables of their own ([_copySettingsIntoTables]). The settings
  ///   stay and are still written for one release.
  /// - D5 (DB-25): each savings pocket's typed balance that showed a gap
  ///   becomes a [reconciliationItems] row, resolved (interest,
  ///   correction or opening, by evidence or the person) or open where
  ///   nobody has said whether a rise was interest
  ///   ([backfillSavingsItems]). The interest and correction entries are
  ///   not touched: no figure moves.
  Future<void> _consolidatePhaseD(Migrator m) async {
    await moveLegacyWithholdingToCredit(this);
    await _createTablesIfMissing(m, [
      datedRates,
      ownRates,
      ownMoveAnswers,
      carriedArrears,
      keptAsideGoals,
      dismissedMatches,
    ]);
    await _createIndexIfMissing(m, datedRatesKey);
    await _copySettingsIntoTables();
    await backfillSavingsItems(this);
  }

  /// Version 103, Phase D (second part). Safe to run more than once:
  ///
  /// - D2 (DB-1, DB-28–30, D14): each loan repayment recorded by hand
  ///   becomes a [moneyAllocations] row, to the transaction that carried it
  ///   or to money from outside the app, kept in step by the triggers of
  ///   [createVersion103Triggers]; each debt's stated balance becomes a
  ///   [balanceObservations] row. The journal posts each loan's opening at
  ///   its next sync; the accounts of loan transactions are marked so it
  ///   does at once, with Borrowed before the records.
  /// - D3 (DB-3, DB-5–7): every invoice payment has a `kind` (a payment
  ///   written without one is a payment), and each record that claims
  ///   money from a transaction (a sale payment, a quick record, a live
  ///   invoice payment, a receipt outside an invoice) claims it through
  ///   one [moneyAllocations] row, in that order and by id, as far as the
  ///   transaction holds. A claim that does not fit is left as it is and
  ///   still counts from its own row, so no figure moves.
  /// - D8 (DB-37, E5): each transaction's checkpoint balance (printed:
  ///   `message`; read or typed while checking: `typed`) is copied into
  ///   [balanceObservations] for its account, and kept in step by
  ///   triggers. The columns stay, and are still what the journal and the
  ///   balance check read.
  /// - D1 (DB-41, A13, C1): [evidence], made here, holds every row of
  ///   the five tables it folds (set-aside messages, moved transactions,
  ///   tombstones, Recently deleted and declined transfers), which stay
  ///   and are still written; triggers keep it in step with them.
  Future<void> _consolidatePhaseD2(Migrator m) async {
    await _createTablesIfMissing(m, [evidence]);
    for (final index in [
      evidenceMessage,
      evidenceTwin,
      evidenceKindTransaction,
      evidenceReceipt,
    ]) {
      await _createIndexIfMissing(m, index);
    }
    for (final sql in foldIntoEvidenceSql) {
      await customStatement(sql);
    }
    await createEvidenceTriggers(this);
    await customStatement(observeCheckpointsSql('1'));
    await createCheckpointTriggers(this);
    // Before the triggers, which would allocate on the change of kind.
    await customStatement(
      "UPDATE invoice_payments SET kind = 'payment' WHERE kind IS NULL",
    );
    await createVersion103Triggers(this);
    await customStatement(allocateLoanPaymentsSql('1'));
    for (final claim in claimTables) {
      for (final row in await customSelect(
        'SELECT id FROM ${claim.table} WHERE transaction_id IS NOT NULL '
        'ORDER BY id',
      ).get()) {
        await customStatement(
          allocateClaimSql(claim, 'c.id = ${row.read<int>('id')}'),
        );
      }
    }
    for (final sql in observeStatedDebtBalancesSql) {
      await customStatement(sql);
    }
    await customStatement(
      'INSERT INTO journal_dirty (account_id) SELECT DISTINCT account_id '
      'FROM transactions WHERE (debt_id IS NOT NULL OR lent_loan_id IS NOT '
      'NULL) AND account_id NOT IN (SELECT account_id FROM journal_dirty)',
    );
  }

  /// D4: each money fact a setting kept, copied as the app read it into
  /// its table: every day's rates (from `rate_snapshots`), the latest rates
  /// and the person's own rates, as exact ratios; own-move answers; Plan's
  /// carried arrears; goals kept aside; and the likely matches the person
  /// turned down. A table that already holds rows is not copied into
  /// again, so the step is safe to run more than once; nothing is removed
  /// from where it came from.
  Future<void> _copySettingsIntoTables() async {
    final settings = DriftAppSettingsRepository(this);
    for (final row in await select(rateSnapshots).get()) {
      final day = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(row.day);
      final rates = switch (_decode(row.rates)) {
        final Map<String, Object?> json => ExchangeRates.fromSaved(json),
        _ => null,
      };
      if (day == null || rates == null) continue;
      await RateStore.copyDay(
        this,
        CalendarDate(
          int.parse(day[1]!),
          int.parse(day[2]!),
          int.parse(day[3]!),
        ),
        rates,
      );
    }
    final hasLatest =
        await (selectOnly(datedRates)
              ..addColumns([datedRates.id])
              ..where(datedRates.kind.equals('latest'))
              ..limit(1))
            .getSingleOrNull();
    if (hasLatest == null) {
      if (await settings.readJson(currencyRatesKey) case final json?) {
        if (ExchangeRates.fromSaved(json) case final rates?) {
          await RateStore.copyLatest(this, rates);
        }
      }
    }
    final currency = await settings.readJson(currencySettingsKey);
    if ((await select(ownRates).get()).isEmpty) {
      await RateStore.setOwn(
        this,
        savedBaseCurrency(currency),
        savedOwnRates(currency),
      );
    }
    await customStatement(
      'INSERT OR IGNORE INTO own_move_answers (sender_key, yes) SELECT '
      'j.key, j.value FROM app_settings s, json_each(s.value) j WHERE '
      "s.key = ? AND json_valid(s.value) AND j.type IN ('true', 'false')",
      [ownMoveAnswersKey],
    );
    if ((await select(carriedArrears).get()).isEmpty) {
      final row =
          await (select(appSettings)..where(
                (s) => s.key.equals(DriftPlanRepository.carriedArrearsKey),
              ))
              .getSingleOrNull();
      if (_decode(row?.value ?? '') case final List<Object?> list) {
        await writeCarriedArrears(this, [
          for (final json in list) ?CarriedArrear.fromJson(json),
        ]);
      }
    }
    await LedgerAnswers.copyFromSettings(this);
  }

  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// Debt balances, payees, custom order and family instalments.
  ///
  /// Safe to run more than once, so it holds whichever version number it
  /// ends up under when other migrations land beside it.
  Future<void> _addDebtPlanner(Migrator m) async {
    final existing = await customSelect('PRAGMA table_info(debts)')
        .map((row) => row.read<String>('name'))
        .get();
    for (final column in [
      debts.balanceMinor,
      debts.balanceAsOf,
      debts.payeeId,
      debts.customOrder,
    ]) {
      if (!existing.contains(column.name)) await m.addColumn(debts, column);
    }
    await m.createTable(debtInstalments);
  }

  /// Ask's conversations, messages and shortcuts. Safe to run more than
  /// once.
  Future<void> _addAsk(Migrator m) async {
    for (final TableInfo<Table, Object?> table in [
      askConversations,
      askMessages,
      askShortcuts,
    ]) {
      if (!await _exists('table', table.actualTableName)) {
        await m.createTable(table);
      }
    }
    await _createIndexIfMissing(m, askMessagesConversation);
  }

  /// Savings accounts the app keeps: the product an account is, its
  /// pockets, the entries on it and the balances typed for it, and the
  /// pocket a goal is saved in. Nothing is converted here: a savings
  /// account starts when the person adds one. Safe to run more than once.
  Future<void> _addSavingsAccounts(Migrator m) async {
    await _addColumnIfMissing(m, accounts, accounts.product);
    for (final TableInfo<Table, Object?> table in [
      savingsPockets,
      savingsEntries,
      savingsReadings,
    ]) {
      if (!await _exists('table', table.actualTableName)) {
        await m.createTable(table);
      }
    }
    await _createIndexIfMissing(m, savingsEntriesPocket);
    await _createIndexIfMissing(m, savingsReadingsPocket);
    await _addColumnIfMissing(m, goals, goals.savedInPocketId);
    await _createIndexIfMissing(m, goalsSavedInPocket);
  }

  /// Money between spaces (decision 0027): the links on accounts and
  /// transactions, and the balance records a switched payment leaves where
  /// its account lives, with the triggers that keep the journal in step.
  /// Safe to run more than once, so it holds whichever version number it
  /// ends up under when other migrations land beside it.
  Future<void> addMoneyBetweenSpaces(Migrator m) async {
    await _addColumnIfMissing(m, accounts, accounts.linkedSpaceId);
    await _addColumnIfMissing(m, accounts, accounts.linkedAccountId);
    await _addColumnIfMissing(m, transactions, transactions.linkId);
    await _addColumnIfMissing(m, transactions, transactions.linkedSpaceId);
    if (!await _exists('table', balanceRecords.actualTableName)) {
      await m.createTable(balanceRecords);
    }
    await _createIndexIfMissing(m, balanceRecordsAccount);
    await _createIndexIfMissing(m, balanceRecordsLink);
    await createJournalTriggers(this);
  }

  /// The Firefly III outbox, what was sent and its accounts, and the
  /// triggers that fill the outbox. Safe to run more than once.
  Future<void> _addFirefly(Migrator m) async {
    for (final TableInfo<Table, Object?> table in [
      fireflyOutbox,
      fireflySent,
      fireflyAccounts,
    ]) {
      if (!await _exists('table', table.actualTableName)) {
        await m.createTable(table);
      }
    }
    await createFireflyTriggers(this);
  }

  Future<void> _createTablesIfMissing(
    Migrator m,
    List<TableInfo<Table, Object?>> tables,
  ) async {
    for (final table in tables) {
      if (!await _exists('table', table.actualTableName)) {
        await m.createTable(table);
      }
    }
  }

  /// Version 71: clients with stable ids, their merges, and `client_id`
  /// on every row that names a client. One client per exact trimmed name
  /// (case kept): similar names are never merged here, only suggested to
  /// the person (D4). Rows that already have a client keep it; a client of
  /// the same exact name is reused. Withheld tax credits get the column
  /// but no backfill (whether `person` joins is open, doc 15 §B.6).
  Future<void> _addClients(Migrator m) async {
    await _createTablesIfMissing(m, [clients, clientMerges, clientMergeMoves]);
    await _createIndexIfMissing(m, clientsKraPin);
    await _createIndexIfMissing(m, clientsName);
    await _addColumnIfMissing(m, contracts, contracts.clientId);
    await _addColumnIfMissing(m, engagements, engagements.clientId);
    await _addColumnIfMissing(m, hourEntries, hourEntries.clientId);
    await _addColumnIfMissing(m, invoices, invoices.clientId);
    await _addColumnIfMissing(m, withheldTaxes, withheldTaxes.clientId);
    const named = ['contracts', 'engagements', 'hour_entries', 'invoices'];
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final table in named) {
      await customStatement(
        'INSERT INTO clients (name, grace_days, created_at) '
        'SELECT DISTINCT trim(t.client), 0, ? FROM $table t '
        "WHERE trim(t.client) <> '' AND length(trim(t.client)) <= 120 "
        'AND NOT EXISTS (SELECT 1 FROM clients c '
        'WHERE c.name = trim(t.client)) ORDER BY trim(t.client)',
        [now],
      );
      await customStatement(
        'UPDATE $table SET client_id = (SELECT min(c.id) FROM clients c '
        'WHERE c.name = trim($table.client)) '
        "WHERE client_id IS NULL AND trim(client) <> ''",
      );
    }
  }

  /// Version 72: projects per client. A contract's projects carry its
  /// client.
  Future<void> _addClientProjects(Migrator m) async {
    await _addColumnIfMissing(m, contractProjects, contractProjects.clientId);
    await customStatement(
      'UPDATE contract_projects SET client_id = (SELECT c.client_id FROM '
      'contracts c WHERE c.id = contract_projects.contract_id) '
      'WHERE client_id IS NULL',
    );
  }

  /// Version 73: effective-dated rates. Existing contracts keep their rate
  /// on the contract; nothing is copied or guessed.
  Future<void> _addBillingRates(Migrator m) async {
    await _createTablesIfMissing(m, [billingRates]);
    await _createIndexIfMissing(m, billingRatesClient);
  }

  /// Version 74: timesheet entries with task, links, timer, approval and
  /// a rate snapshot. Older entries keep their rate in `rate_minor`.
  Future<void> _addTimesheetColumns(Migrator m) async {
    for (final column in [
      hourEntries.contractId,
      hourEntries.engagementId,
      hourEntries.task,
      hourEntries.timerStartedAt,
      hourEntries.approvedAt,
      hourEntries.rateId,
      hourEntries.rateSnapshotMinor,
      hourEntries.rateCurrency,
      hourEntries.rateUnit,
      hourEntries.minutesPerDaySnapshot,
    ]) {
      await _addColumnIfMissing(m, hourEntries, column);
    }
    await createBillingTriggers(this);
  }

  /// Version 75: reimbursable expenses and the invoice line each is
  /// billed on (at most one).
  Future<void> _addReimbursableExpenses(Migrator m) async {
    await _createTablesIfMissing(m, [reimbursableExpenses, expenseAllocations]);
    await _createIndexIfMissing(m, reimbursableExpensesClient);
    await _createIndexIfMissing(m, expenseAllocationsLine);
  }

  /// Version 76: drafts, idempotent creation, the yearly series and rate
  /// snapshots on lines. Every invoice kept so far is issued and keeps
  /// its number as issued; only series numbers are held unique (older
  /// numbers were never checked and may repeat).
  Future<void> _addInvoiceIssuance(Migrator m) async {
    await _createTablesIfMissing(m, [invoiceSeries]);
    for (final column in [
      invoices.status,
      invoices.requestId,
      invoices.serviceFrom,
      invoices.serviceTo,
      invoices.referenceCurrency,
      invoices.fxRateMicros,
      invoices.fxSource,
      invoices.fxDate,
      invoices.seriesYear,
      invoices.seriesNumber,
    ]) {
      await _addColumnIfMissing(m, invoices, column);
    }
    for (final column in [
      invoiceLines.minutes,
      invoiceLines.minutesPerDay,
      invoiceLines.rateMinor,
      invoiceLines.rateCurrency,
    ]) {
      await _addColumnIfMissing(m, invoiceLines, column);
    }
    await _createIndexIfMissing(m, invoicesRequest);
    await _createIndexIfMissing(m, invoicesSeries);
    await _createIndexIfMissing(m, invoicesSeriesNumber);
  }

  /// Version 77: payment kinds and explicit reversals, write-offs, credit
  /// notes, receipts outside an invoice, and the payment a withholding
  /// came from.
  Future<void> _addPaymentRecords(Migrator m) async {
    for (final column in [
      invoicePayments.kind,
      invoicePayments.reversesId,
      invoicePayments.reason,
    ]) {
      await _addColumnIfMissing(m, invoicePayments, column);
    }
    await _addColumnIfMissing(m, withheldTaxes, withheldTaxes.invoicePaymentId);
    await _createTablesIfMissing(m, [
      invoiceWriteOffs,
      creditNotes,
      creditNoteLines,
      clientReceipts,
      clientReceiptEntries,
    ]);
    await _createIndexIfMissing(m, creditNotesRequest);
    await createBillingTriggers(this);
  }

  /// Version 78: consultant-controlled rates (doc 16 §5.1): snapshots by
  /// purpose and source, preferred rates per client and engagement, and
  /// separate fee, reimbursement, settlement and statutory references.
  Future<void> _addFxSnapshots(Migrator m) async {
    await _createTablesIfMissing(m, [fxSnapshots, preferredFxRates]);
    await _addColumnIfMissing(m, invoices, invoices.fxSnapshotId);
    await _addColumnIfMissing(m, invoices, invoices.reimbursementFxSnapshotId);
    await _addColumnIfMissing(m, invoicePayments, invoicePayments.fxSnapshotId);
    await _addColumnIfMissing(
      m,
      invoicePayments,
      invoicePayments.statutoryFxSnapshotId,
    );
  }

  /// Version 79: eTIMS documents and invoice packages. Attachments kept so
  /// far stay where they are.
  Future<void> _addEtimsAndPackages(Migrator m) async {
    await _createTablesIfMissing(m, [
      etimsDocuments,
      invoicePackageItems,
      clientPackageDefaults,
    ]);
    await _createIndexIfMissing(m, invoicePackageItemsInvoice);
  }

  /// Version 80 (doc 18 §13, approved 2026-12-14): client credits and
  /// unapplied receipts; reimbursement basis, payment link and statutory
  /// treatment; legacy and duplicate links on invoices; the client's
  /// unverified "paid" note; the accounting-rate snapshot link; payment
  /// indexes and an idempotency key. Additive only: no value changes.
  Future<void> _addBooksLinks(Migrator m) async {
    await _createTablesIfMissing(m, [clientCredits]);
    for (final c in [
      invoices.accountingFxSnapshotId,
      invoices.legacySource,
      invoices.duplicateOfId,
      invoices.duplicateResolution,
      invoices.clientReportedPaidOn,
      invoices.clientReportedNote,
    ]) {
      await _addColumnIfMissing(m, invoices, c);
    }
    await _addColumnIfMissing(m, invoicePayments, invoicePayments.requestId);
    for (final c in [
      reimbursableExpenses.basis,
      reimbursableExpenses.transactionId,
      reimbursableExpenses.statutoryTreatment,
    ]) {
      await _addColumnIfMissing(m, reimbursableExpenses, c);
    }
    for (final i in [
      invoicePaymentsTransaction,
      invoicePaymentsReverses,
      invoicePaymentsRequest,
      clientCreditsClient,
      clientCreditsTransaction,
      clientCreditsRequest,
    ]) {
      await _createIndexIfMissing(m, i);
    }
    await createBillingTriggers(this);
  }

  /// Version 81 (doc 15 §A.6, approved by the owner 2026-12-14 as one
  /// step): debt interest adjustments, reconciliation exceptions, period
  /// closes, the journal's reason, plan payments, tax obligations and
  /// allocations, categories' income class, client merge dismissals and
  /// retainer schedules. Additive only: nothing dropped, no row rewritten,
  /// nothing backfilled. Safe to run twice.
  ///
  /// The journal already links a reversal to the entry it cancels
  /// (`journal_entries.reverses`), so no second link column is added. The
  /// partial unique index of §A.6 item 4 is not created: see
  /// [duplicateLiveJournalSources].
  Future<void> _addLedgerControls(Migrator m) async {
    await _createTablesIfMissing(m, [
      debtInterestAdjustments,
      reconciliationExceptions,
      periodCloses,
      planPayments,
      taxObligations,
      taxPaymentAllocations,
      clientMergeDismissals,
      retainerSchedules,
    ]);
    for (final i in [reconciliationExceptionsWindow, taxObligationsPeriod]) {
      await _createIndexIfMissing(m, i);
    }
    await _addColumnIfMissing(m, journalEntries, journalEntries.reason);
    await _addColumnIfMissing(m, categories, categories.incomeClass);
    final duplicates = await duplicateLiveJournalSources();
    if (!await _exists('table', appSettings.actualTableName)) return;
    await customStatement(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)',
      [
        ledgerIndexReportKey,
        jsonEncode({
          'checkedAt': DateTime.now().toUtc().toIso8601String(),
          'indexCreated': false,
          'duplicateLive': [
            for (final (kind, id, n) in duplicates)
              {'source': kind, 'sourceId': id, 'entries': n},
          ],
        }),
      ],
    );
  }

  /// Version 82 (doc 15 §A.6, approved 2026-12-15): the journal's
  /// duplicate-posting guard on (source, source id, currency, memo) for
  /// live entries ([createJournalGuardV82]). A file whose live entries
  /// already break that key keeps them, untouched, and gets no guard: the
  /// conflicting entry ids go in the report instead.
  Future<void> _addJournalGuard() async {
    if (!await _exists('table', journalEntries.actualTableName)) return;
    final conflicts = await journalGuardConflictsV82(this);
    if (conflicts.isEmpty) await createJournalGuardV82(this);
    await _recordJournalGuard(
      indexCreated: conflicts.isEmpty,
      conflicts: conflicts,
    );
  }

  /// Version 91 (intelligence SC-1, SC-2, SC-3, SC-8 and SC-9's column,
  /// approved by the owner 2026-12-16): archive, order and system flag on
  /// categories, a cost type on transaction parts, and the original planned
  /// amount on budget snapshots. Additive; the only backfill marks keyed
  /// system seeds (user categories, with no key, are untouched). Safe to run
  /// twice.
  Future<void> _addCategoryControls(Migrator m) async {
    await _addColumnIfMissing(m, categories, categories.archivedAt);
    await _addColumnIfMissing(m, categories, categories.position);
    await _addColumnIfMissing(m, categories, categories.isSystem);
    await _addColumnIfMissing(m, transactionParts, transactionParts.costType);
    await _addColumnIfMissing(
      m,
      budgetSnapshots,
      budgetSnapshots.originalPlannedMinor,
    );
    await _markSystemCategories();
  }

  /// Version 92 (intelligence SC-5, SC-6, SC-7, SC-9, approved by the owner
  /// 2026-12-16): category merges with undo, spending priorities, leakage
  /// assessments and their events, and budget revisions. New tables only;
  /// empty means "not assessed" and "unclassified". Safe to run twice.
  Future<void> _addIntelligenceTables(Migrator m) => _createTablesIfMissing(m, [
    categoryMerges,
    categoryMergeMoves,
    spendingPriorities,
    leakageAssessments,
    leakageEvents,
    budgetRevisions,
  ]);

  /// Flags keyed system seeds ([isSystemCategory]); a no-op before version
  /// 91's column exists, so the historic seeding steps can call it.
  Future<void> _markSystemCategories() async {
    final columns = await customSelect('PRAGMA table_info(categories)')
        .map((row) => row.read<String>('name'))
        .get();
    if (!columns.contains('is_system')) return;
    final keys = systemCategoryKeys.map((k) => "'$k'").join(', ');
    final types = systemCategoryTypes.map((t) => "'${t.name}'").join(', ');
    await customStatement(
      'UPDATE categories SET is_system = 1 WHERE is_system = 0 AND '
      'key IS NOT NULL AND (key IN ($keys) OR type IN ($types))',
    );
  }

  /// Version 90 (doc 07 V3, approved by the owner 2026-12-16): optional
  /// start and end times on time entries. Additive and nullable; minutes
  /// stay authoritative and no row is rewritten. Safe to run twice.
  Future<void> _addWorkTimes(Migrator m) async {
    await _addColumnIfMissing(m, hourEntries, hourEntries.startedAt);
    await _addColumnIfMissing(m, hourEntries, hourEntries.endedAt);
  }

  /// Version 89 (doc 07 V2, approved by the owner 2026-12-16): import
  /// batches and their rows. Two new tables; nothing existing changes.
  /// Safe to run twice.
  Future<void> _addImports(Migrator m) =>
      _createTablesIfMissing(m, [importBatches, importRows]);

  /// Version 88 (doc 07 V1, approved by the owner 2026-12-16): vendors and
  /// the reimbursable expense's optional vendor. Additive and nullable; no
  /// backfill, no row rewritten. Safe to run twice.
  Future<void> _addVendors(Migrator m) async {
    await _createTablesIfMissing(m, [vendors]);
    await _createIndexIfMissing(m, vendorsName);
    await _addColumnIfMissing(
      m,
      reimbursableExpenses,
      reimbursableExpenses.vendorId,
    );
  }

  /// Version 87 (doc 15 §A.7, approved by the owner 2026-12-15), all
  /// additive and nullable, no row's existing value changed: engagement
  /// projects with an optional own rate, the hour entry's engagement
  /// project, the KRA acknowledgement on obligations (copied from the
  /// `tax.filed.<id>` setting, which is kept), and the withholding
  /// certificate's KES amount. Safe to run twice.
  Future<void> _addFilingRatesAndCertificates(Migrator m) async {
    await _createTablesIfMissing(m, [engagementProjects]);
    await _addColumnIfMissing(m, hourEntries, hourEntries.engagementProjectId);
    await _addColumnIfMissing(
      m,
      taxObligations,
      taxObligations.kraAcknowledgement,
    );
    await _addColumnIfMissing(
      m,
      invoicePayments,
      invoicePayments.certificateBaseMinor,
    );
    await customStatement(_copyFiledAcknowledgements);
  }

  /// Fills only an empty acknowledgement, from a readable setting with a
  /// non-blank one; the setting stays.
  static const _copyFiledAcknowledgements =
      'UPDATE tax_obligations SET kra_acknowledgement = ('
      "SELECT TRIM(json_extract(s.value, '\$.acknowledgement')) "
      "FROM app_settings s WHERE s.key = 'tax.filed.' || tax_obligations.id "
      'AND json_valid(s.value)) '
      'WHERE kra_acknowledgement IS NULL AND EXISTS ('
      'SELECT 1 FROM app_settings s '
      "WHERE s.key = 'tax.filed.' || tax_obligations.id "
      'AND json_valid(s.value) '
      "AND json_type(s.value, '\$.acknowledgement') = 'text' "
      "AND TRIM(json_extract(s.value, '\$.acknowledgement')) <> '')";

  /// Version 86 (doc 15 §A.6, approved by the owner 2026-12-15): auditable
  /// tax obligation amendments. Additive, no backfill, no row rewritten.
  /// Safe to run twice.
  Future<void> _addTaxObligationAmendments(Migrator m) =>
      _createTablesIfMissing(m, [taxObligationAmendments]);

  /// Version 85 (doc 15 §A.6 `_guardNullMemoEntries`, approved
  /// 2026-12-15): the guard checks entries without a memo too, keyed on
  /// source kind, source id, account, memo (empty when missing) and
  /// posting currency ([createJournalGuard]). Reads the journal first: if
  /// live entries already break the new key, the v82 guard stays as it
  /// was, no row is touched, and the ids go in the report under `v85`.
  Future<void> _guardNullMemoEntries() async {
    if (!await _exists('table', journalEntries.actualTableName)) return;
    final conflicts = await journalGuardConflicts(this);
    if (conflicts.isEmpty) await createJournalGuard(this);
    await _recordJournalGuard(
      indexCreated: conflicts.isEmpty,
      conflicts: conflicts,
      under: 'v85',
      guard: 'v85 source, sourceId, account, memo or empty, currency',
    );
  }

  /// Adds the guard's outcome to [ledgerIndexReportKey], keeping what the
  /// v81 step recorded.
  Future<void> _recordJournalGuard({
    required bool indexCreated,
    required List<int> conflicts,
    String? under,
    String guard = 'v82 source, sourceId, currency, memo',
  }) async {
    if (!await _exists('table', appSettings.actualTableName)) return;
    final row = await customSelect(
      'SELECT value FROM app_settings WHERE key = ?',
      variables: [const Variable(ledgerIndexReportKey)],
    ).getSingleOrNull();
    Object? report;
    try {
      report = row == null ? null : jsonDecode(row.read<String>('value'));
    } on FormatException {
      report = null;
    }
    final outcome = {
      'checkedAt': DateTime.now().toUtc().toIso8601String(),
      'indexCreated': indexCreated,
      'guard': guard,
      'conflictingEntryIds': conflicts,
    };
    await customStatement(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)',
      [
        ledgerIndexReportKey,
        jsonEncode({
          if (report is Map) ...report,
          if (under == null) ...outcome else under: outcome,
        }),
      ],
    );
  }

  /// Where the v81 step leaves its report on the journal's sources.
  static const ledgerIndexReportKey = 'ledger.v81.journalSources';

  /// Sources with more than one live journal entry (neither reversed nor a
  /// reversal): (source kind, source id, live entries). Reported, never
  /// deleted. Several live entries per source are by design today (one per
  /// currency for consulting events and exchanges), so the unique index
  /// on `(source_kind, source_id)` of §A.6 item 4 would refuse ordinary
  /// postings and is left out until the owner approves a finer key.
  Future<List<(String, int, int)>> duplicateLiveJournalSources() async => [
    for (final r in await customSelect(
      'SELECT source_kind, source_id, COUNT(*) AS n FROM journal_entries j '
      'WHERE j.reverses IS NULL AND j.id NOT IN (SELECT reverses FROM '
      'journal_entries WHERE reverses IS NOT NULL) '
      'GROUP BY source_kind, source_id HAVING COUNT(*) > 1 '
      'ORDER BY source_kind, source_id',
    ).get())
      (
        r.read<String>('source_kind'),
        r.read<int>('source_id'),
        r.read<int>('n'),
      ),
  ];

  /// Tables only Ask uses. They stay on this phone: backups leave them
  /// empty.
  List<TableInfo<Table, Object?>> get askTables => [
    askMessages,
    askConversations,
    askShortcuts,
  ];

  /// Saved amounts on goals, money lent, and part payments on family loans.
  /// Safe to run more than once.
  Future<void> _addGoalsAndLending(Migrator m) async {
    await _addColumnIfMissing(m, goals, goals.savedMinor);
    for (final TableInfo<Table, Object?> table in [lentLoans, loanPayments]) {
      if (!await _exists('table', table.actualTableName)) {
        await m.createTable(table);
      }
    }
  }

  Future<bool> _exists(String type, String name) async => (await customSelect(
    'SELECT 1 FROM sqlite_master WHERE type = ? AND name = ?',
    variables: [Variable(type), Variable(name)],
  ).get()).isNotEmpty;

  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo<Table, Object?> table,
    GeneratedColumn<Object> column,
  ) async {
    final columns = await customSelect(
      'PRAGMA table_info(${table.actualTableName})',
    ).map((row) => row.read<String>('name')).get();
    if (!columns.contains(column.name)) await m.addColumn(table, column);
  }

  Future<void> _createIndexIfMissing(Migrator m, Index index) async {
    if (!await _exists('index', index.entityName)) await m.create(index);
  }

  /// Adds the default categories that are missing by key or name. Runs once,
  /// when the database is created or upgraded, so a seeded category the user
  /// deletes stays deleted.
  /// Categories version 2: Fuliza apart from other loans, and snacks apart
  /// from eating out. The seeded loan category gets its new name unless the
  /// person renamed it, the new ones are added, and Fuliza repayments filed
  /// under loans move to Fuliza.
  Future<void> _splitLoansAndSnacks() async {
    await customStatement(
      "UPDATE categories SET name = 'Loan repayment' "
      "WHERE key = 'loan_repayment' AND name = 'Loan and Fuliza repayment' "
      "AND NOT EXISTS (SELECT 1 FROM categories WHERE name = 'Loan repayment')",
    );
    await seedDefaultCategories();
    await customStatement(
      'UPDATE transactions SET category_override_id = '
      "(SELECT id FROM categories WHERE key = 'fuliza_repayment') "
      "WHERE kind = 'fulizaRepayment' AND category_override_id = "
      "(SELECT id FROM categories WHERE key = 'loan_repayment') "
      "AND EXISTS (SELECT 1 FROM categories WHERE key = 'fuliza_repayment')",
    );
  }

  /// The setting that says what kind of space this database holds.
  static const spaceKindKey = 'space.kind';

  /// What kind of space this database holds; Personal when unset.
  Future<SpaceKind> spaceKind() async {
    // Early upgrade steps run before the settings table exists.
    if (!await _exists('table', appSettings.actualTableName)) {
      return SpaceKind.personal;
    }
    final row = await (select(
      appSettings,
    )..where((s) => s.key.equals(spaceKindKey))).getSingleOrNull();
    if (row == null) return SpaceKind.personal;
    try {
      final name = jsonDecode(row.value);
      return SpaceKind.values.asNameMap()[name] ?? SpaceKind.personal;
    } on FormatException {
      return SpaceKind.personal;
    }
  }

  /// Makes this new database a space of [kind]: records the kind and swaps
  /// the personal categories for the kind's own set. Categories already in
  /// use stay.
  Future<void> becomeSpace(SpaceKind kind) => transaction(() async {
    await into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(
        key: spaceKindKey,
        value: jsonEncode(kind.name),
      ),
    );
    final keep = {
      for (final s in [...categorySeedsFor(kind), ...loanSeeds]) s.key,
    };
    await customStatement(
      'DELETE FROM categories WHERE key IS NOT NULL '
      'AND key NOT IN (${List.filled(keep.length, '?').join(', ')}) '
      'AND id NOT IN (SELECT category_override_id FROM transactions '
      'WHERE category_override_id IS NOT NULL) '
      'AND id NOT IN (SELECT default_category_id FROM payees '
      'WHERE default_category_id IS NOT NULL)',
      [...keep],
    );
    await seedDefaultCategories();
  });

  /// Version 84 (doc 15 §A.6, approved 2026-12-15): the statutory KES
  /// conversion of each transaction, all three nullable. Existing rows stay
  /// null ("needs rate"): no rate is invented. Safe to run twice.
  Future<void> _addTaxKesColumns(Migrator m) async {
    await _addColumnIfMissing(m, transactions, transactions.taxKesAmountMinor);
    await _addColumnIfMissing(m, transactions, transactions.taxKesRateMicros);
    await _addColumnIfMissing(m, transactions, transactions.taxKesRateSource);
  }

  /// Version 83 (approved by the owner 2026-12-15): Personal spaces gain
  /// the Begging spending category ([beggingSeed]). Leakage reads it by its
  /// key, so a category the person made with that name (any case, no key)
  /// takes the key instead of a second row being added. Nothing else
  /// changes, and a space that is not Personal is left alone. Safe to run
  /// twice.
  Future<void> seedBeggingCategory() async {
    if (await spaceKind() != SpaceKind.personal) return;
    // Plain columns: this step runs before later columns exist.
    final rows = [
      for (final r in await customSelect(
        'SELECT id, key, name, type FROM categories',
      ).get())
        (
          id: r.read<int>('id'),
          key: r.read<String?>('key'),
          name: r.read<String>('name'),
          type: r.read<String>('type'),
        ),
    ];
    if (rows.any((c) => c.key == beggingSeed.key)) return;
    final own = [
      for (final c in rows)
        if (c.key == null &&
            c.type == beggingSeed.type.name &&
            categoryNameKey(c.name) == categoryNameKey(beggingSeed.name))
          c,
    ]..sort((a, b) => a.id.compareTo(b.id));
    if (own.isNotEmpty) {
      await customUpdate(
        'UPDATE categories SET key = ? WHERE id = ?',
        variables: [Variable(beggingSeed.key), Variable(own.first.id)],
        updates: {categories},
      );
      return;
    }
    await _seedMissing([beggingSeed]);
  }

  /// Adds the space kind's default categories missing by key or name.
  /// A space that started with Custom categories ([categoriesTemplateKey])
  /// gets system categories only, so no upgrade re-seeds defaults over it.
  Future<void> seedDefaultCategories() async {
    final seeds = [...categorySeedsFor(await spaceKind()), ...loanSeeds];
    await _seedMissing(
      await _customStart()
          ? [
              for (final s in seeds)
                if (isSystemCategory(s.key, s.type)) s,
            ]
          : seeds,
    );
  }

  /// Records how a new space's categories start. Custom keeps only system
  /// categories, and only those no record uses are removed; a new space has
  /// none in use.
  Future<void> chooseCategoryTemplate({required bool custom}) => transaction(
    () async {
      await customStatement(
        'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)',
        [
          categoriesTemplateKey,
          '{"template":"${custom ? 'custom' : 'default'}"}',
        ],
      );
      if (!custom) return;
      await customStatement(
        'DELETE FROM categories WHERE is_system = 0 AND id NOT IN ('
        'SELECT category_override_id FROM transactions WHERE '
        'category_override_id IS NOT NULL UNION '
        'SELECT auto_category_id FROM transactions WHERE '
        'auto_category_id IS NOT NULL UNION '
        'SELECT default_category_id FROM payees WHERE '
        'default_category_id IS NOT NULL UNION '
        'SELECT category_id FROM budget_items WHERE category_id IS NOT NULL '
        'UNION SELECT category_id FROM recurring WHERE category_id IS NOT NULL '
        'UNION SELECT parent_id FROM categories WHERE parent_id IS NOT NULL)',
      );
    },
  );

  Future<bool> _customStart() async {
    if (!await _exists('table', 'app_settings')) return false;
    final row = await customSelect(
      'SELECT value FROM app_settings WHERE key = ?',
      variables: const [Variable(categoriesTemplateKey)],
    ).getSingleOrNull();
    return row?.read<String>('value').contains('custom') ?? false;
  }

  /// Adds those of [seeds] missing by key or name.
  Future<void> _seedMissing(List<CategorySeed> seeds) async {
    // Only key and name: historic steps run before later columns exist.
    final existing = await customSelect('SELECT key, name FROM categories')
        .get();
    for (final seed in missingSeeds([
      for (final c in existing)
        (key: c.read<String?>('key'), name: c.read<String>('name')),
    ], seeds)) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          key: Value(seed.key),
          name: seed.name,
          type: seed.type,
          isDailySpending: Value(seed.isDailySpending),
        ),
      );
    }
    await _markSystemCategories();
  }
}
