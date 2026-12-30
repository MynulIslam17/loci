import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart';
import 'package:http/http.dart' as http;
import 'package:logger/logger.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/image_upload_preparer.dart';
import 'network_response.dart';

class NetworkCaller {
  final Logger _logger = Logger();

  final VoidCallback onUnAuthorize;
  final String Function() accessToken;
  final Future<bool> Function()? onRefreshToken;

  NetworkCaller({
    required this.onUnAuthorize,
    required this.accessToken,
    this.onRefreshToken,
  });

  /// Instagram / Facebook rule: if we already know the radio is down, do not
  /// open a socket. Likes still flip in the UI then revert from this failure;
  /// comments and other writes fail immediately instead of hanging ~30s.
  static const int offlineStatusCode = 0;

  NetworkResponse? _offlineResponse({bool isFromLogin = false}) {
    if (isFromLogin) return null;
    if (!ConnectivityService.isCurrentOffline) return null;
    _logger.d('Skipped request — device is offline');
    return NetworkResponse(
      isSuccess: false,
      statusCode: offlineStatusCode,
      errorMessage: AppErrorMessages.noInternet,
    );
  }

  // ===========================================================
  // CENTRAL STATUS CODE → ERROR MESSAGE RESOLVER
  // Controllers never need to touch a status code directly.
  // Prefers detailed field-level "errors" from the server,
  // then the server's own "message" field, then a fallback.
  // Non-JSON bodies (e.g. Cloudflare "error code: 502") still
  // resolve via status code — they never become FormatException.
  // ===========================================================
  /// Global hook for structured error codes (e.g. the subscription paywall).
  /// Runs once per failed response in this one place, so every feature gets
  /// it — not only the ones whose errors reach `SnackbarService.error`.
  static void Function(int statusCode, String code, String message)?
  onErrorCode;

  String? _reportErrorCode(int statusCode, Map<String, dynamic>? decoded) {
    final code = decoded?['code'];
    if (code is! String || code.isEmpty) return null;
    try {
      onErrorCode?.call(
        statusCode,
        code,
        _resolveErrorMessage(statusCode, decoded),
      );
    } catch (e) {
      _logger.w('onErrorCode hook failed: $e');
    }
    return code;
  }

  String _resolveErrorMessage(int statusCode, Map<String, dynamic>? decoded) {
    final code = decoded?['code'];
    if (code == 'SUBSCRIPTION_REQUIRED')
      return 'An active subscription is required for this action.';
    if (code == 'INSUFFICIENT_SPOTLIGHT_CREDITS')
      return 'Insufficient Spotlight credits.';
    final fieldErrors = _extractFieldErrors(decoded);
    if (fieldErrors != null) return fieldErrors;

    final serverMsg = decoded?['message'] as String?;
    return AppErrorMessages.forStatusCode(statusCode, serverMessage: serverMsg);
  }

