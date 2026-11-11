import 'package:flutter/material.dart';
import '../../requests/presentation/request_list_screen.dart';
import '../../requests/presentation/request_list_data.dart';

class FinalConfirmationScreen extends StatelessWidget {
  const FinalConfirmationScreen({super.key, this.isRoleTab = false});
  final bool isRoleTab;
  @override
  Widget build(BuildContext context) =>
      RequestListScreen(isRoleTab: isRoleTab, kind: RequestListKind.confirm);
}
