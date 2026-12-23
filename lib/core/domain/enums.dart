/// Origin of a record so user edits are never overwritten by AI drafts.
enum SourceVersion { aiDraft, userEdited, imported, manual }

/// Pastel tone mapped to `TdayColors` for categories and chips.
enum TdayTone { sky, mint, lavender, peach, pink, lemon, coral }

/// Scope of a category across time tracking and expense tracking.
enum CategoryType { time, expense, both }

/// Kind of item stored in `TodoSchedule`.
enum TodoType { todo, schedule, habit }

/// Query-driven UI state simulation mode (`?state=empty|loading|error`).
enum UiStateMode { content, empty, loading, error }

/// Billing cycle for recurring subscriptions in the ledger.
enum SubscriptionBillingCycle { monthly, yearly }

/// Direction of a personal debt or loan record in the ledger.
enum DebtLoanKind { receivable, payable }
