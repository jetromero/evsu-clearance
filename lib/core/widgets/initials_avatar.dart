import 'package:flutter/material.dart';
import 'design_widgets.dart';

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name});
  final String name;
  @override
  Widget build(BuildContext context) => AppAvatar(name: name);
}
