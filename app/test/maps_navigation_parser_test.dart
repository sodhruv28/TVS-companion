import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/data/services/maps_navigation_parser.dart';

void main() {
  test('Parses metric distance, turn street, trip duration and distance', () {
    final step = MapsNavigationParser.parse(
      '350 m',
      'Turn right onto MG Road',
      '18 min (6.4 km)',
    );
    expect(step, isNotNull);
    expect(step!.metresToTurn, 350);
    expect(step.clusterText, 'MG Road');
    expect(step.minutesLeft, 18);
    expect(step.metresLeft, 6400);
    expect(step.maneuver, MapsNavigationParser.clusterArrow(3)); // right turn -> 10
  });

  test('Parses imperial units and inline leading distance in text', () {
    final step = MapsNavigationParser.parse(
      '',
      '0.5 mi · Keep left towards Outer Ring Rd',
      '1 hr 12 min · 12.3 km',
    );
    expect(step, isNotNull);
    expect(step!.metresToTurn, 805);
    expect(step.clusterText, 'Outer Ring Rd');
    expect(step.minutesLeft, 72);
    expect(step.metresLeft, 12300);
    expect(step.maneuver, MapsNavigationParser.clusterArrow(19)); // keep left -> 2
  });

  test('Ignores transient rerouting and GPS searching banners', () {
    expect(MapsNavigationParser.parse('Rerouting...', '', ''), isNull);
    expect(MapsNavigationParser.parse('Searching for GPS signal', '', ''), isNull);
    expect(MapsNavigationParser.parse('', '', ''), isNull);
  });

  test('Uses iconArrowHint fallback when Maps omits turn keyword', () {
    final step = MapsNavigationParser.parse(
      '550 m',
      'MG Road',
      '12 min (4.1 km)',
      iconArrowHint: 'left',
    );
    expect(step, isNotNull);
    expect(step!.metresToTurn, 550);
    expect(step.clusterText, 'MG Road');
    expect(step.maneuver, MapsNavigationParser.clusterArrow(0)); // left -> 1
  });

  test('Handles distance-only notification when iconArrowHint is present', () {
    final step = MapsNavigationParser.parse(
      '400 m',
      '',
      'MG Road\n8 min (2.5 km)',
      iconArrowHint: 'right',
    );
    expect(step, isNotNull);
    expect(step!.metresToTurn, 400);
    expect(step.clusterText, 'MG Road');
    expect(step.maneuver, MapsNavigationParser.clusterArrow(3)); // right -> 10
  });

  test('Explicit text direction takes precedence over iconArrowHint', () {
    final step = MapsNavigationParser.parse(
      '200 m',
      'Turn right onto NH44',
      '5 min (1.2 km)',
      iconArrowHint: 'left',
    );
    expect(step, isNotNull);
    expect(step!.maneuver, MapsNavigationParser.clusterArrow(3)); // right -> 10
  });
}
