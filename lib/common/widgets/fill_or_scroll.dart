import 'package:flutter/material.dart';

/// Lấp đầy chiều cao màn; chữ phóng to không đủ chỗ thì cuộn, không tràn (USA-02). Dùng được `Spacer` bên trong.
class FillOrScroll extends StatelessWidget {
  const FillOrScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: IntrinsicHeight(child: child),
      ),
    ),
  );
}
