import 'package:drift/drift.dart';

import '../repositories/books_adjustments_journal.dart';
import '../repositories/consulting_journal.dart';
import 'app_database.dart';

/// The one list of what in a space's database is money (doc 20 Phase 0
/// step 1; DB-11, DB-12, DB-13).
///
/// Every table is in exactly one of three groups, each with the reason it
/// is there, and a test holds that no table is left out:
///
/// * [journalTables]: the journal posts from it. A write makes
///   `JournalKeeper` post again, and refreshes every money view (all but
///   [followedByTheirReaders]).
/// * [moneyTables]: a screen, report or export reads money from it. A
///   write refreshes every money view: `ledgerTableUpdates`, and with it
///   `ledgerChangesProvider` and the journal's generation.
/// * [notMoneyTables]: nothing that shows money reads it, or each write to
///   it comes with a write to a table above in the same transaction.
///
/// A table added to the schema has to be put in one of them.
abstract final class FinancialTables {
  /// What the journal posts from, by table name.
  static final journalTables = <String, String>{
    // The consulting and adjustment entries (doc 18) post from these.
    for (final t in ConsultingJournal.dependencies)
      t: 'the consulting entries post from it',
    for (final t in BooksAdjustmentsJournal.dependencies)
      t: 'the adjustment entries post from it',
    ..._postedFrom,
  };

  static const _postedFrom = <String, String>{
    'transactions': 'every payment posts',
    'transaction_parts':
        'a split posts one line per part (the split also touches its '
        'transaction, which marks the account)',
    'payees': 'a payee change can change what its payments mean',
    'categories': 'a category change can change what its payments mean',
    'accounts': 'opening balances and currencies post',
    'balance_records': 'what switched payments left moves the account',
    'declined_transfers':
        'kept apart by the person: the journal reads the transactions, and '
        'every write here (unmatch, the savings links) clears the pair on '
        'both transactions in the same transaction, so their trigger marks '
        'the accounts; no trigger of its own is needed',
    'transfer_evidence':
        'what proves a pair: written only with the pair itself on both '
        'transactions, whose trigger marks the accounts',
    'rate_snapshots':
        'exchange entries and payments abroad post at the rates of their '
        'day (see storedRatesSignature)',
    'app_settings':
        'the base currency, Track Fuliza, the savings answers and whether '
        'the space is a business, which the adjustment entries read (own '
        'rates, own-move answers and carried arrears are read from their '
        'own tables since version 102, and only still written here)',
    'sacco_details':
        'a SACCO added later changes what its earlier payments mean '
        '(repostPaymentAccounts marks them)',
    // Version 102, D4 (DB-42, DB-43, C7): money facts out of app_settings.
    'dated_rates':
        'the exact, dated rate store: exchange entries and payments abroad '
        'post at the rates of their day (see storedRatesSignature)',
    'own_rates':
        "the person's own rates, which take precedence over fetched ones "
        'when posting (see storedRatesSignature)',
    'own_move_answers':
        'Was this a move between your accounts? Yes or No decides which '
        'pairs post as own transfers',
    'dismissed_matches':
        'Same payment? No keeps a bill marked paid counting as paid from '
        'outside the app, which the adjustment entries post',
  };

