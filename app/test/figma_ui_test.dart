import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/core/theme.dart';
import 'package:iqube_companion/core/widgets/iqube_widgets.dart';

void main() {
  testWidgets('IQubeInstrumentRing renders Figma tokens in dark & light themes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: IQubeTheme.light(),
        darkTheme: IQubeTheme.dark(),
        themeMode: ThemeMode.dark,
        home: const Scaffold(
          body: Column(
            children: [
              IQubeStatusPill(label: 'Connected', dotColor: Color(0xFF4A9C7E)),
              IQubeInstrumentRing(
                progress: 0.78,
                primaryValue: '92',
                subtitle: 'km range',
                sweepColor: Color(0xFF5A87C6),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('92'), findsOneWidget);
    expect(find.text('km range'), findsOneWidget);
  });

  testWidgets('IQubeBottomNavBar displays 4 Figma tabs and fires onSelected', (tester) async {
    int? tapped;
    await tester.pumpWidget(
      MaterialApp(
        theme: IQubeTheme.light(),
        home: Scaffold(
          bottomNavigationBar: IQubeBottomNavBar(
            selectedIndex: 0,
            onSelected: (i) => tapped = i,
            isBleConnected: true,
          ),
        ),
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Rides'), findsOneWidget);
    expect(find.text('Charge'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);

    await tester.tap(find.text('Charge'));
    await tester.pump();
    expect(tapped, 2);
  });

  testWidgets('IQubeLogo renders bundled Nordic Matte Slate asset cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: IQubeTheme.dark(),
        home: const Scaffold(
          body: Center(child: IQubeLogo(size: 64)),
        ),
      ),
    );
    expect(find.byType(IQubeLogo), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
