import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/api/api.dart';

/// A fake Chikitsync API. Records every request it gets.
class FakeServer {
  final requests = <http.Request>[];
  final routes = <String, FutureOr<Object?> Function(http.Request)>{};

  void on(String route, FutureOr<Object?> Function(http.Request) reply) => routes[route] = reply;

  Api get api => Api(
        token: () => 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          final reply = routes['${request.method} ${request.url.path}'];
          if (reply == null) return http.Response(jsonEncode({'detail': 'Not found'}), 404);
          final body = await reply(request);
          if (body is http.Response) return body;
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
        }),
      );
}

Widget app(Widget child) => MaterialApp(home: child);

/// A phone screen long enough that a whole form is built without scrolling.
void tall(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 4000);
  addTearDown(tester.view.reset);
}