  /// What money views read besides the journal's inputs, by table name.
  static const moneyTables = <String, String>{
    'transaction_tags': 'totals by tag',
    'payee_identifiers': 'which payee a payment is from',
    'bill_parts': 'what a bill holds, in Plan',
    'transaction_versions': "each edit's earlier values, for Undo (S4)",
    'budget_moves': 'money moved between budgets (L1-15)',
    'budget_parts': 'what a budget holds (L1-15)',
    'budget_archives': 'a budget archived leaves the plan (L1-15)',
    'budget_rollovers': 'what a budget carries over (L1-15)',
    'budget_revisions': 'a plan line as it stood on a day',
    'budget_snapshots': "a closed month's frozen figures, which Plan shows",
    'goals': 'what goals keep aside lowers On hand and Safe to spend',
    'debt_instalments': 'what is due on a debt and when',
    'subscriptions': 'what is due, in forecasts and Plan',
    'savings_pockets': 'savings held',
    'savings_entries': 'savings held',
    'savings_readings': 'savings balances read from statements',
    'account_rates': 'what savings are estimated to earn',
    'account_rate_history':
        'the rate in force on each day, for what savings are estimated to '
        'earn',
    'daily_amounts': "each day's daily amount, which days are judged by",
    'imports': 'statement opening and closing balances, and their gaps',
    'moved_transactions':
        'payments moved to another space stay out of this one on a rescan',
    'tombstones': 'what was deleted stays out of the totals on a rescan (A13)',
    // Version 103, D1: read in place of the five tables it folds, kept in
    // step with them by triggers.
    'evidence':
        'what was deleted, moved or set aside, and pairs declined, stay out '
        'of the totals on a rescan (DB-41, A13, C1)',
    'deleted_transactions': 'Deleted transactions, with its amounts',
    'correction_trail': 'each balance correction, kept for good',
    'leakage_assessments': 'confirmed leakage counts in Insights',
    'spending_priorities': 'spending split by how essential it is',
    'items': 'stock value',
    'item_measures': 'stock value',
    'sale_lines': 'what was sold',
    'tabs': 'what customers owe on a tab',
    'tab_lines': 'what customers owe on a tab',
    'hour_entries': 'unbilled time and its value',
    'billing_rates': 'what an hour bills at',
    'preferred_fx_rates': "a client's rate for invoices in another currency",
    'retainer_schedules': 'what each retainer period bills',
    'contracts': 'what work bills at',
    'contract_projects': 'what work bills at',
    'engagements': 'what work bills at',
    'engagement_projects': 'what work bills at',
    'milestones': 'what milestones bill',
    'job_changes': 'what work bills at',
    'invoice_lines': 'invoice totals',
    'etims_costs': 'costs claimed on eTIMS',
    'etims_documents': 'documents with amounts sent to eTIMS',
    'client_receipts': 'what clients paid',
    'client_receipt_entries': 'what clients paid, by entry',
    'credit_notes':
        'what an invoice was reduced by; retiring (DB-40): never written '
        'or read, a credit note is an invoice write-off',
    'credit_note_lines':
        'what an invoice was reduced by; retiring (DB-40): never written '
        'or read',
    'expense_allocations': 'expenses billed to clients',
    'clients': 'who owes what, by name',
    'vendors': 'who is owed what, by name',
    'import_batches': 'an import of clients or vendors, and its undo',
    'import_rows': 'an import of clients or vendors, and its undo',
    'tax_obligations': 'tax owed',
    'tax_payment_allocations': 'tax paid',
    'tax_obligation_amendments': 'tax owed, amended',
    'day_closes': "a day's takings as closed",
    'period_closes': "a month's totals as closed",
    'reconciliation_exceptions': 'differences found against statements',
    // Schema v101 foundations (doc 20 §5): they hold amounts, so a write
    // refreshes money views from the first reader on.
    // money_allocations is in journalTables since version 103: a hand
    // repayment paid from outside the app posts from its allocation (D2).
    'pending_settlements': 'money sent and not yet arrived',
    'balance_observations': 'balances messages, statements or people gave',
    'reconciliation_items': 'differences between balances, and their answers',
    // Version 102, D4 (DB-43).
    'carried_arrears':
        "unpaid bills a closed month carried into Plan, and each one's cap",
    'kept_aside_goals':
        'what goals keep aside lowers On hand and Safe to spend',
    // Version 114 (D-29): written with the copy of each move between spaces.
    'space_moves': 'moves between spaces, and whether each finished',
  };

