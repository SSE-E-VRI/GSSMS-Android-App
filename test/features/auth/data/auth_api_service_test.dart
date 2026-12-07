import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/features/auth/data/auth_api_service.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_exceptions.dart';
import 'package:mocktail/mocktail.dart';

class MockDio extends Mock implements Dio {}

void main() {
  group('AuthApiService', () {
    late MockDio mockDio;
    late AuthApiService apiService;

    setUp(() {
      mockDio = MockDio();
      apiService = AuthApiService(mockDio);
    });

    test('network failures show a safe message instead of transport internals', () async {
      when(() => mockDio.post<Map<String, dynamic>>(
        '/api/v1/auth/login/', data: {'username': 'test_user', 'password': 'password123'},
      )).thenThrow(DioException(
        requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
        type: DioExceptionType.connectionError,
        message: 'private transport diagnostics',
      ));
      await expectLater(apiService.login(username: 'test_user', password: 'password123'),
        throwsA(isA<NetworkAuthException>().having((e) => e.message, 'safe message',
          'Network connection failed. Please check your connectivity.')));
    });

    test('login returns AuthTokens on 200 response', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'test_user', 'password': 'password123'},
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          statusCode: 200,
          data: {'access': 'jwt_access', 'refresh': 'jwt_refresh'},
        ),
      );

      final tokens = await apiService.login(
        username: 'test_user',
        password: 'password123',
      );

      expect(tokens.accessToken, 'jwt_access');
      expect(tokens.refreshToken, 'jwt_refresh');
    });

    Future<void> Function() _loginFailing(int status, Object data) => () {
          when(
            () => mockDio.post<Map<String, dynamic>>(
              '/api/v1/auth/login/',
              data: {'username': 'u', 'password': 'p'},
            ),
          ).thenThrow(DioException(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            response: Response(
              requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
              statusCode: status,
              data: data,
            ),
          ));
          return apiService.login(username: 'u', password: 'p');
        };

    test('login maps list-shaped detail "Invalid credentials" to InvalidCredentialsException', () async {
      await expectLater(
        _loginFailing(400, {'detail': ['Invalid credentials']})(),
        throwsA(isA<InvalidCredentialsException>()
            .having((e) => e.message, 'message', 'Invalid credentials')),
      );
    });

    test('login lockout HTTP 429 maps to RateLimitExceededException with a clear message', () async {
      await expectLater(
        _loginFailing(429, {'detail': 'Too many failed login attempts. Please try again later.'})(),
        throwsA(isA<RateLimitExceededException>()),
      );
    });

    test('OTP login TOTP_REQUIRED maps to a clear message, not a generic error', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/otp/login/',
          data: {'email': 'a@b.com', 'otp_code': '123456', 'purpose': 'LOGIN'},
        ),
      ).thenThrow(DioException(
        requestOptions: RequestOptions(path: '/api/v1/auth/otp/login/'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/auth/otp/login/'),
          statusCode: 400,
          data: {'error': 'A TOTP code is required for this account.', 'code': 'TOTP_REQUIRED'},
        ),
      ));
      await expectLater(
        apiService.loginWithOtp(email: 'a@b.com', otp: '123456'),
        throwsA(isA<AuthException>()
            .having((e) => e.code, 'code', 'TOTP_REQUIRED')
            .having((e) => e.message, 'message', contains('authenticator'))),
      );
    });

    test('login throws InvalidCredentialsException on 400 invalid password', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'test_user', 'password': 'wrong_password'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 400,
            data: {'detail': 'Invalid password'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'test_user', password: 'wrong_password'),
        throwsA(isA<InvalidCredentialsException>()),
      );
    });

    test('login throws TwoFactorRequiredException on 2FA_REQUIRED error', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'test_user', 'password': 'password123'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 400,
            data: {'detail': '2FA_REQUIRED', 'code': '2FA_REQUIRED'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'test_user', password: 'password123'),
        throwsA(isA<TwoFactorRequiredException>()),
      );
    });

    test('login throws InvalidOtpException on INVALID_OTP error', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'test_user', 'password': 'password123', 'otp': '000000'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 400,
            data: {'detail': 'Invalid 2FA Code', 'code': 'INVALID_OTP'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'test_user', password: 'password123', otp: '000000'),
        throwsA(isA<InvalidOtpException>()),
      );
    });

    test('login throws RateLimitExceededException on RATE_LIMIT_EXCEEDED', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'test_user', 'password': 'password123'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 400,
            data: {'detail': 'Too many attempts', 'code': 'RATE_LIMIT_EXCEEDED'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'test_user', password: 'password123'),
        throwsA(isA<RateLimitExceededException>()),
      );
    });

    test('login and refresh throw GuestExpiredException on 401 GUEST_EXPIRED', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'guest_user', 'password': 'password123'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 401,
            data: {'detail': 'Demo access has expired.', 'code': 'GUEST_EXPIRED'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'guest_user', password: 'password123'),
        throwsA(isA<GuestExpiredException>()),
      );
    });

    test('refresh throws UnauthorizedException on generic 401 without GUEST_EXPIRED', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh/',
          data: {'refresh': 'invalid_token'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/refresh/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/refresh/'),
            statusCode: 401,
            data: {'detail': 'Token is invalid or expired'},
          ),
        ),
      );

      expect(
        () => apiService.refreshToken('invalid_token'),
        throwsA(isA<UnauthorizedException>()),
      );
    });

    test('throws ForbiddenException on HTTP 403', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/login/',
          data: {'username': 'forbidden_user', 'password': 'password123'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 403,
            data: {'detail': 'Permission denied'},
          ),
        ),
      );

      expect(
        () => apiService.login(username: 'forbidden_user', password: 'password123'),
        throwsA(isA<ForbiddenException>()),
      );
    });

    test('refreshToken preserves existing refresh token if not returned by server', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '/api/v1/auth/refresh/',
          data: {'refresh': 'existing_refresh_token'},
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/api/v1/auth/refresh/'),
          statusCode: 200,
          data: {'access': 'new_jwt_access'},
        ),
      );

      final tokens = await apiService.refreshToken('existing_refresh_token');
      expect(tokens.accessToken, 'new_jwt_access');
      expect(tokens.refreshToken, 'existing_refresh_token');
    });

    test('getUser calls GET /api/v1/users/{id}/', () async {
      when(() => mockDio.get('/api/v1/users/7/')).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/api/v1/users/7/'),
          statusCode: 200,
          data: {
            'id': 7,
            'username': 'srdee',
            'email': 'srdee@example.com',
            'phone_number': '999',
            'designation': 'SrDEE',
          },
        ),
      );

      final data = await apiService.getUser(7);
      expect(data['username'], 'srdee');
      expect(data['designation'], 'SrDEE');
    });

    test('updateUser PATCHes personal fields to /api/v1/users/{id}/', () async {
      registerFallbackValue(<String, dynamic>{});
      when(
        () => mockDio.patch('/api/v1/users/7/', data: any(named: 'data')),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/api/v1/users/7/'),
          statusCode: 200,
          data: {'id': 7, 'email': 'new@example.com'},
        ),
      );

      await apiService.updateUser(7, {
        'email': 'new@example.com',
        'phone_number': '111',
        'designation': 'SrDEE',
      });

      verify(
        () => mockDio.patch(
          '/api/v1/users/7/',
          data: {
            'email': 'new@example.com',
            'phone_number': '111',
            'designation': 'SrDEE',
          },
        ),
      ).called(1);
    });

    group('error message sanitisation (M1 audit fix)', () {
      Future<void> expectLoginThrows(AuthException expected, Response response) async {
        when(
          () => mockDio.post<Map<String, dynamic>>(
            '/api/v1/auth/login/',
            data: any(named: 'data'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            response: response,
          ),
        );
        try {
          await apiService.login(username: 'u', password: 'p');
          fail('expected AuthException');
        } on AuthException catch (e) {
          expect(e.runtimeType, expected.runtimeType);
          expect(e.code, expected.code);
          expect(e.message, expected.message);
        }
      }

      test('never surfaces a raw HTML gateway error page', () async {
        await expectLoginThrows(
          const AuthException(
            'The service is temporarily unavailable. Please try again.',
            code: 'SERVICE_UNAVAILABLE',
          ),
          Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 502,
            data: '<html><body>502 Bad Gateway nginx/1.18</body></html>',
          ),
        );
      });

      for (final status in [500, 503, 504]) {
        test('$status maps to SERVICE_UNAVAILABLE so startup can go offline',
            () async {
          await expectLoginThrows(
            const AuthException(
              'The service is temporarily unavailable. Please try again.',
              code: 'SERVICE_UNAVAILABLE',
            ),
            Response(
              requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
              statusCode: status,
              data: {'detail': 'upstream error'},
            ),
          );
        });
      }

      test('401 SESSION_REVOKED maps to SessionRevokedException (MOB-14)',
          () async {
        await expectLoginThrows(
          const SessionRevokedException(),
          Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 401,
            data: {'code': 'SESSION_REVOKED', 'detail': 'Session revoked'},
          ),
        );
      });

      test('plain 502 no longer misreports as EMAIL_DELIVERY_FAILED', () async {
        await expectLoginThrows(
          const AuthException(
            'The service is temporarily unavailable. Please try again.',
            code: 'SERVICE_UNAVAILABLE',
          ),
          Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 502,
            data: {'detail': 'upstream error'},
          ),
        );
      });

      test('server-declared EMAIL_DELIVERY_FAILED still mapped', () async {
        await expectLoginThrows(
          const AuthException(
            'Could not send the verification email.',
            code: 'EMAIL_DELIVERY_FAILED',
          ),
          Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 502,
            data: {'detail': 'Could not send the verification email.', 'code': 'EMAIL_DELIVERY_FAILED'},
          ),
        );
      });

      test('nested DRF field errors are flattened, not stringified', () async {
        await expectLoginThrows(
          const AuthException('Email: Enter a valid email address.'),
          Response(
            requestOptions: RequestOptions(path: '/api/v1/auth/login/'),
            statusCode: 400,
            data: {
              'email': ['Enter a valid email address.'],
            },
          ),
        );
      });
    });
  });
}
