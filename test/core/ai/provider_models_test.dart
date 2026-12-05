import "package:dio/dio.dart";
import "package:flutter_test/flutter_test.dart";
import "package:tixun/core/ai/ai_types.dart";
import "package:tixun/core/ai/provider_models.dart";
import "package:tixun/core/l10n/app_error.dart";

import "../../support/chatgpt_fixture.dart";

void main() {
  group("parseProviderModels", () {
    test("parses TokenHub /v1/models payload and filters offline entries", () {
      final catalog = parseProviderModels({
        "object": "list",
        "data": [
          {
            "id": "hy4",
            "object": "model",
            "name": "Hunyuan 4",
            "created": 1783267200,
            "status": "online",
          },
          {
            "id": "hy4-flash",
            "object": "model",
            "name": "hy4-flash",
            "status": "online",
          },
          {
            "id": "hy4",
            "object": "model",
            "name": "Duplicate",
            "status": "online",
          },
          {
            "id": "old-model",
            "object": "model",
            "name": "Old Model",
            "status": "offline",
          },
        ],
      });

      expect(catalog.models.map((m) => m.id), ["hy4", "hy4-flash"]);
      expect(catalog.models.first.name, "Hunyuan 4");
      expect(catalog.models.first.supportsVision, isNull);
      expect(catalog.models.first.supportsThinking, isNull);
      expect(catalog.models.first.supportsTools, isNull);
      expect(catalog.models.first.reasoningEfforts, isNull);
      expect(catalog.models.first.contextLength, isNull);
    });

    test("extracts vision, reasoning, tools, and context length metadata", () {
      final catalog = parseProviderModels({
        "object": "list",
        "data": [
          {
            "id": "vision-thinker",
            "display_name": "Vision Thinker",
            "input_modalities": ["text", "image"],
            "supported_reasoning_levels": ["low", "medium", "high"],
            "supported_parameters": ["tools", "reasoning_effort"],
            "context_length": 128000,
          },
          {
            "id": "openrouter-style",
            "architecture": {"modality": "text+image->text"},
            "capabilities": {"function_calling": true, "reasoning": false},
            "context_window": 64000,
          },
          {
            "id": "text-only-no-tools",
            "modalities": {
              "input": ["text"],
            },
            "supported_parameters": ["temperature", "max_tokens"],
          },
        ],
      });

      final first = catalog.models[0];
      expect(first.name, "Vision Thinker");
      expect(first.supportsVision, true);
      expect(first.supportsThinking, true);
      expect(first.supportsTools, true);
      expect(first.reasoningEfforts, ["low", "medium", "high"]);
      expect(first.contextLength, 128000);

      final second = catalog.models[1];
      expect(second.supportsVision, true);
      expect(second.supportsTools, true);
      expect(second.supportsThinking, false);
      expect(second.contextLength, 64000);

      final third = catalog.models[2];
      expect(third.supportsVision, false);
      expect(third.supportsTools, false);
      expect(third.supportsThinking, false);
    });

    test("rejects malformed payload", () {
      expect(
        () => parseProviderModels({"object": "list"}),
        throwsA(
          isA<AiFailure>().having(
            (e) => e.code,
            "code",
            AppErrorCode.couldNotLoadProviderModels,
          ),
        ),
      );
    });
  });

  group("ProviderModelsClient", () {
    test(
      "fetches, caches, refreshes, and isolates by endpoint and key",
      () async {
        var calls = 0;
        String? lastAuth;
        String? lastPath;
        final dio = Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = FixtureAdapter((options) {
            calls++;
            lastAuth = options.headers["Authorization"] as String?;
            lastPath = options.uri.toString();
            return fixtureJson({
              "object": "list",
              "data": [
                {"id": "model-$calls", "object": "model"},
              ],
            });
          });

        final client = ProviderModelsClient(client: dio);
        final first = await client.fetchModels(
          baseUrl: "$tokenHubDefaultBaseUrl/",
          apiKey: "secret-1",
        );
        expect(calls, 1);
        expect(lastPath, "$tokenHubDefaultBaseUrl/models");
        expect(lastAuth, "Bearer secret-1");
        expect(first.models.single.id, "model-1");

        // Cached hit.
        final cached = await client.fetchModels(
          baseUrl: tokenHubDefaultBaseUrl,
          apiKey: "secret-1",
        );
        expect(calls, 1);
        expect(cached.models.single.id, "model-1");

        // Explicit refresh bypasses cache.
        final refreshed = await client.fetchModels(
          baseUrl: tokenHubDefaultBaseUrl,
          apiKey: "secret-1",
          refresh: true,
        );
        expect(calls, 2);
        expect(refreshed.models.single.id, "model-2");

        // Different endpoint isolates cache.
        final intl = await client.fetchModels(
          baseUrl: tokenHubIntlBaseUrl,
          apiKey: "secret-1",
        );
        expect(calls, 3);
        expect(intl.models.single.id, "model-3");
      },
    );

    test("maps auth, rate limit, and missing key errors", () async {
      var status = 401;
      final dio = Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = FixtureAdapter(
          (_) => fixtureJson({"error": "nope"}, status: status),
        );
      final client = ProviderModelsClient(client: dio);

      await expectLater(
        client.fetchModels(baseUrl: tokenHubDefaultBaseUrl, apiKey: ""),
        throwsA(
          isA<AiFailure>().having(
            (e) => e.code,
            "code",
            AppErrorCode.saveAnAPIKeyIn,
          ),
        ),
      );
      await expectLater(
        client.fetchModels(baseUrl: tokenHubDefaultBaseUrl, apiKey: "k1"),
        throwsA(
          isA<AiFailure>().having(
            (e) => e.code,
            "code",
            AppErrorCode.theAPIKeyIsInvalid,
          ),
        ),
      );
      status = 429;
      await expectLater(
        client.fetchModels(baseUrl: tokenHubDefaultBaseUrl, apiKey: "k2"),
        throwsA(
          isA<AiFailure>().having(
            (e) => e.code,
            "code",
            AppErrorCode.tooManyRequestsTryAgain,
          ),
        ),
      );
      status = 404;
      await expectLater(
        client.fetchModels(baseUrl: tokenHubDefaultBaseUrl, apiKey: "k3"),
        throwsA(
          isA<AiFailure>().having(
            (e) => e.code,
            "code",
            AppErrorCode.theServiceDoesNotSupport,
          ),
        ),
      );
    });
  });
}
