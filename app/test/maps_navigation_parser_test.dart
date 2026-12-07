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
}
