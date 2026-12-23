import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

/// Reads a provider once and follows nothing: `Ref.read` or
/// `ProviderContainer.read`. Jobs that run outside any provider's build
/// (`LedgerJobs`) take one, so a test can run a job on its container.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);
