import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/platform/tday_crypto.dart';
import '../theme/tday_theme.dart';
import 'app_lock.dart';

/// `/lock` route: [TdayLockScreen] wired to the stored PIN hash and
/// [appLockProvider]. The router pops (or leaves) this route once the app is
/// unlocked.
class TdayLockRoute extends ConsumerWidget {
  const TdayLockRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinHash = ref.watch(
      tdayStoreProvider.select((s) => s.appSettings.pinCodeHash ?? ''),
    );
    // Back must not pop the lock off the page it is guarding; once unlocked
    // the router pops it.
    return PopScope(
      canPop: !ref.watch(appLockProvider),
      child: TdayLockScreen(
        expectedHash: pinHash,
        onUnlocked: ref.read(appLockProvider.notifier).unlock,
      ),
    );
  }
}

/// Full-screen PIN lock gate shown on cold start and app resume.
class TdayLockScreen extends StatefulWidget {
  const TdayLockScreen({
    super.key,
    required this.expectedHash,
    required this.onUnlocked,
  });

  final String expectedHash;
  final VoidCallback onUnlocked;

  @override
  State<TdayLockScreen> createState() => _TdayLockScreenState();
}

class _TdayLockScreenState extends State<TdayLockScreen> {
  final _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _verify() {
    final input = _controller.text.trim();
    if (TdayCrypto.verifyPin(input, widget.expectedHash)) {
      widget.onUnlocked();
    } else {
      setState(() => _errorText = 'PIN 번호가 일치하지 않습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: TdaySpace.s16),
                Text(
                  'Tday 잠금 해제',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: TdaySpace.s16),
                TextField(
                  controller: _controller,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'PIN 입력',
                    errorText: _errorText,
                  ),
                  onSubmitted: (_) => _verify(),
                ),
                const SizedBox(height: TdaySpace.s12),
                FilledButton(onPressed: _verify, child: const Text('잠금 해제')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
