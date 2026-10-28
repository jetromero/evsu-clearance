import 'package:flutter/material.dart';

class EvsuLogo extends StatelessWidget {
  const EvsuLogo({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/evsu_logo.png',
    width: size,
    height: size,
    semanticLabel: 'EVSU logo placeholder',
  );
}
