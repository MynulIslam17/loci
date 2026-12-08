import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/explore_activity/data/repositories/explore_activity_repository.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/task_controller.dart';

/// Answers each search when the test completes its gate.
class GatedNetwork extends NetworkCaller {
  GatedNetwork() : super(onUnAuthorize: () {}, accessToken: () => '');
  final Map<String, Completer<NetworkResponse>> gates =
      <String, Completer<NetworkResponse>>{};
  final List<String> queries = <String>[];

  @override
  Future<NetworkResponse> getRequest({
    required String url,
    Map<String, dynamic>? queryParams,
    bool isRetry = false,
  }) {
    final String q = '${queryParams?['q']}';
    queries.add(q);
    return (gates[q] = Completer<NetworkResponse>()).future;
  }

  void answer(String q, List<String> titles) => gates[q]!.complete(
    NetworkResponse(
      isSuccess: true,
      statusCode: 200,
      body: <String, dynamic>{
        'data': <Map<String, dynamic>>[
          for (final String t in titles)
            <String, dynamic>{'_id': t, 'title': t, 'activityType': 'event'},
        ],
        'meta': <String, dynamic>{'hasNextPage': false},
      },
    ),
  );
}

void main() {
  late GatedNetwork network;
  late TaskController controller;

  setUp(() {
    network = GatedNetwork();
    controller = TaskController(
      ExploreActivityService(ExploreActivityRepository(network)),
    );
  });

  test('empty query: no request (the server requires one), a prompt instead', () async {
    await controller.fetchTasks(query: '', isRefresh: true);
    await controller.fetchTasks(query: '   ', isRefresh: true);
    expect(network.queries, isEmpty);
    expect(controller.awaitingQuery.value, isTrue);
    expect(controller.errorMessage.value, isNull);
    await controller.loadMoreTasks();
    expect(network.queries, isEmpty);
  });

  test('a slow answer for an older keystroke never overwrites newer results', () async {
    final Future<void> first = controller.fetchTasks(query: 'Q', isRefresh: true);
    final Future<void> second = controller.fetchTasks(query: 'QA', isRefresh: true);
    network.answer('QA', <String>['QA event']);
    await second;
    network.answer('Q', <String>['Quiz night', 'QA event']); // arrives late
    await first;
    expect(controller.taskList.map((t) => t.title), <String>['QA event']);
    expect(controller.isLoading.value, isFalse);
    expect(controller.awaitingQuery.value, isFalse);
  });

  test('clearing the search shows the prompt again', () async {
    final Future<void> f = controller.fetchTasks(query: 'QA', isRefresh: true);
    network.answer('QA', <String>['QA event']);
    await f;
    await controller.fetchTasks(query: '', isRefresh: true);
    expect(controller.taskList, isEmpty);
    expect(controller.awaitingQuery.value, isTrue);
  });
}
