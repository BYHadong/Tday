import 'package:material_ui/material_ui.dart';

import '../theme/tday_theme.dart';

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
    if (input == widget.expectedHash ||
        input.hashCode.toString() == widget.expectedHash) {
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
