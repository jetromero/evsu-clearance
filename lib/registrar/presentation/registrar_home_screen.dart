import 'package:flutter/material.dart';
import '../../requests/presentation/request_list_screen.dart';
import '../../requests/presentation/request_list_data.dart';

class RegistrarHomeScreen extends StatelessWidget {
  const RegistrarHomeScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const RequestListScreen(isRoleTab: true, kind: RequestListKind.verify);
}
