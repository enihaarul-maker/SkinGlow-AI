import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skinanalysis/models/analysis_model.dart';
import 'package:skinanalysis/screens/history_screen.dart';
import 'package:skinanalysis/utils/theme.dart';
import 'package:skinanalysis/widgets/analysis_chart.dart';

void main() {
  List<AnalysisModel> buildSampleScans(int count) {
    return List.generate(
      count,
      (i) => AnalysisModel(
        id: i + 1,
        userId: 1,
        imagePath: '',
        analysisDate: DateTime(2026, 12, 10 - i, 14, 30),
        overallScore: 86.0 - i * 2.0,
        acneScore: 90.0 - i,
        rednessScore: 88.0 - i,
        drynessScore: 80.0 - i,
        darkSpotsScore: 85.0 - i,
        recommendations: '[]',
      ),
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpHistoryAt(
    WidgetTester tester,
    Size size,
    List<AnalysisModel> scans,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HistoryScreen(initialAnalysesOverride: scans),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets(
      'Wide desktop places comparison and trend chart side-by-side above a 3-column scan grid',
      (tester) async {
    final scans = buildSampleScans(6);
    await pumpHistoryAt(tester, const Size(1440, 900), scans);

    final compareFinder = find.text('Before & After Comparison');
    final compareCardFinder = find.ancestor(
      of: compareFinder,
      matching: find.byType(InkWell),
    );
    final chartFinder = find.byType(ScoreTrendChart);
    expect(compareFinder, findsOneWidget);
    expect(compareCardFinder, findsOneWidget);
    expect(chartFinder, findsOneWidget);
    expect(find.text('Saved Analysis Reports'), findsOneWidget);

    final compareCardRect = tester.getRect(compareCardFinder);
    final chartRect = tester.getRect(chartFinder);

    // Side by side at the top (comparison on the left, chart on the right)
    expect(compareCardRect.right, lessThan(chartRect.left));
    expect((compareCardRect.top - chartRect.top).abs(), lessThan(4.0));

    // Scan cards sit below the chart across a 3-column horizontal row
    final scan6Rect = tester.getRect(find.text('Scan #6'));
    final scan5Rect = tester.getRect(find.text('Scan #5'));
    final scan4Rect = tester.getRect(find.text('Scan #4'));
    final scan3Rect = tester.getRect(find.text('Scan #3'));

    expect(scan6Rect.top, greaterThanOrEqualTo(chartRect.bottom));
    expect((scan6Rect.top - scan5Rect.top).abs(), lessThan(4.0));
    expect((scan5Rect.top - scan4Rect.top).abs(), lessThan(4.0));
    expect(scan3Rect.top, greaterThan(scan6Rect.bottom));
  });

  testWidgets(
      'Medium wide tablet renders 2-column scan grid cleanly without overflow',
      (tester) async {
    final scans = buildSampleScans(4);
    await pumpHistoryAt(tester, const Size(920, 900), scans);

    final scan4Rect = tester.getRect(find.text('Scan #4'));
    final scan3Rect = tester.getRect(find.text('Scan #3'));
    final scan2Rect = tester.getRect(find.text('Scan #2'));

    expect((scan4Rect.top - scan3Rect.top).abs(), lessThan(4.0));
    expect(scan2Rect.top, greaterThan(scan4Rect.bottom));
  });

  testWidgets('Mobile renders vertical single-column History layout cleanly',
      (tester) async {
    final scans = buildSampleScans(3);
    await pumpHistoryAt(tester, const Size(390, 844), scans);

    expect(find.text('Before & After Comparison'), findsOneWidget);
    expect(find.byType(ScoreTrendChart), findsOneWidget);
    expect(find.text('Scan #3'), findsOneWidget);
  });
}
