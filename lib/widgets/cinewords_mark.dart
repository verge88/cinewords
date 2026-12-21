import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class CineWordsMark extends StatelessWidget {
  const CineWordsMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      'assets/images/cinewords.svg',
      width: size,
      height: size,
      semanticsLabel: 'CineWords',
      colorFilter: ColorFilter.mode(
        dark ? Colors.white : const Color(0xFF141414),
        BlendMode.srcIn,
      ),
    );
  }
}
