import 'package:material_ui/material_ui.dart';

/// Placeholder for SCR-014 클라우드 백업 (owned by `backup`).
class CloudBackupScreen extends StatelessWidget {
  const CloudBackupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('클라우드 백업')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('클라우드 백업 화면 준비 중입니다.'),
        ),
      ),
    );
  }
}
