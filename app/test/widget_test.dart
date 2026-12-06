import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/api.dart';

void main() {
  test('version compare', () {
    expect(isNewer('1.0.1', '1.0.0'), true);
    expect(isNewer('1.0.0', '1.0.0'), false);
    expect(Api.extractUrl('dekho https://youtu.be/abc ok'), 'https://youtu.be/abc');
  });
}