  /// Safely decode JSON. Gateways often return plain text / HTML on 5xx.
  Map<String, dynamic>? _tryDecodeBody(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Flattens {"errors": {"field": ["msg1", ...]}} into a readable,
  /// line-separated list of messages. Returns null if none present.
  String? _extractFieldErrors(Map<String, dynamic>? decoded) {
    final errors = decoded?['errors'];
    if (errors is! Map) return null;

    final messages = <String>[];
    for (final value in errors.values) {
      if (value is List) {
        messages.addAll(value.map((e) => e.toString()));
      } else if (value is String) {
        messages.add(value);
      }
    }

    if (messages.isEmpty) return null;
    return messages.join('\n');
  }

  // ===========================================================
  // CENTRAL UNAUTHORIZED + REFRESH TOKEN HANDLER
  // ===========================================================
  Future<bool> _handle401({required String sentToken}) async {
    if (sentToken.isEmpty) return false;
    // A concurrent request may have refreshed the session while this request
    // was still in flight. Its retry can use the new token immediately.
    final currentToken = accessToken();
    if (currentToken.isNotEmpty && currentToken != sentToken) return true;
    if (onRefreshToken != null) {
      final refreshed = await onRefreshToken!();
      if (refreshed) return true;
    }
    onUnAuthorize();
    return false;
  }

  void _handleAuthErrors(int statusCode, {required bool hadToken}) {
    if (statusCode == 401 && hadToken) {
      onUnAuthorize();
    }
  }

  /// `GET /auth/me` answering 404 means the account behind a still-valid
  /// token no longer exists (e.g. deleted). Treat it as a dead session, the
  /// same as a 401, instead of leaving the user stuck half logged in.
  ///
  /// Only the API's own JSON error (`{"success": false, ...}`) counts: a
  /// plain/HTML 404 from a gateway or a misrouted deploy must never sign
  /// every user out.
  void _handleDeletedAccount(
    Uri uri,
    int statusCode,
    Map<String, dynamic>? decoded, {
    required bool hadToken,
  }) {
    if (statusCode == 404 &&
        hadToken &&
        uri.path.endsWith('/auth/me') &&
        decoded?['success'] == false) {
      _logger.w('Current user not found on server — signing out');
      onUnAuthorize();
    }
  }

  // ===========================================================
  // GET REQUEST
  // ===========================================================
  Future<NetworkResponse> getRequest({
    required String url,
    Map<String, dynamic>? queryParams,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse();
    if (offline != null) return offline;
    try {
      Uri uri = Uri.parse(url);

      // Merge queryParams into the URI if provided
      if (queryParams != null && queryParams.isNotEmpty) {
        final existingParams = Map<String, String>.from(uri.queryParameters);
        final newParams = queryParams.map(
          (key, value) => MapEntry(key, value.toString()),
        );
        existingParams.addAll(newParams);
        uri = uri.replace(queryParameters: existingParams);
      }

      final token = accessToken();
      final headers = {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      _logRequest(uri.toString(), null, headers);

      final response = await get(
        uri,
        headers: headers,
      ).timeout(const Duration(seconds: 30));

      _logResponse(uri.toString(), response);

      final decoded = _tryDecodeBody(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: response.statusCode,
          body: decoded,
        );
      }

      if (response.statusCode == 401 && token.isNotEmpty && !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await getRequest(
            url: url,
            queryParams: queryParams,
            isRetry: true,
          );
        }
      } else {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
        _handleDeletedAccount(
          uri,
          response.statusCode,
          decoded,
          hadToken: token.isNotEmpty,
        );
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: response.statusCode,
        errorMessage: _resolveErrorMessage(response.statusCode, decoded),
        errorCode: _reportErrorCode(response.statusCode, decoded),
      );
    } catch (e) {
      _logger.e('GET request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  /// GET whose successful body is plain text (e.g. CSV export).
  Future<String> getTextBody({
    required String url,
    bool isRetry = false,
  }) async {
    if (ConnectivityService.isCurrentOffline) {
      throw Exception(AppErrorMessages.noInternet);
    }
    try {
      final uri = Uri.parse(url);
      final token = accessToken();
      final headers = {if (token.isNotEmpty) 'Authorization': 'Bearer $token'};

      _logRequest(uri.toString(), null, headers);

      final response = await get(
        uri,
        headers: headers,
      ).timeout(const Duration(seconds: 30));

      _logResponse(uri.toString(), response);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.body;
      }

      final decoded = _tryDecodeBody(response.body);
      if (response.statusCode == 401 && token.isNotEmpty && !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await getTextBody(url: url, isRetry: true);
        }
      } else {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
      }
      throw Exception(_resolveErrorMessage(response.statusCode, decoded));
    } catch (e) {
      _logger.e('GET text request failed: $e');
      if (e is Exception) rethrow;
      throw Exception(_networkExceptionMessage(e));
    }
  }

  // ===========================================================
  // POST REQUEST
  // ===========================================================
  Future<NetworkResponse> postRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    String? overrideToken,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse(isFromLogin: isFromLogin);
    if (offline != null) return offline;
    try {
      final uri = Uri.parse(url);
      final sessionToken = accessToken();
      final token = overrideToken ?? sessionToken;
      final usesSessionToken =
          overrideToken == null || overrideToken == sessionToken;
      final headers = {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      _logRequest(
        url,
        url.endsWith('/subscriptions/verify') ? '[redacted]' : body,
        headers,
      );
      final response = await post(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ).timeout(const Duration(seconds: 30));

      _logResponse(url, response);

      final decoded = _tryDecodeBody(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: response.statusCode,
          body: decoded,
        );
      }

      if (response.statusCode == 401 &&
          token.isNotEmpty &&
          usesSessionToken &&
          !isFromLogin &&
          !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await postRequest(
            url: url,
            body: body,
            // The old explicit session token must not override the new one.
            isRetry: true,
          );
        }
      } else if (!isFromLogin && usesSessionToken) {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: response.statusCode,
        errorMessage: _resolveErrorMessage(response.statusCode, decoded),
        errorCode: _reportErrorCode(response.statusCode, decoded),
        body: decoded,
      );
    } catch (e) {
      _logger.e('POST request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  // ===========================================================
  // PATCH REQUEST
  // ===========================================================
  Future<NetworkResponse> patchRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse(isFromLogin: isFromLogin);
    if (offline != null) return offline;
    try {
      final uri = Uri.parse(url);
      final token = accessToken();
      final headers = {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      _logRequest(url, body, headers);
      final response = await patch(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ).timeout(const Duration(seconds: 30));

      _logResponse(url, response);

      final decoded = _tryDecodeBody(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: response.statusCode,
          body: decoded,
        );
      }

      if (response.statusCode == 401 &&
          token.isNotEmpty &&
          !isFromLogin &&
          !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await patchRequest(
            url: url,
            body: body,
            isFromLogin: isFromLogin,
            isRetry: true,
          );
        }
      } else if (!isFromLogin) {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: response.statusCode,
        errorMessage: _resolveErrorMessage(response.statusCode, decoded),
        errorCode: _reportErrorCode(response.statusCode, decoded),
      );
    } catch (e) {
      _logger.e('PATCH request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  // ===========================================================
  // PUT REQUEST
  // ===========================================================
  Future<NetworkResponse> putRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse(isFromLogin: isFromLogin);
    if (offline != null) return offline;
    try {
      final uri = Uri.parse(url);
      final token = accessToken();
      final headers = {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      _logRequest(url, body, headers);
      final response = await put(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ).timeout(const Duration(seconds: 30));

      _logResponse(url, response);

      final decoded = _tryDecodeBody(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: response.statusCode,
          body: decoded,
        );
      }

      if (response.statusCode == 401 &&
          token.isNotEmpty &&
          !isFromLogin &&
          !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await putRequest(
            url: url,
            body: body,
            isFromLogin: isFromLogin,
            isRetry: true,
          );
        }
      } else if (!isFromLogin) {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: response.statusCode,
        errorMessage: _resolveErrorMessage(response.statusCode, decoded),
        errorCode: _reportErrorCode(response.statusCode, decoded),
      );
    } catch (e) {
      _logger.e('PUT request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  // ===========================================================
  // DELETE REQUEST
  // ===========================================================
  Future<NetworkResponse> deleteRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse(isFromLogin: isFromLogin);
    if (offline != null) return offline;
    try {
      final uri = Uri.parse(url);
      final token = accessToken();
      final headers = {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      _logRequest(url, body, headers);
      final response = await delete(
        uri,
        headers: headers,
        body: body != null ? jsonEncode(body) : null,
      ).timeout(const Duration(seconds: 30));

      _logResponse(url, response);

      final decoded = _tryDecodeBody(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: response.statusCode,
          body: decoded,
        );
      }

      if (response.statusCode == 401 &&
          token.isNotEmpty &&
          !isFromLogin &&
          !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await deleteRequest(
            url: url,
            body: body,
            isFromLogin: isFromLogin,
            isRetry: true,
          );
        }
      } else if (!isFromLogin) {
        _handleAuthErrors(response.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: response.statusCode,
        errorMessage: _resolveErrorMessage(response.statusCode, decoded),
        errorCode: _reportErrorCode(response.statusCode, decoded),
        body: decoded,
      );
    } catch (e) {
      _logger.e('DELETE request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  // ===========================================================
  // MULTIPART REQUEST (POST / PATCH / PUT)
  // ===========================================================
  Future<NetworkResponse> multipartRequest({
    required String url,
    String method = 'POST',
    Map<String, String>? fields,
    Map<String, File>? files,
    Map<String, List<File>>? multiFiles, // for multiple files with the same key
    Map<String, String>? headers,
    bool isFromLogin = false,
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse();
    if (offline != null) return offline;
    try {
      final uri = Uri.parse(url);
      final token = accessToken();
      final request = http.MultipartRequest(method.toUpperCase(), uri);

      if (headers != null) request.headers.addAll(headers);
      if (token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (fields != null) request.fields.addAll(fields);

      if (files != null) {
        for (final entry in files.entries) {
          request.files.add(await _buildMultipartFile(entry.key, entry.value));
        }
      }

      // ADD THIS BLOCK (multiple files support ( optional)) ===========================================
      if (multiFiles != null) {
        for (final entry in multiFiles.entries) {
          final key = entry.key;
          final fileList = entry.value;

          for (final file in fileList) {
            request.files.add(await _buildMultipartFile(key, file));
          }
        }
      }

      _logMultipartRequest(url, fields, files, multiFiles, request.headers);

      final streamed = await request.send().timeout(
        const Duration(seconds: 120),
      );

      final responseBody = await streamed.stream.bytesToString();
      final decoded = _tryDecodeBody(responseBody);

      // Wrap for logging. Force UTF-8: the default Response(String) constructor
      // re-encodes the body as Latin-1, which throws "Contains invalid
      // characters" on non-Latin scripts (e.g. Bengali) — turning a successful
      // response into a false failure.
      final logResponse = Response(
        responseBody,
        streamed.statusCode,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        reasonPhrase: streamed.reasonPhrase ?? '',
      );
      _logResponse(url, logResponse);

      if (streamed.statusCode == 200 ||
          streamed.statusCode == 201 ||
          streamed.statusCode == 204) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: streamed.statusCode,
          body: decoded,
        );
      }

      if (streamed.statusCode == 401 &&
          token.isNotEmpty &&
          !isFromLogin &&
          !isRetry) {
        final refreshed = await _handle401(sentToken: token);
        if (refreshed) {
          return await multipartRequest(
            url: url,
            method: method,
            fields: fields,
            files: files,
            multiFiles: multiFiles,
            headers: headers,
            isFromLogin: isFromLogin,
            isRetry: true,
          );
        }
      } else if (!isFromLogin) {
        _handleAuthErrors(streamed.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: streamed.statusCode,
        errorMessage: _resolveErrorMessage(streamed.statusCode, decoded),
        errorCode: _reportErrorCode(streamed.statusCode, decoded),
        body: decoded,
      );
    } catch (e) {
      _logger.e('MULTIPART request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    }
  }

  // ===========================================================
  // MULTIPART UPLOAD WITH PROGRESS + CANCEL (chat attachments)
  // ===========================================================
  /// Uploads pre-built [parts] as `multipart/form-data`.
  ///
  /// Unlike [multipartRequest], the caller decides each part's filename and
  /// content type: the server sorts attachments by MIME type, so a voice note
  /// must arrive as `audio/wav`, not as the `octet-stream` the generic helper
  /// falls back to. [onProgress] reports 0..1 as bytes leave the device, and
  /// completing [abortTrigger] cancels the request mid-flight.
  Future<NetworkResponse> uploadMultipart({
    required String url,
    required List<UploadPart> parts,
    Map<String, String>? fields,
    String method = 'POST',
    void Function(double progress)? onProgress,
    Future<void>? abortTrigger,
    Duration stallTimeout = const Duration(seconds: 60),
    Duration responseTimeout = const Duration(minutes: 3),
    bool isRetry = false,
  }) async {
    final offline = _offlineResponse();
    if (offline != null) return offline;
    final token = accessToken();

    // No overall deadline: a large video on a slow uplink can take many
    // minutes and is still healthy. The request is abandoned only when no
    // bytes move for [stallTimeout], or when the server takes longer than
    // [responseTimeout] to answer after the last byte (it stores the file
    // in S3 before replying).
    final abort = Completer<void>();
    var cancelledByCaller = false;
    var stalled = false;
    // True once the last byte has left: a timeout from then on means the
    // server never answered, not that the network stopped moving.
    var awaitingResponse = false;
    var noAnswer = false;
    Timer? watchdog;
    void arm(Duration after) {
      watchdog?.cancel();
      watchdog = Timer(after, () {
        stalled = true;
        noAnswer = awaitingResponse;
        if (!abort.isCompleted) abort.complete();
      });
    }

    unawaited(
      abortTrigger?.then((_) {
        cancelledByCaller = true;
        if (!abort.isCompleted) abort.complete();
      }),
    );

    try {
      final request = _ProgressMultipartRequest(
        method.toUpperCase(),
        Uri.parse(url),
        abortTrigger: abort.future,
        onBytes: (sent, total) {
          awaitingResponse = sent >= total;
          arm(awaitingResponse ? responseTimeout : stallTimeout);
          onProgress?.call(total > 0 ? sent / total : 0);
        },
      );
      if (token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (fields != null) request.fields.addAll(fields);
      for (final part in parts) {
        // Streamed from disk: a 50 MB video is never held in memory whole,
        // and progress follows the bytes as the socket takes them.
        request.files.add(
          http.MultipartFile(
            part.field,
            part.file.openRead(),
            part.length,
            filename: part.filename,
            contentType: MediaType.parse(part.mimeType),
          ),
        );
      }
      _logger.i(
        'UPLOAD $url · ${parts.length} part(s) · '
        '${parts.fold<int>(0, (s, p) => s + p.length)} bytes',
      );

      arm(stallTimeout);
      final streamed = await request.send();
      final responseBody = await streamed.stream.bytesToString();
      watchdog?.cancel();
      final decoded = _tryDecodeBody(responseBody);

      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        return NetworkResponse(
          isSuccess: true,
          statusCode: streamed.statusCode,
          body: decoded,
        );
      }

      if (streamed.statusCode == 401 && token.isNotEmpty && !isRetry) {
        if (await _handle401(sentToken: token)) {
          return await uploadMultipart(
            url: url,
            parts: parts,
            fields: fields,
            method: method,
            onProgress: onProgress,
            abortTrigger: abortTrigger,
            stallTimeout: stallTimeout,
            responseTimeout: responseTimeout,
            isRetry: true,
          );
        }
      } else {
        _handleAuthErrors(streamed.statusCode, hadToken: token.isNotEmpty);
      }

      return NetworkResponse(
        isSuccess: false,
        statusCode: streamed.statusCode,
        errorMessage: streamed.statusCode == 413
            ? (decoded?['code'] == 'LIMIT_FILE_COUNT'
                  ? 'Too many files in one message.'
                  : 'That file is too large to send.')
            : _resolveErrorMessage(streamed.statusCode, decoded),
        errorCode: _reportErrorCode(streamed.statusCode, decoded),
        body: decoded,
      );
    } on http.RequestAbortedException {
      if (stalled && !cancelledByCaller) {
        _logger.w(
          noAnswer
              ? 'UPLOAD sent, no answer in ${responseTimeout.inSeconds}s: $url'
              : 'UPLOAD stalled, abandoned: $url',
        );
        return NetworkResponse(
          isSuccess: false,
          statusCode: noAnswer ? uploadNoAnswerStatusCode : -1,
          errorMessage:
              'The upload stopped. Check your connection and try again.',
        );
      }
      return NetworkResponse(
        isSuccess: false,
        statusCode: uploadCancelledStatusCode,
        errorMessage: 'Upload cancelled',
      );
    } catch (e) {
      _logger.e('UPLOAD request failed: $e');
      return NetworkResponse(
        isSuccess: false,
        statusCode: -1,
        errorMessage: _networkExceptionMessage(e),
      );
    } finally {
      watchdog?.cancel();
    }
  }

  /// Status code of an [uploadMultipart] the caller aborted.
  static const int uploadCancelledStatusCode = -2;

  /// Every byte was sent but the server didn't answer within the response
  /// timeout. Retryable like any network failure; callers may also read it as
  /// "the server chokes on this file" (see the m4a voice fallback).
  static const int uploadNoAnswerStatusCode = -3;

  /// Builds a multipart part from bytes so iOS TestFlight can still upload
  /// after the original picker path is no longer readable.
  /// Images are sent as JPEG/PNG; PDFs and docs keep their real type.
  Future<http.MultipartFile> _buildMultipartFile(
    String field,
    File file,
  ) async {
    var bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Selected file could not be read');
    }

    if (ImageUploadPreparer.looksLikeImage(bytes, file.path)) {
      final isJpeg = _isJpeg(bytes);
      final isPng = _isPng(bytes);
      if (!isJpeg && !isPng) {
        final prepared = await ImageUploadPreparer.fromBytes(
          bytes,
          sourcePath: file.path,
        );
        bytes = await prepared.readAsBytes();
      }
      final sendPng = _isPng(bytes) && !_isJpeg(bytes);
      return http.MultipartFile.fromBytes(
        field,
        bytes,
        filename: sendPng ? 'image.png' : 'image.jpg',
        contentType: sendPng
            ? MediaType('image', 'png')
            : MediaType('image', 'jpeg'),
      );
    }

    final originalName = file.path.split(RegExp(r'[/\\]')).last;
    final fileName = originalName.contains('.') ? originalName : 'file.bin';
    return http.MultipartFile.fromBytes(
      field,
      bytes,
      filename: fileName,
      contentType: _contentTypeFor(fileName, bytes),
    );
  }

  bool _isJpeg(List<int> bytes) =>
      bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  bool _isPng(List<int> bytes) =>
      bytes.length > 3 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;

  MediaType _contentTypeFor(String fileName, List<int> bytes) {
    final lower = fileName.toLowerCase();
    final isPdf =
        lower.endsWith('.pdf') ||
        (bytes.length > 3 &&
            bytes[0] == 0x25 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x44 &&
            bytes[3] == 0x46);
    if (isPdf) return MediaType('application', 'pdf');
    if (lower.endsWith('.doc')) return MediaType('application', 'msword');
    if (lower.endsWith('.docx')) {
      return MediaType(
        'application',
        'vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
    }
    return MediaType('application', 'octet-stream');
  }

  // ===========================================================
  // EXCEPTION → USER-FRIENDLY MESSAGE
  // Converts dart:io and other common exceptions to readable strings.
  // ===========================================================
  String _networkExceptionMessage(Object e) {
    if (e is TimeoutException) return AppErrorMessages.timeout;
    if (e is SocketException) return AppErrorMessages.noInternet;
    if (e is HttpException) return AppErrorMessages.network;
    // FormatException used to surface as "Unexpected server response" —
    // treat it as a transient server/gateway failure instead.
    if (e is FormatException) return AppErrorMessages.serverUnavailable;
    return AppErrorMessages.sanitize(e);
  }

  // ===========================================================
  // LOGGING
  // ===========================================================
  /// Never print credentials, even in debug logs (they end up in device
  /// logs, crash reports and screenshots).
  static Map<String, String>? _redactHeaders(Map<String, String>? headers) {
    if (headers == null) return null;
    return headers.map(
      (String key, String value) => MapEntry<String, String>(
        key,
        const <String>{
              'authorization',
              'cookie',
              'x-refresh-token',
            }.contains(key.toLowerCase())
            ? '<redacted>'
            : value,
      ),
    );
  }

  void _logRequest(String url, dynamic body, Map<String, String>? headers) {
    _logger.i('''
================== REQUEST ========================
URL     : $url
HEADERS : ${_redactHeaders(headers)}
BODY    : $body
====================================================''');
  }

  void _logMultipartRequest(
    String url,
    Map<String, String>? fields,
    Map<String, File>? files,
    Map<String, List<File>>? multiFiles,
    Map<String, String>? headers,
  ) {
    _logger.i('''
================== MULTIPART REQUEST ==============
URL     : $url
HEADERS : ${_redactHeaders(headers)}
FIELDS  : $fields
====================================================''');

    // SINGLE FILES (logo etc.)
    if (files != null && files.isNotEmpty) {
      _logger.i("SINGLE FILES:");
      files.forEach((key, file) {
        _logger.i(" - $key => ${file.path.split('/').last}");
      });
    }

    // MULTI FILES (attachments etc.)
    if (multiFiles != null && multiFiles.isNotEmpty) {
      _logger.i("MULTI FILES:");
      multiFiles.forEach((key, fileList) {
        _logger.i(" - $key =>");
        for (final file in fileList) {
          _logger.i("    • ${file.path.split('/').last}");
        }
      });
    }

    _logger.i("====================================================");
  }

  void _logResponse(String url, Response response) {
    _logger.i('''
================== RESPONSE =======================
URL         : $url
STATUS CODE : ${response.statusCode}
BODY        : ${response.body}
====================================================''');
  }
}

/// One file of a [NetworkCaller.uploadMultipart] request.
class UploadPart {
  const UploadPart({
    required this.field,
    required this.file,
    required this.length,
    required this.filename,
    required this.mimeType,
  });

  final String field;

  /// Read lazily, in chunks, while the request is sent.
  final File file;
  final int length;
  final String filename;
  final String mimeType;
}

/// A multipart request that reports upload progress and can be aborted.
///
/// Progress is counted as the encoded body is pulled by the HTTP client, which
/// tracks bytes handed to the socket closely enough for a progress ring.
class _ProgressMultipartRequest extends http.MultipartRequest
    with http.Abortable {
  _ProgressMultipartRequest(
    super.method,
    super.url, {
    this.onBytes,
    this.abortTrigger,
  });

  /// Called with (bytes sent, total) as the body is consumed, at most once
  /// per whole percent so a large video doesn't fire thousands of rebuilds.
  final void Function(int sent, int total)? onBytes;

  @override
  final Future<void>? abortTrigger;

  @override
  http.ByteStream finalize() {
    final stream = super.finalize();
    final callback = onBytes;
    if (callback == null) return stream;
    final total = contentLength;
    var sent = 0;
    var lastPercent = -1;
    return http.ByteStream(
      stream.transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (chunk, sink) {
            sent += chunk.length;
            final percent = total > 0 ? (sent * 100 ~/ total) : 0;
            if (percent != lastPercent || sent >= total) {
              lastPercent = percent;
              callback(sent, total);
            }
            sink.add(chunk);
          },
        ),
      ),
    );
  }
}
