import 'package:flutter/material.dart';
import 'zoiper_theme.dart';

class HelloMark extends StatelessWidget {
  const HelloMark({super.key, this.loading = false});
  final bool loading;
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('assets/branding/splash.png',
            width: loading ? 164 : 116,
            height: loading ? 164 : 116,
            fit: BoxFit.contain,
            semanticLabel: 'Devswire'),
        if (loading)
          const Padding(
              padding: EdgeInsets.only(top: 38),
              child: SizedBox(
                  width: 150,
                  child: LinearProgressIndicator(
                      minHeight: 3,
                      color: ZoiperTheme.brand,
                      backgroundColor: ZoiperTheme.bgCard))),
      ]);
}