  /// What no money view reads, with why.
  static const notMoneyTables = <String, String>{
    'journal_entries':
        'the journal itself: written only by its sync, which follows the '
        'tables above; following it would post again after every post',
    'postings': 'the journal itself, as journal_entries',
    'journal_dirty':
        'which accounts the journal still has to post; the keeper follows '
        'what is added to it, not this list',
    'tags': 'names only; totals by tag follow transaction_tags',
    'payee_merges': 'the undo record of a merge, which writes payees',
    'payee_merge_moves': 'the undo record of a merge, which writes payees',
    'payees_apart': 'payees the person kept apart; changes no amount',
    'category_merges':
        'the undo record of a merge, which writes categories and the '
        'records it moves',
    'category_merge_moves': 'the undo record of a merge',
    'category_corrections':
        'the category a payee should get next; applied by writing the '
        'transactions',
    'category_confirmations': 'training examples, never amounts',
    'client_merges': 'the undo record of a merge, which writes clients',
    'client_merge_moves': 'the undo record of a merge',
    'client_merge_dismissals': 'merges the person turned down',
    'leakage_events':
        'the history of a leakage decision, written with '
        'leakage_assessments',
    'set_aside_messages': 'message identities only',
    'review_items': 'messages no reader could read',
    'message_rules': 'which unread messages are set aside (S5)',
    'account_owners':
        'which space each account belongs to (D-22); moving its money '
        'writes the transactions',
    'reader_templates': 'how to read messages',
    'parser_packs': 'how to read messages; retiring (DB-40): never read',
    'selected_institutions': 'which senders to read',
    'skipped_items': 'a skipped item stays in totals and Activity',
    'split_rules':
        'applies to payments still to come; a split writes '
        'transaction_parts',
    'contacts': 'names and numbers',
    'document_files': 'attached files',
    'invoice_series': 'invoice numbering',
    'invoice_package_items': 'which documents go with an invoice',
    'client_package_defaults': 'which documents go with an invoice',
    'ask_conversations': 'Ask history',
    'ask_messages': 'Ask history',
    'ask_shortcuts': 'Ask shortcuts',
    'firefly_outbox': 'what waits to be sent to Firefly',
    'firefly_sent': 'what was sent to Firefly',
    'firefly_accounts': 'Firefly account ids',
    'share_changes':
        'sharing bookkeeping; what a member sends lands in the tables '
        'above, and applying it notifies them (DB-14)',
    'share_state': 'sharing bookkeeping',
    'share_peers': 'sharing bookkeeping',
    'share_dirty': 'sharing bookkeeping',
    'share_seen': 'sharing bookkeeping; retiring (DB-40): never read',
    'share_files': 'sharing bookkeeping',
  };

  /// Journal inputs that do not refresh money views by themselves, with
  /// why: the journal posts again after a write to them, and the views
  /// follow what they read there another way.
  static const followedByTheirReaders = <String, String>{
    'app_settings':
        'each setting a money view reads is followed by the provider that '
        'reads it (the currency converter, Track Fuliza, My plan, the tax '
        'settings, the savings answers), and most settings are not money '
        '(a note closed, a theme). The journal keeps its own record of the '
        'rates it posted at here while a screen reads: following the whole '
        'table would refresh every money view after every read, and a '
        'view read once, with nothing listening, would never finish',
  };

  /// Every table that refreshes money views: [journalTables] and
  /// [moneyTables], less [followedByTheirReaders].
  static Set<String> get names => {
    ...journalTables.keys,
    ...moneyTables.keys,
  }.difference(followedByTheirReaders.keys.toSet());

  /// [db]'s tables named in [these].
  static List<TableInfo<Table, Object?>> _tables(
    AppDatabase db,
    Iterable<String> these,
  ) {
    final wanted = these.toSet();
    return [
      for (final t in db.allTables)
        if (wanted.contains(t.actualTableName)) t,
    ];
  }

  /// Every write in [db] that changes a money figure: the one source of
  /// `ledgerTableUpdates`, `ledgerChangesProvider` and the journal's
  /// generation.
  static Stream<Set<TableUpdate>> updates(AppDatabase db) =>
      db.tableUpdates(TableUpdateQuery.onAllTables(_tables(db, names)));

  /// Every write in [db] the journal has to post again after: to what it
  /// posts from, and accounts marked for posting by hand
  /// (`repostPaymentAccounts`, `repostLoanRepayments`), which name no
  /// other table.
  static Stream<Set<TableUpdate>> journalUpdates(AppDatabase db) =>
      db.tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onAllTables(_tables(db, journalTables.keys)),
          TableUpdateQuery.onTable(
            db.journalDirty,
            limitUpdateKind: UpdateKind.insert,
          ),
        ]),
      );
}
