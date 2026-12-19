import 'package:material_ui/material_ui.dart';

/// Placeholder for SCR-013 계정 연동 (owned by `auth`).
class IntegrationsScreen extends StatelessWidget {
  const IntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('계정 연동')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('계정 연동 화면 준비 중입니다.'),
        ),
      ),
    );
  }
}
