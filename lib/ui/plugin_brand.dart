import 'package:flutter/widgets.dart';

class PluginMonogram extends StatelessWidget {
  const PluginMonogram({
    super.key,
    required this.id,
    this.size = 20,
    this.color = const Color(0xFFFFFFFF),
  });
  final String id;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    switch (id) {
      'momo' => 'Mo',
      'nikkic' => 'NC',
      _ => 'N',
    },
    style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w800),
    textScaler: TextScaler.noScaling,
  );
}
