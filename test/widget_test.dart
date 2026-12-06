import 'package:flutter_test/flutter_test.dart';
import 'package:interfone_moto/ui/theme.dart';

void main() {
  test('tema escuro é criado', () {
    expect(buildTheme().useMaterial3, isTrue);
  });
}
