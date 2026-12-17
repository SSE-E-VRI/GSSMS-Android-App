import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/features/complaints/data/complaint_api_service.dart';
import 'package:gssms_mobile/features/complaints/domain/models/complaint.dart';

class MockAdapter implements HttpClientAdapter {
  MockAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(dynamic data, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('ComplaintApiService REST Contract Tests', () {
    late Dio dio;
    late ComplaintApiService apiService;

    setUp(() {
      dio = Dio(BaseOptions(baseUrl: 'https://gssms.share.zrok.io'));
      apiService = ComplaintApiService(dio);
    });

    test('CAMC does not offer duplicate calls or writes for inactive firms', () async {
      for (final entry in {
        CamcEligibility.existing: {'applicable': true, 'has_call': true, 'firm_active': true},
        CamcEligibility.inactive: {'applicable': true, 'firm_active': false},
        CamcEligibility.unavailable: {'applicable': false},
      }.entries) {
        dio.httpClientAdapter = MockAdapter((options) async => _json(entry.value, 200));
        expect(await apiService.camcEligibility(7), entry.key);
      }
    });

    test('CAMC checks eligibility and posts then patches only new milestones', () async {
      final methods = <String>[];
      dio.httpClientAdapter = MockAdapter((options) async {
        methods.add(options.method);
        if (options.method == 'GET') {
          expect(options.path, '/api/v1/complaints/7/camc-eligibility/');
          return _json({'applicable': true, 'firm_active': true}, 200);
        }
        expect(options.path, '/api/v1/complaints/7/camc-call/');
        return _json({'id': 5, 'complaint': 7, ...options.data as Map},
            options.method == 'POST' ? 201 : 200);
      });
      expect(await apiService.camcEligibility(7), CamcEligibility.eligible);
      final call = await apiService.saveCamcCall(7,
          {'intimated_at': '2026-01-01T01:00:00Z'}, update: false);
      expect(call.notifiedAt, isNotNull);
      final updated = await apiService.saveCamcCall(7,
          {'arrived_at': '2026-01-01T02:00:00Z'}, update: true);
      expect(updated.arrivedAt, isNotNull);
      expect(methods, ['GET', 'POST', 'PATCH']);
    });

    test('getComplaints sends exclude_status when given', () async {
      dio.httpClientAdapter = MockAdapter((options) async {
        expect(options.path, '/api/v1/complaints/');
        expect(options.queryParameters['exclude_status'], 'CLOSED');
        expect(options.queryParameters.containsKey('status'), isFalse);
        return _json([], 200);
      });

      final complaints = await apiService.getComplaints(excludeStatus: 'CLOSED');
      expect(complaints, isEmpty);
    });

    test('getComplaints calls GET /api/v1/complaints/ with query filters', () async {
      dio.httpClientAdapter = MockAdapter((options) async {
        expect(options.path, '/api/v1/complaints/');
        expect(options.queryParameters['status'], 'OPEN');
        expect(options.queryParameters['start_date'], '2026-09-01');
        expect(options.queryParameters['end_date'], '2026-09-07');
        return _json([
          {
            'id': 10,
            'title': 'Test Issue',
            'status': 'OPEN',
            'severity': 'MEDIUM',
          }
        ], 200);
      });

      final complaints = await apiService.getComplaints(
        status: 'OPEN',
        dateFrom: '2026-09-01',
        dateTo: '2026-09-07',
      );
      expect(complaints.length, 1);
      expect(complaints[0].id, 10);
      expect(complaints[0].status, ComplaintStatus.open);
    });

    test('createComplaint calls POST /api/v1/complaints/ and returns created record', () async {
      dio.httpClientAdapter = MockAdapter((options) async {
        expect(options.path, '/api/v1/complaints/');
        expect(options.method, 'POST');
        final data = options.data as Map<String, dynamic>;
        expect(data['title'], 'New Failure');

        return _json({
          'id': 11,
          'title': 'New Failure',
          'status': 'OPEN',
          'severity': 'HIGH',
        }, 201);
      });

      final created = await apiService.createComplaint({
        'title': 'New Failure',
        'description': 'Description',
        'department': 'ELECTRICAL',
      });

      expect(created.id, 11);
      expect(created.title, 'New Failure');
    });
  });
}
