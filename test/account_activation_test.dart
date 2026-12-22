import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';

void main() {
  group('AuthStateService.isAccountActiveFromData', () {
    test('treats legacy accounts without status/isActive fields as active', () {
      expect(AuthStateService.isAccountActiveFromData(null), isTrue);
      expect(AuthStateService.isAccountActiveFromData({}), isTrue);
      expect(
        AuthStateService.isAccountActiveFromData({'email': 'a@b.com'}),
        isTrue,
      );
    });

    test('returns true for explicitly active accounts', () {
      expect(
        AuthStateService.isAccountActiveFromData({
          'isActive': true,
          'status': 'Active',
        }),
        isTrue,
      );
    });

    test('returns false when isActive is false or status is Deactivated/Inactive', () {
      expect(
        AuthStateService.isAccountActiveFromData({'isActive': false}),
        isFalse,
      );
      expect(
        AuthStateService.isAccountActiveFromData({'status': 'Deactivated'}),
        isFalse,
      );
      expect(
        AuthStateService.isAccountActiveFromData({'status': 'inactive'}),
        isFalse,
      );
      expect(
        AuthStateService.isAccountActiveFromData({
          'isActive': true,
          'status': 'deactivated',
        }),
        isFalse,
      );
    });
  });

  group('AuthStateService.isEngineerStatusActive', () {
    test('allows login only when status is Active and isActive is not false', () {
      expect(
        AuthStateService.isEngineerStatusActive({'status': 'Active'}),
        isTrue,
      );
      expect(
        AuthStateService.isEngineerStatusActive({
          'status': 'Active',
          'isActive': true,
        }),
        isTrue,
      );
    });

    test('denies login when status is Deactivated, missing, invalid, or isActive is false', () {
      expect(
        AuthStateService.isEngineerStatusActive({
          'status': 'Deactivated',
          'isActive': true,
        }),
        isFalse,
      );
      expect(
        AuthStateService.isEngineerStatusActive({'isActive': true}),
        isFalse,
      );
      expect(
        AuthStateService.isEngineerStatusActive({'status': 'unknown'}),
        isFalse,
      );
      expect(
        AuthStateService.isEngineerStatusActive({
          'status': 'Active',
          'isActive': false,
        }),
        isFalse,
      );
      expect(AuthStateService.isEngineerStatusActive(null), isFalse);
    });
  });

  group('AuthStateService.isCustomerStatusActive', () {
    test('allows login only when status is Active and isActive is not false', () {
      expect(
        AuthStateService.isCustomerStatusActive({'status': 'Active'}),
        isTrue,
      );
      expect(
        AuthStateService.isCustomerStatusActive({
          'status': 'Active',
          'isActive': true,
        }),
        isTrue,
      );
    });

    test('denies login when status is Deactivated, missing, invalid, or isActive is false', () {
      expect(
        AuthStateService.isCustomerStatusActive({
          'status': 'Deactivated',
          'isActive': true,
        }),
        isFalse,
      );
      expect(
        AuthStateService.isCustomerStatusActive({'isActive': true}),
        isFalse,
      );
      expect(
        AuthStateService.isCustomerStatusActive({'status': 'unknown'}),
        isFalse,
      );
      expect(
        AuthStateService.isCustomerStatusActive({
          'status': 'Active',
          'isActive': false,
        }),
        isFalse,
      );
      expect(AuthStateService.isCustomerStatusActive(null), isFalse);
    });
  });
}
