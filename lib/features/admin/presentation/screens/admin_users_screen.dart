import 'package:material_ui/material_ui.dart';
import 'package:ohara/features/admin/presentation/providers/admin_provider.dart';

import 'package:ohara/features/admin/presentation/screens/admin_section_screen.dart';

class AdminUsersScreen extends StatelessWidget {
  const AdminUsersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AdminSectionScreen(config: adminSectionConfigs['users']!);
  }
}
