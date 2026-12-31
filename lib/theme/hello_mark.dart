import 'package:flutter/material.dart';
import 'zoiper_theme.dart';

class HelloMark extends StatelessWidget {
  const HelloMark({super.key, this.loading = false});
  final bool loading;
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(28),
                    topRight: Radius.circular(28),
                    bottomRight: Radius.circular(28),
                    bottomLeft: Radius.circular(8)),
                gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [ZoiperTheme.mintLight, ZoiperTheme.mint]),
                boxShadow: [
                  BoxShadow(
                      color: ZoiperTheme.mint.withOpacity(.13),
                      blurRadius: 42,
                      spreadRadius: 5)
                ]),
            child: const Icon(Icons.phone_in_talk_rounded,
                size: 40, color: ZoiperTheme.bgPrimary)),
        const SizedBox(height: 22),
        const Text('Hello',
            style: TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.7,
                height: 1.1)),
        const SizedBox(height: 8),
        const Text('SOFTPHONE',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 4.1,
                fontWeight: FontWeight.w600,
                color: ZoiperTheme.textSecondary)),
        if (loading)
          const Padding(
              padding: EdgeInsets.only(top: 38),
              child: SizedBox(
                  width: 150,
                  child: LinearProgressIndicator(
                      minHeight: 3,
                      color: ZoiperTheme.mint,
                      backgroundColor: ZoiperTheme.bgCard))),
      ]);
}
